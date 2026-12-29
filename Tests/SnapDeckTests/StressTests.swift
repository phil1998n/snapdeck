import CoreGraphics
import Foundation
import Darwin
import Testing
@testable import SnapDeck

@MainActor @Test func boundedSynthetic4KWorkload() throws {
    // All pixel buffers are synthetic. Measures only the renderer and in-memory
    // administration; it does not estimate a ScreenCaptureKit or UI latency.
    let width = 3840, height = 2160
    let color = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let source = try #require(CGContext(data: nil,width: width,height: height,bitsPerComponent: 8,bytesPerRow: width*4,
                                       space: color,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let deck = DeckStore()
    var times = [Double]()
    var count = 0
    var live = 0
    for i in 0..<100 {
        try autoreleasepool {
            source.setFillColor(red: CGFloat(i)/100,green: 0.4,blue: 0.6,alpha: 1)
            source.fill(.init(x: 0,y: 0,width: width,height: height))
            let frame = try #require(source.makeImage())
            let start = DispatchTime.now().uptimeNanoseconds
            let shot = try deck.insert(.init(image: frame,mode: .display))
            guard let preview = shot.thumb else { throw DeckFailure.unavailable }
            #expect(preview.width == 640 && preview.height == 360)
            let end = DispatchTime.now().uptimeNanoseconds
            if i >= 5 { times.append(Double(end - start)/1_000_000) }
            count += 1
            live = max(live,deck.all.count)
            // Discard each batch, keeping at most three 4K raster sources.
            if count.isMultiple(of: 3) { deck.clearAll() }
        }
    }
    deck.clearAll()
    #expect(deck.all.isEmpty && live <= 3 && count == 100)
    times.sort()
    var usage = rusage()
    getrusage(RUSAGE_SELF,&usage)
    print(String(format: "SYNTHETIC_4K_100 deck+thumb ms p50 %.2f p95 %.2f max %.2f | test process peak RSS %.1f MiB",
                 times[47], times[90], times[94], Double(usage.ru_maxrss)/1048576))
}
