import Accelerate
import CoreGraphics
import Foundation

enum CanvasError: LocalizedError {
    case size, bitmap, pendingRegion

    var errorDescription: String? {
        switch self {
        case .size: tr("Das Bild überschreitet das Größenlimit.", "The image exceeds the size limit.")
        case .pendingRegion: tr("Zuerst die Auswahl abschließen oder mit Esc abbrechen.", "Finish the selection first or press Esc to cancel.")
        case .bitmap: tr("Bild konnte nicht gerendert werden.", "Could not render the image.")
        }
    }
}

struct CanvasLayout: Equatable {
    var padding: CGFloat = 0
    var background: CanvasInk?
    var shadow = false
    var scale: CGFloat = 1
    var turns = 0
    var gradient: CanvasGradient?
}

enum CanvasGradient: String, CaseIterable {
    case dawn, tide, iris, graphite

    var name: String {
        switch self {
        case .dawn: tr("Morgenrot", "Sunrise")
        case .tide: tr("Meeresgrün", "Seafoam")
        case .iris: tr("Iris", "Iris")
        case .graphite: tr("Graphit", "Graphite")
        }
    }

    private var stops: [Int] {
        switch self {
        case .dawn: [0xFFE684, 0xFFA264, 0xD95676]
        case .tide: [0xBCE7D8, 0x58ADB5, 0x18536C]
        case .iris: [0xBACBFF, 0x928DF1, 0x684083]
        case .graphite: [0x556278, 0x303743, 0x111318]
        }
    }

    func draw(in context: CGContext, extent: CGRect) throws {
        let colors = stops.map { rgb in
            CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let fill = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)
        else { throw CanvasError.bitmap }
        context.saveGState()
        context.clip(to: extent)
        context.drawLinearGradient(fill, start: extent.origin, end: extent.lowerRight, options: [])
        context.restoreGState()
    }
}

/// Percentages operate on straight sRGB components, with contrast around
/// mid-gray. Neither spatial kernels nor statistics over other pixels are used.
struct CanvasEffects: Equatable {
    var brightness = 0
    var contrast = 100
    var grayscale = false

    var bounded: Self {
        Self(brightness: min(50, max(-50, brightness)),
             contrast: min(200, max(25, contrast)), grayscale: grayscale)
    }

    fileprivate func apply(to source: CGImage) throws -> CGImage {
        let size = CGSize(width: source.width, height: source.height)
        return try CanvasScene.raster(size) { context in
            context.interpolationQuality = .none
            context.setBlendMode(.copy)
            context.drawUpright(source, in: CGRect(origin: .zero, size: size))
            guard let data = context.data else { throw CanvasError.bitmap }
            var buffer = vImage_Buffer(data: data, height: vImagePixelCount(context.height),
                                       width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)

            // vImage multiplies RGBA row vectors. Bias includes half a divisor
            // for rounding. The last channel and zero-alpha pixels stay intact.
            let gain = Int16(contrast * 100)
            let red = Int16((Double(gain) * 0.2126).rounded())
            let blue = Int16((Double(gain) * 0.0722).rounded())
            let green = gain - red - blue
            let matrix: [Int16] = grayscale
                ? [red,red,red,0, green,green,green,0, blue,blue,blue,0, 0,0,0,10000]
                : [gain,0,0,0, 0,gain,0,0, 0,0,gain,0, 0,0,0,10000]
            let offset = Int32(255 * (50 * (100 - contrast) + 100 * brightness) + 5000)
            let bias: [Int32] = [offset, offset, offset, 5000]
            let flags = vImage_Flags(kvImageDoNotTile)
            var destination = buffer
            guard vImageUnpremultiplyData_RGBA8888(&buffer, &destination, flags) == kvImageNoError,
                  vImageMatrixMultiply_ARGB8888(&buffer, &destination, matrix, 10000, nil, bias, flags) == kvImageNoError,
                  vImagePremultiplyData_RGBA8888(&buffer, &destination, flags) == kvImageNoError
            else { throw CanvasError.bitmap }
        }
    }
}

