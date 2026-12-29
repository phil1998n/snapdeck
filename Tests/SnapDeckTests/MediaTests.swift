import AppKit
import CoreImage.CIFilterBuiltins
import CoreText
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SnapDeck

@Suite(.serialized)
struct MediaTests {
    private let red: [UInt8] = [255, 0, 0, 255]
    private let green: [UInt8] = [0, 255, 0, 255]
    private let blue: [UInt8] = [0, 0, 255, 255]
    private let black: [UInt8] = [0, 0, 0, 255]
    private let clear: [UInt8] = [0, 0, 0, 0]

    private func image(_ bytes: [UInt8], width: Int, alpha: CGImageAlphaInfo = .premultipliedLast) throws -> CGImage {
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGImage(width: width, height: bytes.count / (width * 4),
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func rgba(_ image: CGImage) throws -> [UInt8] {
        let context = try bitmap(image.width, image.height)
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let start = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: start, count: image.width * image.height * 4))
    }

    private func fixtureDirectory(_ body: (URL) throws -> Void) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent(".build/media-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func decode(_ data: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetCount(source) == 1)
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test func pngPixelsAndHiddenRGB() throws {
        let expected = red + black + blue + clear + green + [104, 22, 38, 255]
        let input = try image(expected, width: 3)
        let actual = try decode(ImageIOService.png(input))
        #expect(actual.width == 3 && actual.height == 2)
        #expect(try rgba(actual) == expected)
        let hidden = try image([243, 145, 219, 0] + black, width: 2, alpha: .last)
        let safe = try decode(ImageIOService.png(hidden))
        #expect(try rgba(safe) == clear + black)
    }

    // Construct an unattached item. Never inspect, clear or mutate the system clipboard.
    @MainActor @Test func clipboardOnlyOffersFlattenedPNG() throws {
        let input = try image(red + black + blue, width: 3)
        let item = try ImageIOService.pasteboardItem(input)
        #expect(item.types == [.png])
        let data = try #require(item.data(forType: .png))
        #expect(try rgba(decode(data)) == red + black + blue)
    }

    @Test func fileFormatsAndAtomicCollision() throws {
        let expected = red + green + blue + clear
        let input = try image(expected, width: 2)
        try fixtureDirectory { root in
            let target = root.appendingPathComponent("Test Ü.png")
            let marker = Data("must remain".utf8)
            try marker.write(to: target)
            do {
                try ImageIOService.write(input, to: target, overwrite: false)
                Issue.record("Existing file unexpectedly replaced")
            } catch {
                #expect((error as? CocoaError)?.code == .fileWriteFileExists)
            }
            #expect(try Data(contentsOf: target) == marker)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == [target.lastPathComponent])
            try ImageIOService.write(input, to: target, overwrite: true)
            #expect(try rgba(ImageIOService.read(target)) == expected)
            let tiff = root.appendingPathComponent("image.TIFF")
            try ImageIOService.write(input, to: tiff, overwrite: false)
            #expect(try rgba(ImageIOService.read(tiff)) == expected)
            #expect(throws: MediaIssue.self) {
                try ImageIOService.write(input, to: root.appendingPathComponent("foo.bin"), overwrite: false)
            }
            #expect(throws: (any Error).self) {
                try ImageIOService.write(input, to: root.appendingPathComponent("missing/b.png"), overwrite: false)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 2)
        }
    }

    @Test func opaqueFormats() throws {
        let blank = try image([UInt8](repeating: 0, count: 128 * 96 * 4), width: 128)
        try fixtureDirectory { root in
            for ext in ["jpg", "heic"] {
                let target = root.appendingPathComponent("blank.\(ext)")
                try ImageIOService.write(blank, to: target, overwrite: false)
                let output = try ImageIOService.read(target)
                #expect(output.width == 128 && output.height == 96)
                let pixels = try rgba(output)
                #expect(pixels.min() ?? 0 >= 250)
            }
        }
    }

    @Test func orientationAndMetadata() throws {
        let sentinel = "PRIVATE-MEDIA-MARKER-7341"
        let input = try image(red + green + blue + black + red + blue, width: 3)
        try fixtureDirectory { root in
            let original = root.appendingPathComponent("source.tiff")
            let dest = try #require(CGImageDestinationCreateWithURL(original as CFURL, UTType.tiff.identifier as CFString, 1, nil))
            let props: [CFString: Any] = [
                kCGImagePropertyOrientation: 6,
                kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: sentinel]
            ]
            CGImageDestinationAddImage(dest, input, props as CFDictionary)
            #expect(CGImageDestinationFinalize(dest))
            let marker = Data(sentinel.utf8)
            #expect(try Data(contentsOf: original).range(of: marker) != nil)
            let normalized = try ImageIOService.read(original)
            #expect(normalized.width == 2 && normalized.height == 3)
            #expect(try rgba(normalized) == black + red + red + green + blue + blue)
            let exported = try ImageIOService.png(normalized)
            #expect(exported.range(of: marker) == nil)
            let source = try #require(CGImageSourceCreateWithData(exported as CFData, nil))
            let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            #expect(info[kCGImagePropertyGPSDictionary] == nil)
            #expect(info[kCGImagePropertyExifDictionary] == nil)
            var cursor = 8
            var chunks = [String]()
            while cursor + 12 <= exported.count {
                let length = exported[cursor..<cursor+4].reduce(0) { $0 * 256 + Int($1) }
                let kind = String(decoding: exported[cursor+4..<cursor+8], as: UTF8.self)
                chunks.append(kind)
                cursor += 12 + length
            }
            #expect(cursor == exported.count)
            #expect(chunks.last == "IEND")
            #expect(Set(chunks).isSubset(of: ["IHDR","IDAT","IEND","sRGB","gAMA","cHRM","iCCP","pHYs","cICP"]))
            #expect(info[kCGImagePropertyTIFFDictionary] == nil)
            #expect(CGImageSourceGetCount(source) == 1)
        }
    }

    @Test func rejectUnsafeInputs() throws {
        #expect(throws: MediaIssue.self) { try ImageIOService.validateSize(width: Int.max, height: 2) }
        #expect(throws: MediaIssue.self) { try ImageIOService.validateSize(width: 0, height: 2) }
        #expect(throws: MediaIssue.self) { try ImageIOService.validateSize(width: 8192, height: 8192) }
        let nonFile = try #require(URL(string: "data:image/png;base64,AAAA"))
        #expect(throws: MediaIssue.self) { try ImageIOService.read(nonFile) }
        try fixtureDirectory { root in
            let corrupt = root.appendingPathComponent("truncated.png")
            try Data([137, 80, 78, 71]).write(to: corrupt)
            #expect(throws: MediaIssue.self) { try ImageIOService.read(corrupt) }
        }
    }

    @Test func geometryAndReadingOrder() {
        let rect = Recognition.pixels(CGRect(x: 0.125, y: 0.25, width: 0.5, height: 0.125), width: 400, height: 200)
        #expect(rect == CGRect(x: 50, y: 125, width: 200, height: 25))
        func box(_ value: String, _ x: Int, _ y: Int) -> Recognition.Finding {
            .init(kind: .text, value: value, confidence: 1, bounds: CGRect(x: x, y: y, width: 10, height: 12))
        }
        let boxes = [box("C", 5, 23), box("B", 50, 2), box("A", 4, 4)]
        #expect(Recognition.ordered(boxes).map(\.value) == ["A", "B", "C"])
    }

    @Test func nativeTextRecognition() async throws {
        let context = try bitmap(840, 220)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 840, height: 220))
        let font = CTFontCreateWithName("HelveticaNeue" as CFString, 80, nil)
        let line = NSAttributedString(string: "SnapDeck 7429", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ])
        context.textPosition = CGPoint(x: 55, y: 80)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
        let input = try #require(context.makeImage())
        let value = try await Recognition.scan(input)
        #expect(value.trimmingCharacters(in: .whitespacesAndNewlines) == "SnapDeck 7429")
    }

    @Test func nativeQRRecognition() async throws {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data("SNAPDECK-2048".utf8)
        let qr = try #require(filter.outputImage)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        let glyph = try #require(context.createCGImage(qr, from: qr.extent))
        let edge = glyph.width * 12
        let raster = try bitmap(edge + 120, edge + 120)
        raster.setFillColor(gray: 1, alpha: 1)
        raster.fill(CGRect(x: 0, y: 0, width: edge + 120, height: edge + 120))
        raster.interpolationQuality = .none
        raster.draw(glyph, in: CGRect(x: 60, y: 60, width: edge, height: edge))
        let input = try #require(raster.makeImage())
        let findings = try await Recognition.findings(input)
        let payloads = findings.filter { $0.kind == .qr }.map(\.value)
        #expect(payloads == ["SNAPDECK-2048"])
    }
}
