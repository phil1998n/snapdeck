import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Encode user-selected, already flattened frames in the supplied order.
/// No access to the deck, edit history, clipboard or filesystem.
enum DeckGIF {
    enum Failure: LocalizedError, Equatable {
        case frameCount, duration, size, encoding

        var errorDescription: String? {
            switch self {
            case .frameCount:
                return tr("Für ein GIF bitte 2 bis 24 Bilder auswählen.", "Select 2 to 24 images for a GIF.")
            case .duration:
                return tr("Bitte 0,10 bis 10 Sekunden pro Bild wählen.", "Choose 0.10 to 10 seconds per frame.")
            case .size:
                return tr("Das GIF darf insgesamt höchstens 64 Millionen Eingabepixel enthalten.",
                          "The GIF input is limited to 64 million pixels across all frames.")
            case .encoding:
                return tr("Das GIF konnte nicht erstellt werden.", "Could not create the GIF.")
            }
        }
    }

    /// Only frames rasterized below can reach the file writer. An imported GIF
    /// might carry application extensions, comments or unintended extra frames.
    struct Export: Sendable {
        let bytes: Data
        let frameCount: Int

        fileprivate init(_ bytes: Data, frameCount: Int) {
            self.bytes = bytes
            self.frameCount = frameCount
        }
    }

    static func export(_ images: [CGImage], seconds: Double) throws -> Export {
        try Export(encode(images, seconds: seconds), frameCount: images.count)
    }

    static func encode(_ images: [CGImage], seconds: Double) throws -> Data {
        guard (2...24).contains(images.count) else { throw Failure.frameCount }
        guard seconds.isFinite, (0.1...10).contains(seconds) else { throw Failure.duration }
        try Task.checkCancellation()
        // GIF stores intervals as integral centiseconds.
        let delay = (seconds * 100).rounded() / 100
        var remaining = 64_000_000
        var w = 0, h = 0
        for image in images {
            guard image.height > 0, image.width > 0, image.width <= remaining / image.height else {
                throw Failure.size
            }
            remaining -= image.width * image.height
            w = max(w, image.width)
            h = max(h, image.height)
        }

        // Bound both the longest side and the total raster area retained by ImageIO.
        let scale = min(1.0, 1536.0 / Double(max(w, h)),
                        sqrt(32_000_000.0 / Double(images.count) / Double(w) / Double(h)))
        let width = max(1, Int(Double(w) * scale))
        let height = max(1, Int(Double(h) * scale))
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.gif.identifier as CFString, images.count, nil
        ) else { throw Failure.encoding }

        let animation: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(destination, animation as CFDictionary)
        let options: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]
        ]
        for image in images {
            try Task.checkCancellation()
            try autoreleasepool {
                let frame = try raster(image, width: width, height: height)
                CGImageDestinationAddImage(destination, frame, options as CFDictionary)
            }
        }
        try Task.checkCancellation()
        guard CGImageDestinationFinalize(destination), data.length > 0 else { throw Failure.encoding }
        try Task.checkCancellation()
        return data as Data
    }

    private static func raster(_ image: CGImage, width: Int, height: Int) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw Failure.encoding }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let ratio = min(1.0, Double(width) / Double(image.width), Double(height) / Double(image.height))
        let w = min(width, max(1, Int((Double(image.width) * ratio).rounded())))
        let h = min(height, max(1, Int((Double(image.height) * ratio).rounded())))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h))
        guard let frame = ctx.makeImage() else { throw Failure.encoding }
        return frame
    }
}