/// All snapshots of one source share just one filtered bitmap. Moving layers,
/// cropping or zooming never recomputes its color transform.
private final class CanvasEffectCache {
    private let lock = NSLock()
    private var last: (CanvasEffects, CGImage)?

    func base(_ source: CGImage, effects: CanvasEffects) throws -> CGImage {
        try lock.withLock {
            if let last, last.0 == effects { return last.1 }
            last = nil
            guard effects != CanvasEffects() else { return source }
            let image = try effects.bounded.apply(to: source)
            last = (effects, image)
            return image
        }
    }
}

struct CanvasScene {
    let source: CGImage
    var crop: CGRect
    var layers: [CanvasLayer] = []
    var layout = CanvasLayout()
    var effects = CanvasEffects()
    private let effectCache = CanvasEffectCache()

    private func filteredBase() throws -> CGImage { try effectCache.base(source, effects: effects) }

    init(_ image: CGImage) {
        source = image
        crop = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    }

    var hasMasks: Bool { layers.contains { $0.tool == .redact } }

    private var scaled: CGSize {
        CGSize(width: max(1, (crop.width * layout.scale).rounded()), height: max(1, (crop.height * layout.scale).rounded()))
    }

    var outputSize: CGSize {
        let w = scaled.width + 2 * layout.padding, h = scaled.height + 2 * layout.padding
        return layout.turns.isMultiple(of: 2) ? CGSize(width: w, height: h) : CGSize(width: h, height: w)
    }

    /// Exact quarter turns avoid floating point drift of integral mask edges.
    var transform: CGAffineTransform {
        let size = scaled
        let p = layout.padding
        let rotation: CGAffineTransform
        switch layout.turns {
        case 1: rotation = .init(a: 0, b: 1, c: -1, d: 0, tx: p + size.height, ty: p)
        case 2: rotation = .init(a: -1, b: 0, c: 0, d: -1, tx: p + size.width, ty: p + size.height)
        case 3: rotation = .init(a: 0, b: -1, c: 1, d: 0, tx: p, ty: p + size.width)
        default: rotation = .init(translationX: p, y: p)
        }
        return rotation.scaledBy(x: size.width / crop.width, y: size.height / crop.height)
            .translatedBy(x: -crop.minX, y: -crop.minY)
    }

    static func check(_ size: CGSize) throws {
        guard size.width >= 1, size.height >= 1, size.width <= 32768, size.height <= 32768,
              size.width * size.height <= 48_000_000 else { throw CanvasError.size }
    }

