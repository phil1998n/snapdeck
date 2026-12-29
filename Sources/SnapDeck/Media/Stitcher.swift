import CoreGraphics
import Foundation

/// A manually driven, monotone vertical scroll. An accepted seam freezes a strip
/// from the previous viewport. The full latest viewport remains available for
/// matching; screenshots and intermediate complete panoramas are not retained.
struct Stitcher: Sendable {
    enum Failure: LocalizedError, Equatable {
        case empty, frameSize, sizeChanged, limit, unchanged, uncertain, reversed, allocation

        var errorDescription: String? {
            switch self {
            case .empty:
                return tr("Noch kein Bild aufgenommen.", "No frame captured yet.")
            case .frameSize:
                return tr("Bitte einen Bereich mit 8–8192 × 16–8192 Pixeln und höchstens 32 MiB wählen.",
                          "Select an area of 8–8192 × 16–8192 pixels and at most 32 MiB.")
            case .sizeChanged:
                return tr("Die Bildgröße hat sich geändert. Bitte neu starten.",
                          "The frame size changed. Please start again.")
            case .limit:
                return tr("Das Limit für Bilder oder Speicher ist erreicht. Bitte die Aufnahme abschließen.",
                          "Frame or memory limit reached. Please finish this capture.")
            case .unchanged:
                return tr("Keine Bewegung erkannt. Bitte ein Stück scrollen.",
                          "No movement detected. Scroll a little further.")
            case .uncertain:
                return tr("Kein eindeutiger Übergang. Weniger scrollen und bewegte Inhalte auslassen.",
                          "No unique overlap. Scroll less and exclude moving content.")
            case .reversed:
                return tr("Bitte in der bisherigen Richtung weiterscrollen.",
                          "Continue scrolling in the same direction.")
            case .allocation:
                return tr("Das Bild konnte nicht zusammengesetzt werden.", "Could not assemble the image.")
            }
        }
    }

    private static let maxFrames = 64
    private static let maxFrameBytes = 32 * 1024 * 1024
    private static let maxOutputBytes = 96 * 1024 * 1024
    private static let maxOutputHeight = 32_768
    private static let info = CGImageAlphaInfo.premultipliedLast.rawValue

    private struct Frame: Sendable {
        let width: Int
        let height: Int
        let pixels: Data
        let rows: [Int]
        var stride: Int { width * 4 }

        init(_ image: CGImage) throws {
            let w = image.width, h = image.height
            guard (8...8192).contains(w), (16...8192).contains(h),
                  w * h * 4 <= maxFrameBytes else { throw Failure.frameSize }
            width = w
            height = h
            let rowBytes = w * 4
            var data = Data(count: h * rowBytes)
            try data.withUnsafeMutableBytes { raw in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: rowBytes,
                                          space: space, bitmapInfo: info) else { throw Failure.allocation }
                ctx.interpolationQuality = .none
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            pixels = data
            // Row signatures only shortlist displacements. Every accepted overlap
            // and both fixed edges must also pass a full byte comparison.
            rows = try data.withUnsafeBytes { bytes in
                var signatures = [Int]()
                signatures.reserveCapacity(h)
                for y in 0..<h {
                    if y.isMultiple(of: 128) { try Task.checkCancellation() }
                    var signature = Hasher()
                    signature.combine(bytes: UnsafeRawBufferPointer(rebasing: bytes[y * rowBytes..<(y + 1) * rowBytes]))
                    signatures.append(signature.finalize())
                }
                return signatures
            }
        }

        func matches(_ other: Frame, from a: Int, to b: Int, length: Int) -> Bool {
            let start = a * stride
            let otherStart = b * stride
            let size = length * stride
            return pixels[start..<(start + size)] == other.pixels[otherStart..<(otherStart + size)]
        }
    }

    private var latest: Frame?
    private var strips: [Data] = []
    private var upwards: Bool?
    private var consumed = 0  // rows already emitted, counted from the trailing edge of the scroll
    private var outputHeight = 0
    private(set) var count = 0

    init() {}

    mutating func add(_ image: CGImage) throws {
        try Task.checkCancellation()
        guard count < Self.maxFrames else { throw Failure.limit }
        if let latest, image.width != latest.width || image.height != latest.height {
            throw Failure.sizeChanged
        }
        let next = try Frame(image)
        guard let old = latest else {
            latest = next
            outputHeight = next.height
            count = 1
            return
        }

        let seam = try Self.seam(old, next)
        guard upwards == nil || upwards == seam.up else { throw Failure.reversed }
        let height = outputHeight + seam.shift
        guard height <= Self.maxOutputHeight, height * old.stride <= Self.maxOutputBytes else {
            throw Failure.limit
        }

        // Cut inside matching pixels. If a white margin changed the extent of
        // this match, do not move the cut behind an already committed strip.
        let cut = max(seam.start + seam.overlap / 2, consumed - seam.shift)
        guard cut < seam.start + seam.overlap else { throw Failure.uncertain }
        let end = cut + seam.shift
        let range = seam.up ? (old.height - end)..<(old.height - consumed) : consumed..<end
        try Task.checkCancellation()
        let strip = old.pixels.subdata(in: range.lowerBound * old.stride..<range.upperBound * old.stride)
        try Task.checkCancellation()
        strips.append(strip)
        consumed = cut
        upwards = seam.up
        latest = next
        outputHeight = height
        count += 1
    }

