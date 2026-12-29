import AppKit

/// The editable frame uses top-left pixels as seen after quarter-turn rotation.
/// Padding, output resampling, display backing scale and zoom never change these units.
struct CropFrame: Equatable {
    let sourceToUpright: CGAffineTransform
    let extent: CGRect
    private(set) var pixels: CGRect

    init(scene: CanvasScene) {
        var native = scene
        native.layout = CanvasLayout(turns: scene.layout.turns)
        sourceToUpright = native.transform
        extent = CGRect(origin: .zero, size: native.outputSize)
        pixels = extent
    }

    var sourceRect: CGRect { pixels.applying(sourceToUpright.inverted()) }

    mutating func setPixels(_ rect: CGRect) {
        guard rect.isValidRegion, !rect.isInfinite else { return }
        let clipped = rect.integral.intersection(extent)
        if clipped.isValidRegion { pixels = clipped }
    }

    mutating func move(x: CGFloat, y: CGFloat) {
        guard x.isFinite, y.isFinite else { return }
        pixels = pixels.offsetBy(dx: max(-pixels.minX, min(x.rounded(), extent.maxX - pixels.maxX)),
                                 dy: max(-pixels.minY, min(y.rounded(), extent.maxY - pixels.maxY)))
    }

    enum Part: Equatable {
        case draw, move
        case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight

        var leftEdge: Bool { self == .left || self == .topLeft || self == .bottomLeft }
        var rightEdge: Bool { self == .right || self == .topRight || self == .bottomRight }
        var topEdge: Bool { self == .top || self == .topLeft || self == .topRight }
        var bottomEdge: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }

        static func hit(_ point: CGPoint, in box: CGRect, full: Bool) -> Part {
            // Fixed hit slop in view points. Preserve an interior move target
            // when the frame becomes smaller than two handle hit areas.
            let x = point.x, y = point.y
            let inside = box.contains(point)
            let tx = inside ? min(9, box.width / 3) : 9
            let ty = inside ? min(9, box.height / 3) : 9
            let left = x <= box.midX && abs(x - box.minX) <= tx
            let right = x > box.midX && abs(x - box.maxX) <= tx
            let top = y <= box.midY && abs(y - box.minY) <= ty
            let bottom = y > box.midY && abs(y - box.maxY) <= ty
            if left && top { return .topLeft }
            if left && bottom { return .bottomLeft }
            if right && top { return .topRight }
            if right && bottom { return .bottomRight }
            if y >= box.minY && y <= box.maxY {
                if left { return .left }
                if right { return .right }
            }
            if x >= box.minX && x <= box.maxX {
                if top { return .top }
                if bottom { return .bottom }
            }
            return inside && !full ? .move : .draw
        }
    }

    struct Drag {
        let initial: CropFrame
        let part: Part
        private let start: CGPoint
        private let viewToPixels: CGAffineTransform

        init?(frame: CropFrame, point: CGPoint, matrix: CGAffineTransform) {
            let outer = frame.extent.applying(frame.sourceToUpright.inverted()).applying(matrix)
            guard outer.isValidRegion, outer.insetBy(dx: -10, dy: -10).contains(point) else { return nil }
            let inverse = matrix.inverted().concatenating(frame.sourceToUpright)
            initial = frame
            viewToPixels = inverse
            start = point.applying(inverse)
            part = Part.hit(point, in: frame.sourceRect.applying(matrix), full: frame.extent == frame.pixels)
        }

        func updated(to point: CGPoint, constrained: Bool = false) -> CropFrame {
            var next = initial
            let end = point.applying(viewToPixels)
            guard end.x.isFinite, end.y.isFinite, start.x.isFinite, start.y.isFinite else { return next }
            let dx = (end.x - start.x).rounded(), dy = (end.y - start.y).rounded()
            let extent = initial.extent
            let rect = initial.pixels
            if part == .move {
                next.move(x: dx, y: dy)
            } else if part == .draw {
                let a = start.limited(to: extent)
                var b = end.limited(to: extent)
                if constrained {
                    let side = min(abs(b.x - a.x), abs(b.y - a.y))
                    b = CGPoint(x: a.x + (b.x < a.x ? -side : side), y: a.y + (b.y < a.y ? -side : side))
                }
                // Suppress roundoff from an inverted fit/zoom matrix before
                // including partially touched pixels at both ends.
                func snap(_ v: CGFloat) -> CGFloat { abs(v.rounded() - v) < 1e-7 ? v.rounded() : v }
                next.setPixels(CGRect(spanning: CGPoint(x: snap(a.x), y: snap(a.y)),
                                      CGPoint(x: snap(b.x), y: snap(b.y))))
            } else {
                var x0 = rect.minX, x1 = rect.maxX, y0 = rect.minY, y1 = rect.maxY
                if part.leftEdge { x0 = min(x1 - 1, max(0, x0 + dx)) }
                if part.rightEdge { x1 = max(x0 + 1, min(extent.maxX, x1 + dx)) }
                if part.topEdge { y0 = min(y1 - 1, max(0, y0 + dy)) }
                if part.bottomEdge { y1 = max(y0 + 1, min(extent.maxY, y1 + dy)) }
                if constrained && (part.leftEdge || part.rightEdge) && (part.topEdge || part.bottomEdge) {
                    let ratio = rect.width / rect.height
                    let w = max(1, min(x1 - x0, ((y1 - y0) * ratio).rounded()))
                    let h = max(1, min(y1 - y0, (w / ratio).rounded()))
                    if part.leftEdge { x0 = x1 - w } else { x1 = x0 + w }
                    if part.topEdge { y0 = y1 - h } else { y1 = y0 + h }
                }
                next.setPixels(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
            }
            return next
        }
    }

    /// Draw in NSView points, after restoring the document transform.
    func draw(in context: CGContext, output: CGRect, matrix: CGAffineTransform) {
        let box = sourceRect.applying(matrix)
        context.saveGState()
        defer { context.restoreGState() }
        context.addRect(output)
        context.addRect(box)
        context.setFillColor(CGColor(gray: 0.02, alpha: 0.59))
        context.drawPath(using: .eoFill)
        if min(box.width, box.height) >= 70 {
            let grid = CGMutablePath()
            for fraction: CGFloat in [1.0 / 3, 2.0 / 3] {
                let x = box.minX + fraction * box.width
                let y = box.minY + fraction * box.height
                grid.move(to: CGPoint(x: x, y: box.minY))
                grid.addLine(to: CGPoint(x: x, y: box.maxY))
                grid.move(to: CGPoint(x: box.minX, y: y))
                grid.addLine(to: CGPoint(x: box.maxX, y: y))
            }
            context.setLineWidth(1.5)
            context.setStrokeColor(CGColor(gray: 0, alpha: 0.26))
            context.addPath(grid)
            context.strokePath()
            context.setLineWidth(0.75)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.74))
            context.addPath(grid)
            context.strokePath()
        }
        let handles = CGMutablePath()
        let xLength = min(16, box.width * 0.19), yLength = min(16, box.height * 0.19)
        for xSign: CGFloat in [-1, 1] {
            for ySign: CGFloat in [-1, 1] {
                let x = xSign > 0 ? box.minX : box.maxX
                let y = ySign > 0 ? box.minY : box.maxY
                handles.move(to: CGPoint(x: x + xLength * xSign, y: y))
                handles.addLine(to: CGPoint(x: x, y: y))
                handles.addLine(to: CGPoint(x: x, y: y + yLength * ySign))
            }
        }
        for y in [box.minY, box.maxY] {
            handles.move(to: CGPoint(x: box.midX - xLength * 0.6, y: y))
            handles.addLine(to: CGPoint(x: box.midX + xLength * 0.6, y: y))
        }
        for x in [box.minX, box.maxX] {
            handles.move(to: CGPoint(x: x, y: box.midY - yLength * 0.6))
            handles.addLine(to: CGPoint(x: x, y: box.midY + yLength * 0.6))
        }
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setStrokeColor(CGColor(gray: 0.02, alpha: 0.7))
        context.stroke(box, width: 3)
        context.setStrokeColor(CanvasInk.yellow.color)
        context.stroke(box, width: 1.5)
        for (width, color) in [(7.0, CanvasInk.black.color), (4.5, CanvasInk.yellow.color)] {
            context.setLineWidth(CGFloat(width))
            context.setStrokeColor(color)
            context.addPath(handles)
            context.strokePath()
        }
    }
}