    static func raster(_ size: CGSize, draw: (CGContext) throws -> Void) throws -> CGImage {
        try check(size)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                      bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw CanvasError.bitmap }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        try draw(context)
        guard let result = context.makeImage() else { throw CanvasError.bitmap }
        return result
    }

    private func content(_ context: CGContext) throws {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: crop)
        guard let visible = try filteredBase().cropping(to: crop) else { throw CanvasError.bitmap }
        context.drawUpright(visible, in: crop)
        for layer in layers where layer.tool != .redact { layer.draw(in: context) }
        for layer in layers where layer.tool == .redact { layer.draw(in: context) }
    }

    /// A filtered resize of raw source pixels can spread secret values beyond
    /// the mask. First sanitize at native resolution, then cover the entire
    /// transformed mask again on the final, integral destination grid.
    private func paint(_ context: CGContext, size: CGSize, safeResampling: Bool) throws {
        let extent = CGRect(origin: .zero, size: size)
        let matrix = transform.concatenating(.init(scaleX: size.width / outputSize.width, y: size.height / outputSize.height))
        if let gradient = layout.gradient {
            try gradient.draw(in: context, extent: extent)
        } else if let background = layout.background {
            context.setFillColor(background.color)
            context.fill(extent)
        }
        if layout.shadow, layout.padding > 0 {
            // Generated from the rectangular footprint only, independent of source alpha.
            context.saveGState()
            let frame = crop.applying(matrix)
            let reach = max(1, frame.minX * 0.8)
            context.clip(to: [extent.minY < frame.minY ? CGRect(x: 0, y: 0, width: size.width, height: frame.minY) : .zero,
                              CGRect(x: 0, y: frame.maxY, width: size.width, height: size.height - frame.maxY),
                              CGRect(x: 0, y: frame.minY, width: frame.minX, height: frame.height),
                              CGRect(x: frame.maxX, y: frame.minY, width: size.width - frame.maxX, height: frame.height)])
            context.setFillColor(CGColor(gray: 0, alpha: 0.025))
            for i in 1...16 {
                let r = reach * CGFloat(i) / 18
                let shade = frame.insetBy(dx: -r, dy: -r).offsetBy(dx: 0, dy: reach / 8)
                context.addPath(CGPath(roundedRect: shade, cornerWidth: r, cornerHeight: r, transform: nil))
                context.fillPath()
            }
            context.restoreGState()
        }
        context.saveGState()
        context.concatenate(matrix)
        let resampling = scaled != crop.size || size != outputSize
        context.interpolationQuality = resampling && (safeResampling || !hasMasks) ? .high : .none
        if safeResampling && hasMasks && resampling {
            let clean = try Self.raster(crop.size) { first in
                first.translateBy(x: -crop.minX, y: -crop.minY)
                first.interpolationQuality = .none
                try content(first)
            }
            context.drawUpright(clean, in: crop)
        } else {
            try content(context)
        }
        context.restoreGState()
        for mask in layers where mask.tool == .redact {
            let rect = mask.bounds.integral.intersection(crop)
            if !rect.isNull { context.applyMask(rect.applying(matrix).integral) }
        }
    }

    func render(maxDimension: Int? = nil) throws -> CGImage {
        var size = outputSize
        if let limit = maxDimension {
            guard limit > 0 else { throw CanvasError.size }
            let factor = min(1, CGFloat(limit) / max(size.width, size.height))
            size = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        }
        return try Self.raster(size) { try paint($0, size: size, safeResampling: true) }
    }

    /// Transient editing only. All external paths use render(maxDimension:).
    func drawInteractive(in context: CGContext) throws {
        try paint(context, size: outputSize, safeResampling: false)
    }
}

struct CanvasSample: Equatable {
    let red, green, blue, alpha: UInt8
    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    static func region(in size: CGSize, at point: CGPoint, radius: Int) throws -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        guard point.x.isFinite, point.y.isFinite, bounds.contains(point) else { throw CanvasError.size }
        let r = CGFloat(min(10, max(0, radius)))
        let pixel = CGRect(x: floor(point.x), y: floor(point.y), width: 1, height: 1)
        return pixel.insetBy(dx: -r, dy: -r).intersection(bounds)
    }

    /// Alpha-weighted mean over the visible part of a square neighborhood.
    static func read(from image: CGImage, at point: CGPoint, radius: Int = 0) throws -> CanvasSample {
        let region = try region(in: CGSize(width: image.width, height: image.height), at: point, radius: radius)
        guard let crop = image.cropping(to: region) else { throw CanvasError.size }
        let sample = try CanvasScene.raster(region.size) { $0.drawUpright(crop, in: CGRect(origin: .zero, size: region.size)) }
        guard let data = sample.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { throw CanvasError.bitmap }
        var totals = Array(repeating: 0, count: 4)
        for y in 0..<sample.height {
            for x in 0..<sample.width {
                for channel in 0..<4 { totals[channel] += Int(bytes[sample.bytesPerRow * y + x * 4 + channel]) }
            }
        }
        func channel(_ index: Int) -> UInt8 {
            UInt8(clamping: (totals[index] * 255 + totals[3] / 2) / max(1, totals[3]))
        }
        let count = sample.width * sample.height
        return Self(red: channel(0), green: channel(1), blue: channel(2), alpha: UInt8((totals[3] + count / 2) / count))
    }
}
