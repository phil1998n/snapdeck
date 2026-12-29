import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SnapDeck

@Suite(.serialized)
struct GIFTests {
    private func bitmap(width: Int, height: Int) throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 4 * width, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1,
                       width: Int = 32, height: Int = 24) throws -> CGImage {
        let context = try bitmap(width: width, height: height)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(bounds)
        context.setFillColor(red: r, green: g, blue: b, alpha: alpha)
        context.fill(bounds)
        return try #require(context.makeImage())
    }

    private func pixel(_ frame: CGImage, x: Int, y: Int) throws -> [Int] {
        let ctx = try bitmap(width: frame.width, height: frame.height)
        ctx.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        let bytes = try #require(ctx.data?.assumingMemoryBound(to: UInt8.self))
        let index = 4 * (y * frame.width + x)
        return (0...3).map { Int(bytes[index + $0]) }
    }

    private func source(_ data: Data) throws -> CGImageSource {
        let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(src) as String? == UTType.gif.identifier)
        return src
    }

    @Test func arrayOrderLoopAndTiming() throws {
        let frames = try [solid(1, 0, 0), solid(0, 0, 1), solid(0, 1, 0)]
        let gif = try source(DeckGIF.encode(frames, seconds: 0.376))
        #expect(CGImageSourceGetCount(gif) == 3)
        let metadata = try #require(CGImageSourceCopyProperties(gif, nil) as? [CFString: Any])
        let animation = try #require(metadata[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        #expect(animation[kCGImagePropertyGIFLoopCount] as? Int == 0)
        var duration = 0.0
        for (i, channel) in [0, 2, 1].enumerated() {
            let frame = try #require(CGImageSourceCreateImageAtIndex(gif, i, nil))
            #expect(frame.width == 32 && frame.height == 24)
            let sample = try pixel(frame, x: 16, y: 12)
            #expect(sample[channel] >= 240 && sample[3] == 255)
            #expect(sample[(channel + 1) % 3] < 16 && sample[(channel + 2) % 3] < 16)
            let props = try #require(CGImageSourceCopyPropertiesAtIndex(gif, i, nil) as? [CFString: Any])
            let info = try #require(props[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            let delay = try #require(info[kCGImagePropertyGIFDelayTime] as? Double)
            #expect(abs(delay - 0.38) < 0.0001)
            duration += delay
        }
        #expect(abs(duration - 1.14) < 0.0001)
    }

    @Test @MainActor func redactedGIFHasNoSourceFrames() throws {
        var documents = [CanvasDocument]()
        for color in [(CGFloat(1),CGFloat(0)), (CGFloat(0),CGFloat(1))] {
            let frame = try solid(color.0,color.1,0,width: 100,height: 100)
            let doc = CanvasDocument(image: frame)
            doc.redact(.init(x: 10,y: 10,width: 80,height: 80))
            doc.addOverlay(frame)
            documents.append(doc)
        }
        let gif = try source(DeckGIF.encode(documents.map { try $0.render() },seconds: 1))
        #expect(CGImageSourceGetCount(gif) == 2)
        for i in 0..<2 {
            let frame = try #require(CGImageSourceCreateImageAtIndex(gif,i,nil))
            let center = try pixel(frame,x: 50,y: 50)
            let control = try pixel(frame,x: 2,y: 2)
            #expect(center == [0,0,0,255])
            #expect(control[i] >= 240)
        }
    }

    @Test func whiteMarginsAndTransparency() throws {
        let wide = try solid(1, 0, 0, width: 40, height: 20)
        let tall = try solid(0, 0, 1, alpha: 0.5, width: 20, height: 40)
        let gif = try source(DeckGIF.encode([wide, tall], seconds: 0.1))
        let first = try #require(CGImageSourceCreateImageAtIndex(gif, 0, nil))
        let second = try #require(CGImageSourceCreateImageAtIndex(gif, 1, nil))
        #expect(first.width == 40 && first.height == 40)
        #expect(second.width == 40 && second.height == 40)
        let top = try pixel(first, x: 20, y: 2)
        let side = try pixel(second, x: 2, y: 20)
        #expect(top.allSatisfy { $0 >= 240 })
        #expect(side.allSatisfy { $0 >= 240 })
        let mixed = try pixel(second, x: 20, y: 20)
        #expect(mixed[3] == 255 && mixed[2] >= 240)
        #expect((110...145).contains(mixed[0]) && (110...145).contains(mixed[1]))
    }

    @Test func resizeAndLimits() throws {
        let long = try solid(1, 0, 0, width: 2048, height: 16)
        let tiny = try solid(0, 1, 0, width: 4, height: 4)
        let gif = try source(DeckGIF.encode([long, tiny], seconds: 10))
        let frame = try #require(CGImageSourceCreateImageAtIndex(gif, 0, nil))
        #expect(frame.width == 1536 && frame.height == 12)
        #expect(throws: DeckGIF.Failure.frameCount) { try DeckGIF.encode([], seconds: 1) }
        #expect(throws: DeckGIF.Failure.frameCount) { try DeckGIF.encode([tiny], seconds: 1) }
        #expect(throws: DeckGIF.Failure.frameCount) {
            try DeckGIF.encode(Array(repeating: tiny, count: 25), seconds: 1)
        }
        for interval in [Double.nan, .infinity, -1.0, 0.0, 0.099, 10.01] {
            #expect(throws: DeckGIF.Failure.duration) { try DeckGIF.encode([tiny, long], seconds: interval) }
        }
        let large = try solid(0, 0, 0, width: 2048, height: 2048)
        #expect(throws: DeckGIF.Failure.size) {
            try DeckGIF.encode(Array(repeating: large, count: 16), seconds: 1)
        }
    }
}
