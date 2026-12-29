import CoreGraphics
import Foundation

/// Remove only pixels reachable from the perimeter that match the dominant
/// corner color. Interior islands and fully enclosed text counters are preserved.
enum Cutout {
    enum Failure: LocalizedError {
        case noBackground, empty
        var errorDescription: String? {
            switch self {
            case .noBackground:
                tr("Kein einheitlicher Rand erkannt. Bitte ein Bild mit gleichfarbigen Ecken verwenden.",
                   "No uniform border detected. Choose a picture with matching corners.")
            case .empty:
                tr("Nach dem Freistellen wäre das Bild leer.", "Removing this background would leave an empty image.")
            }
        }
    }

    static func removeBorder(_ image: CGImage, tolerance: Int = 18) throws -> CGImage {
        let w = image.width, h = image.height
        guard w > 2, h > 2, w <= 16384, h <= 16384, w*h <= 16_000_000 else { throw DeckFailure.tooLarge }
        let limit = min(64,max(0,tolerance))
        guard let ctx = CGContext(data: nil, width: w, height: h,bitsPerComponent: 8, bytesPerRow: w*4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw DeckFailure.unavailable }
        ctx.setBlendMode(.copy)
        ctx.draw(image,in: CGRect(x: 0,y: 0,width: w,height: h))
        let corners = [0,w-1,w*(h-1),w*h-1]
        func rgb(_ i: Int) -> SIMD3<Int> { SIMD3(Int(p[i*4]), Int(p[i*4+1]), Int(p[i*4+2])) }
        func matches(_ i: Int,_ color: SIMD3<Int>) -> Bool {
            guard p[i*4+3] == 255 else { return false }
            let v = rgb(i)
            return abs(v.x-color.x) <= limit && abs(v.y-color.y) <= limit && abs(v.z-color.z) <= limit
        }
        guard let first = corners.first(where: { i in
            corners.filter { matches($0,rgb(i)) }.count >= 3
        }) else { throw Failure.noBackground }
        let color = rgb(first)
        var pending: [Int32] = []
        var removed = 0
        func visit(_ i: Int) {
            if matches(i,color) {
                pending.append(Int32(i))
                p[i*4] = 0; p[i*4+1] = 0; p[i*4+2] = 0; p[i*4+3] = 0
                removed += 1
            }
        }
        for x in 0..<w { visit(x); visit(w*(h-1)+x) }
        for y in 1..<(h-1) { visit(y*w); visit(y*w+w-1) }
        var steps = 0
        while let n = pending.popLast() {
            if steps & 16383 == 0 { try Task.checkCancellation() }
            steps += 1
            let i = Int(n)
            if i % w > 0 { visit(i-1) }
            if i % w < w-1 { visit(i+1) }
            if i >= w { visit(i-w) }
            if i < w*(h-1) { visit(i+w) }
        }
        guard removed < w*h else { throw Failure.empty }
        guard let result = ctx.makeImage() else { throw DeckFailure.unavailable }
        return result
    }
}
