import CoreGraphics
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SnapDeck

/// Encode through the product entry points, inspect with independent ImageIO
/// readers. All inputs are generated here. No system pasteboard or display.
@Suite(.serialized)
struct MediaPrivacyTests {
    private let formats: [(String, UTType)] = [
        ("png", .png), ("jpeg", .jpeg), ("heic", .heic), ("tiff", .tiff), ("gif", .gif)
    ]

    private func directory() throws -> URL {
        let root = URL(filePath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent(".build/media-privacy-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        return dir
    }

    private func canvas(_ width: Int, _ height: Int) throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func rgba(_ image: CGImage) throws -> [UInt8] {
        let context = try canvas(image.width, image.height)
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let p = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: p, count: image.width * image.height * 4))
    }

    private func write(_ image: CGImage, to file: URL) throws -> CGImageSource {
        if file.pathExtension == "gif" {
            // Different last frame, with identical privacy-sensitive area.
            let c = try canvas(image.width, image.height)
            c.clear(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
            let second = try #require(c.makeImage())
            let movie = try DeckGIF.export([image, second], seconds: 0.4)
            try ImageIOService.writeGIF(movie, to: file, overwrite: false)
        } else {
            try ImageIOService.write(image, to: file, overwrite: false)
        }
        let bytes = try Data(contentsOf: file)
        return try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
    }

    private func taggedTIFF(_ file: URL, marker: String) throws {
        let c = try canvas(192, 128)
        let bounds = CGRect(x: 0, y: 0, width: 192, height: 128)
        c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        c.fill(bounds)
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 48, y: 32, width: 96, height: 64))
        let primary = try #require(c.makeImage())
        c.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        c.fill(bounds)
        let privatePage = try #require(c.makeImage())
        let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.tiff.identifier as CFString, 2, nil))
        let props: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: marker],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: marker],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 30.25,
                                            kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 42.125,
                                            kCGImagePropertyGPSLongitudeRef: "E"] as [CFString: Any]
        ]
        CGImageDestinationAddImage(output, primary, props as CFDictionary)
        CGImageDestinationAddImage(output, privatePage, props as CFDictionary)
        try #require(CGImageDestinationFinalize(output))
    }

    @Test @MainActor func privateTagsExtraPagesAndCoveredPixelsNeverReappear() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = "SYNTHETIC-ARTIST-48307"
        let file = dir.appendingPathComponent("private-source-56849.tiff")
        try taggedTIFF(file, marker: marker)
        let original = try Data(contentsOf: file)
        let originalSource = try #require(CGImageSourceCreateWithData(original as CFData, nil))
        try #require(CGImageSourceGetCount(originalSource) == 2)
        try #require(original.range(of: Data(marker.utf8)) != nil)
        let tags = try #require(CGImageSourceCopyPropertiesAtIndex(originalSource, 0, nil) as? [CFString: Any])
        try #require(tags[kCGImagePropertyGPSDictionary] != nil)
        let image = try ImageIOService.read(file)
        let raw = try rgba(image)
        let center = 4 * (64 * 192 + 96)
        try #require(Array(raw[center..<(center + 4)]) == [255, 255, 255, 255])
        let doc = CanvasDocument(image: image)
        doc.redact(CGRect(x: 48.25, y: 32.1, width: 95.5, height: 63.7))
        let rendered = try doc.render()
        doc.undo()
        let unmasked = try rgba(doc.render())
        #expect(unmasked == raw)
        for (ext, type) in formats {
            let url = dir.appendingPathComponent("output." + ext)
            let source = try write(rendered, to: url)
            #expect(CGImageSourceGetType(source) as String? == type.identifier)
            let bytes = try Data(contentsOf: url)
            for tag in [marker, file.lastPathComponent] {
                for encoding in [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian] {
                    let needle = try #require(tag.data(using: encoding))
                    #expect(bytes.range(of: needle) == nil)
                }
            }
            let count = CGImageSourceGetCount(source)
            try #require(count == (type == .gif ? 2 : 1))
            for page in 0..<count {
                let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, page, nil) as? [CFString: Any])
                #expect(info[kCGImagePropertyGPSDictionary] == nil)
                let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any]
                let tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
                #expect(exif?[kCGImagePropertyExifUserComment] == nil)
                #expect(tiff?[kCGImagePropertyTIFFArtist] == nil)
                let frame = try #require(CGImageSourceCreateImageAtIndex(source, page, nil))
                try #require(frame.width == 192 && frame.height == 128)
                let pixels = try rgba(frame)
                let outside = 4 * (16 * 192 + 16)
                #expect(pixels[outside] > 230 && pixels[outside + 1] < 20 && pixels[outside + 2] < 20)
                // JPEG and HEIC are codec controls only. The UI forces PNG for masks.
                let lossy = type == .jpeg || type == .heic
                let pad = lossy ? 12 : 0
                let limit: UInt8 = lossy ? 12 : 0
                for y in (32 + pad)..<(96 - pad) {
                    for x in (48 + pad)..<(144 - pad) {
                        let p = 4 * (192 * y + x)
                        guard pixels[p] <= limit, pixels[p + 1] <= limit,
                              pixels[p + 2] <= limit, pixels[p + 3] == 255 else {
                            Issue.record("Unexpected \(ext) mask pixel at \(x), \(y), frame \(page)")
                            return
                        }
                    }
                }
            }
        }
    }

    @Test func displayP3ConversionAndAlphaPolicy() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        var input = [UInt8]()
        for _ in 0..<128 {
            for x in 0..<192 {
                if x < 64 { input += [204, 102, 77, 255] }
                else if x < 128 { input += [0, 0, 0, 128] }
                else { input += [80, 175, 229, 0] }
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let provider = try #require(CGDataProvider(data: Data(input) as CFData))
        let source = try #require(CGImage(width: 192, height: 128, bitsPerComponent: 8, bitsPerPixel: 32,
                                          bytesPerRow: 768, space: space,
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        for (ext, type) in formats {
            let file = dir.appendingPathComponent("color." + ext)
            let encoded = try write(source, to: file)
            let frame = try #require(CGImageSourceCreateImageAtIndex(encoded, 0, nil))
            let result = try rgba(frame)
            func sample(_ x: Int) -> [Int] {
                let p = 4 * (192 * 64 + x)
                return result[p..<(p + 4)].map(Int.init)
            }
            // Display P3 transfer function → linear D65 primary matrix → sRGB.
            let expected = [219, 94, 69, 255]
            let actual = sample(32)
            let preserve = type == .png || type == .tiff
            let tolerance = preserve ? 3 : 15
            for i in 0..<4 { #expect(abs(expected[i] - actual[i]) <= tolerance) }
            let half = sample(96)
            let hidden = sample(160)
            if preserve {
                #expect(half == [0, 0, 0, 128])
                #expect(hidden == [0, 0, 0, 0])
            } else {
                #expect(half[3] == 255 && half.prefix(3).allSatisfy { abs(127 - $0) <= 15 })
                #expect(hidden.allSatisfy { $0 >= 242 })
            }
        }
    }

    @Test func transparentPayloadCannotAffectEncodedPNG() throws {
        // A premultiplied decode alone would hide RGB values stored under zero
        // alpha. Compare actual file bytes for two otherwise identical rasters.
        func fixture(_ hidden: [UInt8]) throws -> CGImage {
            var bytes = [UInt8]()
            for _ in 0..<32 {
                for _ in 0..<16 { bytes += hidden }
                for _ in 0..<16 { bytes += [225, 75, 4, 255] }
            }
            let profile = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            return try #require(CGImage(width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32,
                                        bytesPerRow: 128, space: profile,
                                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        }
        let clear = try ImageIOService.png(fixture([0, 0, 0, 0]))
        let hidden = try ImageIOService.clipboardPNG(fixture([99, 183, 215, 0])).bytes
        let visible = try ImageIOService.png(fixture([99, 183, 215, 255]))
        #expect(hidden == clear)
        #expect(visible != clear)
    }

    @Test func fileWriterRefusesWrongFormatAndProviderDirectory() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let c = try canvas(64, 64)
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let still = try #require(c.makeImage())
        let movie = try DeckGIF.export([still, still], seconds: 1)
        let wrong = dir.appendingPathComponent("invalid.jpeg")
        #expect(throws: MediaIssue.self) { try ImageIOService.writeGIF(movie, to: wrong, overwrite: true) }
        #expect(!FileManager.default.fileExists(atPath: wrong.path))
        let provider = dir.appendingPathComponent("CloudStorage")
        try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: false)
        let png = provider.appendingPathComponent("invalid.png")
        let gif = provider.appendingPathComponent("invalid.gif")
        #expect(throws: DeckFailure.folder) { try ImageIOService.write(still, to: png, overwrite: false) }
        #expect(throws: DeckFailure.folder) { try ImageIOService.writeGIF(movie, to: gif, overwrite: false) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: provider.path).isEmpty)
    }

    @Test func localAliasesCannotRedirectExportsOrReplaceUnapprovedFiles() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let c = try canvas(64, 64)
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let frame = try #require(c.makeImage())
        let fs = FileManager.default
        let simulated = dir.appendingPathComponent("CloudStorage/Demo/Files", isDirectory: true)
        try fs.createDirectory(at: simulated, withIntermediateDirectories: true)
        let alias = dir.appendingPathComponent("LocalFolder", isDirectory: true)
        try fs.createSymbolicLink(at: alias, withDestinationURL: simulated)
        let redirected = alias.appendingPathComponent("export.png")
        #expect(throws: DeckFailure.folder) {
            try ImageIOService.write(frame, to: redirected, overwrite: true)
        }
        #expect(try fs.contentsOfDirectory(atPath: simulated.path).isEmpty)
        let existing = dir.appendingPathComponent("existing.png")
        let marker = Data("SYNTHETIC-COLLISION-CONTROL".utf8)
        try marker.write(to: existing)
        let link = dir.appendingPathComponent("file-link.png")
        try fs.createSymbolicLink(at: link, withDestinationURL: existing)
        #expect(throws: CocoaError.self) { try ImageIOService.write(frame, to: link, overwrite: true) }
        #expect(throws: CocoaError.self) { try ImageIOService.write(frame, to: existing, overwrite: false) }
        #expect(try Data(contentsOf: existing) == marker)
        #expect(try fs.destinationOfSymbolicLink(atPath: link.path) == existing.path)
        #expect(try fs.contentsOfDirectory(atPath: dir.path).sorted() ==
                ["CloudStorage", "LocalFolder", "existing.png", "file-link.png"])
    }

    @Test @MainActor func bilingualOCRAndQRCodeBeforeAfterRedaction() async throws {
        let c = try canvas(1100, 500)
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 1100, height: 500))
        let font = CTFontCreateWithName("HelveticaNeue" as CFString, 70, nil)
        for (text, y) in [("München", 390), ("Summer Garden", 100)] {
            let line = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
            ])
            c.textPosition = CGPoint(x: 60, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(line), c)
        }
        let payload = "LOCAL-50247"
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        let qr = try #require(filter.outputImage)
        let ci = CIContext(options: [.useSoftwareRenderer: true])
        let glyph = try #require(ci.createCGImage(qr, from: qr.extent))
        let edge = glyph.width * 10
        let box = CGRect(x: 890 - edge / 2, y: 250 - edge / 2, width: edge, height: edge)
        c.interpolationQuality = .none
        c.draw(glyph, in: box)
        let image = try #require(c.makeImage())
        let textMask = CGRect(x: 20, y: 15, width: 600, height: 160)
        let qrMask = CGRect(x: 695, y: 22, width: 385, height: 456)
        let before = try await Recognition.findings(image)
        try #require(before.contains { $0.kind == .text && $0.value == "München" && textMask.contains($0.bounds) })
        try #require(before.contains { $0.kind == .text && $0.value == "Summer Garden" })
        try #require(before.contains { $0.kind == .qr && $0.value == payload && qrMask.contains($0.bounds) })
        let doc = CanvasDocument(image: image)
        doc.redact(textMask)
        doc.redact(qrMask)
        let bytes = try ImageIOService.clipboardPNG(doc.render()).bytes
        let encoded = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        let frame = try #require(CGImageSourceCreateImageAtIndex(encoded, 0, nil))
        let after = try await Recognition.findings(frame)
        #expect(after.contains { $0.kind == .text && $0.value == "Summer Garden" })
        #expect(!after.contains { $0.kind == .qr || $0.value.contains("München") || $0.value.contains(payload) })
    }
}
