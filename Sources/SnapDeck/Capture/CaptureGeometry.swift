import Foundation
import CoreGraphics

/// A display's AppKit frame is bottom-up, while screenshots start at the upper left.
/// Scaling against the actual raster also handles rotated and mixed-density displays.
struct CaptureGeometry: Equatable {
    let frame: CGRect
    let pixels: CGSize

    func pixelRect(for appKitRect: CGRect) -> CGRect? {
        guard frame.isFiniteRect, appKitRect.standardized.isFiniteRect,
              pixels.width.isFinite, pixels.height.isFinite,
              pixels.width > 0, pixels.height > 0 else { return nil }
        let visible = frame.intersection(appKitRect.standardized)
        guard !visible.isNull, !visible.isEmpty else { return nil }
        let sx = pixels.width / frame.width
        let sy = pixels.height / frame.height
        let x = floor((visible.minX - frame.minX) * sx)
        let y = floor((frame.maxY - visible.maxY) * sy)
        let right = ceil((visible.maxX - frame.minX) * sx)
        let bottom = ceil((frame.maxY - visible.minY) * sy)
        let rect = CGRect(x: x, y: y, width: right - x, height: bottom - y)
            .intersection(CGRect(origin: .zero, size: pixels))
        return rect.isFiniteRect ? rect : nil
    }

    /// The loupe samples a single pixel even when the pointer touches an outer edge.
    func pixel(at point: CGPoint) -> CGPoint {
        let x = floor((point.x - frame.minX) * pixels.width / frame.width)
        let y = floor((frame.maxY - point.y) * pixels.height / frame.height)
        return CGPoint(x: min(max(0, x), pixels.width - 1), y: min(max(0, y), pixels.height - 1))
    }

    /// Converts a global Quartz window frame into local AppKit coordinates.
    static func localWindow(_ window: CGRect, on display: CGRect) -> CGRect {
        CGRect(x: window.minX - display.minX, y: display.maxY - window.maxY,
               width: window.width, height: window.height)
    }

    static func quartzWindow(_ local: CGRect, on display: CGRect) -> CGRect {
        CGRect(x: local.minX + display.minX, y: display.maxY - local.maxY,
               width: local.width, height: local.height)
    }

    /// Inverse transform for a pixel-aligned, display-local ScreenCaptureKit source rect.
    func sourceRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * frame.width / pixels.width,
               y: rect.minY * frame.height / pixels.height,
               width: rect.width * frame.width / pixels.width,
               height: rect.height * frame.height / pixels.height)
    }

    /// Constrain a new selection to a square, or a resize to its initial aspect ratio.
    static func drag(from anchor: CGPoint, to point: CGPoint, ratio: CGFloat?) -> CGRect {
        var dx = point.x - anchor.x, dy = point.y - anchor.y
        if let ratio, ratio.isFinite, ratio > 0 {
            let width = min(abs(dx), abs(dy) * ratio)
            dx = dx < 0 ? -width : width
            dy = dy < 0 ? -width / ratio : width / ratio
        }
        return CGRect(x: anchor.x, y: anchor.y, width: dx, height: dy).standardized
    }

    static func validSize(_ size: CGSize) -> Bool {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1,
              size.width <= 16_384, size.height <= 16_384,
              size.width.rounded() == size.width, size.height.rounded() == size.height else { return false }
        return size.width * size.height <= 48_000_000
    }

    /// Repack the crop to avoid retaining the full desktop through a shared CGImage provider.
    static func copyPixels(_ rect: CGRect, from image: CGImage) -> CGImage? {
        guard validSize(rect.size), rect.integral == rect,
              CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(rect),
              let cropped = image.cropping(to: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let target = CGContext(data: nil, width: cropped.width, height: cropped.height,
                                     bitsPerComponent: 8, bytesPerRow: cropped.width * 4,
                                     space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        target.interpolationQuality = .none
        target.setBlendMode(.copy)
        target.draw(cropped, in: CGRect(origin: .zero, size: rect.size))
        return target.makeImage()
    }

    static func hex(at pixel: CGPoint, in image: CGImage) -> String? {
        let rect = CGRect(origin: pixel, size: CGSize(width: 1, height: 1))
        guard let sample = copyPixels(rect, from: image),
              let data = sample.dataProvider?.data, CFDataGetLength(data) >= 4,
              let rgba = CFDataGetBytePtr(data) else { return nil }
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }
}

private extension CGRect {
    var isFiniteRect: Bool {
        !isNull && !isInfinite && !isEmpty
            && minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite
    }
}

/// IDs, not user-visible titles, identify windows. Array order is front to back.
struct CaptureWindow: Equatable {
    let id: CGWindowID
    let owner: pid_t
    let frame: CGRect

    func isFront(at point: CGPoint, in windows: [CaptureWindow]) -> Bool {
        windows.first { $0.frame.contains(point) } == self
    }

    static func scrollTarget(for region: CGRect, in windows: [CaptureWindow]) -> CaptureWindow? {
        guard !region.isEmpty,
              let first = windows.first(where: { $0.frame.intersects(region) }),
              first.frame.contains(region) else { return nil }
        return first
    }
}