    func output() throws -> CGImage {
        guard let latest else { throw Failure.empty }
        try Task.checkCancellation()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: latest.width, height: outputHeight,
                                  bitsPerComponent: 8, bytesPerRow: latest.stride,
                                  space: space, bitmapInfo: Self.info),
              let base = ctx.data else { throw Failure.allocation }
        var written = 0
        let capacity = latest.stride * outputHeight
        func put(_ bytes: Data) throws {
            try Task.checkCancellation()
            guard bytes.count <= capacity - written else { throw Failure.allocation }
            bytes.copyBytes(to: base.advanced(by: written).assumingMemoryBound(to: UInt8.self), count: bytes.count)
            written += bytes.count
        }
        let skip = latest.stride * consumed
        if upwards == true {
            try put(latest.pixels.dropLast(skip))
            for strip in strips.reversed() { try put(strip) }
        } else {
            for strip in strips { try put(strip) }
            try put(latest.pixels.dropFirst(skip))
        }
        guard written == capacity, let image = ctx.makeImage() else { throw Failure.allocation }
        return image
    }

    private struct Seam {
        let up: Bool
        let start: Int
        let overlap: Int
        let shift: Int
    }

    private static func seam(_ old: Frame, _ next: Frame) throws -> Seam {
        let h = old.height
        var top = 0, bottom = 0
        while top < h && old.rows[top] == next.rows[top] { top += 1 }
        guard top < h else { throw Failure.unchanged }
        while bottom < h - top && old.rows[h - 1 - bottom] == next.rows[h - 1 - bottom] { bottom += 1 }

        let end = h - bottom
        let fixedPrefix = top
        // A small animated badge can split an otherwise fixed browser header.
        // Require textured stationary bands on both sides, a bounded patch,
        // and a fully byte-identical scrolling overlap below. No tolerance
        // is applied in the document body or to capture visibility checks.
        if let header = stationaryHeader(old,next,prefix: top,end: end) { top = header }
        let a = Array(old.rows[top..<end])
        let b = Array(next.rows[top..<end])
        let minimum = max(8, (h + 3) / 4)
        let down = overlaps(a, b, minimum: minimum)
        let up = overlaps(b, a, minimum: minimum)
        guard down.count + up.count == 1, let length = down.first ?? up.first else {
            throw Failure.uncertain
        }
        let rising = !up.isEmpty
        let shift = a.count - length
        let y = top + (rising ? 0 : shift)
        let z = top + (rising ? shift : 0)
        let texture = Set(old.rows[y..<(y + length)])
        guard shift > 0, texture.count >= 4,
              old.matches(next, from: 0, to: 0, length: fixedPrefix),
              old.matches(next, from: end, to: end, length: bottom),
              old.matches(next, from: y, to: z, length: length) else { throw Failure.uncertain }
        return Seam(up: rising, start: rising ? bottom : top, overlap: length, shift: shift)
    }

    private static func stationaryHeader(_ old: Frame,_ next: Frame,prefix: Int,end: Int) -> Int? {
        let cap = min(180,old.height / 5,end)
        guard prefix >= 4, prefix + 9 <= cap, old.width >= 128,
              Set(old.rows[0..<prefix]).count >= 3 else { return nil }
        var stable = prefix
        while stable < cap && old.rows[stable] != next.rows[stable] { stable += 1 }
        guard stable > prefix, stable - prefix <= min(48,old.height / 12) else { return nil }
        var header = stable
        while header < end && old.rows[header] == next.rows[header] { header += 1 }
        guard header <= cap, header - stable >= 8,
              Set(old.rows[stable..<header]).count >= 3,
              old.matches(next,from: stable,to: stable,length: header-stable) else { return nil }
        let bounded = old.pixels.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            next.pixels.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                var left = old.width, right = -1
                for y in prefix..<stable {
                    let start = y * old.stride
                    for x in 0..<old.width {
                        let i = start + x*4
                        if a[i] != b[i] || a[i+1] != b[i+1] || a[i+2] != b[i+2] || a[i+3] != b[i+3] {
                            left = min(left,x)
                            right = max(right,x)
                            if right - left + 1 > old.width / 5 { return false }
                        }
                    }
                }
                return right >= left
            }
        }
        return bounded ? header : nil
    }

    /// Find all suffixes of a matching a prefix of b in linear time.
    /// Following the failure links also exposes periodic, ambiguous matches.
    private static func overlaps(_ a: [Int], _ b: [Int], minimum: Int) -> [Int] {
        let n = b.count
        guard n > minimum else { return [] }
        var failure = [Int](repeating: 0, count: n)
        var k = 0
        for i in 1..<n {
            while k > 0 && b[k] != b[i] { k = failure[k - 1] }
            if b[k] == b[i] { k += 1 }
            failure[i] = k
        }
        k = 0
        for row in a {
            while k > 0 && b[k] != row { k = failure[k - 1] }
            if b[k] == row { k += 1 }
        }
        var lengths = [Int]()
        while k >= minimum {
            if k < n { lengths.append(k) }
            if lengths.count == 2 { break }
            k = failure[k - 1]
        }
        return lengths
    }
}
