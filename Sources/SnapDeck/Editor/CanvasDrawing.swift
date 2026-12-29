import AppKit
import CoreText

enum CanvasTool: String, CaseIterable {
    case select = "v", crop = "c", arrow = "a", line = "l", rectangle = "r", ellipse = "e"
    case pencil = "p", text = "t", highlight = "h", number = "n", redact = "x", measure = "m", color = "i"

    var label: (symbol: String, name: String) {
        switch self {
        case .select: ("cursorarrow", tr("Auswählen", "Select"))
        case .crop: ("crop", tr("Zuschneiden", "Crop"))
        case .arrow: ("arrow.up.right", tr("Pfeil", "Arrow"))
        case .line: ("line.diagonal", tr("Linie", "Line"))
        case .rectangle: ("rectangle", tr("Rechteck", "Rectangle"))
        case .ellipse: ("circle", tr("Ellipse", "Ellipse"))
        case .pencil: ("pencil", tr("Freihand", "Pen"))
        case .text: ("textformat", "Text")
        case .highlight: ("highlighter", tr("Markieren", "Highlight"))
        case .number: ("list.number", tr("Nummer", "Number"))
        case .redact: ("rectangle.fill", tr("Sicher schwärzen", "Redact securely"))
        case .measure: ("ruler", tr("Abstand in Bildpixeln", "Distance in image pixels"))
        case .color: ("eyedropper", tr("Farbe im Bild · sRGB", "Sample image color · sRGB"))
        }
    }
}

enum CanvasInk: Int, CaseIterable {
    case red = 0xF74227, yellow = 0xFFCB1F, blue = 0x327FEB
    case green = 0x1C9D65, black = 0x15171C, white = 0xFFFFFF

    var color: CGColor {
        CGColor(srgbRed: CGFloat(rawValue >> 16) / 255, green: CGFloat((rawValue >> 8) & 255) / 255,
                blue: CGFloat(rawValue & 255) / 255, alpha: 1)
    }

    var name: String {
        switch self {
        case .red: tr("Rot", "Red")
        case .yellow: tr("Gelb", "Yellow")
        case .blue: tr("Blau", "Blue")
        case .green: tr("Grün", "Green")
        case .black: tr("Schwarz", "Black")
        case .white: tr("Weiß", "White")
        }
    }
}

extension CGPoint {
    func canvasDistance(to point: CGPoint) -> CGFloat { hypot(point.x - x, point.y - y) }
    func limited(to rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(x, rect.minX), rect.maxX), y: min(max(y, rect.minY), rect.maxY))
    }
}

extension CGRect {
    init(spanning a: CGPoint, _ b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
    var isValidRegion: Bool {
        !isEmpty && origin.x.isFinite && origin.y.isFinite && width.isFinite && height.isFinite
            && maxX.isFinite && maxY.isFinite
    }
    var lowerRight: CGPoint { CGPoint(x: maxX, y: maxY) }
    var centerPoint: CGPoint { CGPoint(x: midX, y: midY) }
}

/// A layer's points always stay in uncropped source space. Bézier arrows use an
/// on-curve middle handle, converted to a quadratic control point at draw time.
struct CanvasLayer: Identifiable {
    var id = UUID()
    let tool: CanvasTool
    var a: CGPoint
    var b: CGPoint
    var ink: CanvasInk = .red
    var weight: CGFloat = 8
    var opacity: CGFloat = 1
    var bend: CGPoint?
    var trail: [CGPoint] = []
    var text = ""
    var overlay: CGImage?
    var filled = false

    var isSegment: Bool { tool == .line || tool == .arrow }
    var radius: CGFloat { max(11, weight * 1.85) * max(1, CGFloat(text.count) * 0.47) }
    var fontSize: CGFloat { max(12, weight * 3.2) }

    private func line(_ value: String, size: CGFloat, color: CGColor) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attr = NSAttributedString(string: value, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        return CTLineCreateWithAttributedString(attr)
    }

    private var lines: [CTLine] {
        text.components(separatedBy: "\n").map { line($0, size: fontSize, color: ink.color) }
    }

    var bounds: CGRect {
        switch tool {
        case .number:
            return CGRect(x: a.x - radius, y: a.y - radius, width: radius * 2, height: radius * 2)
        case .text:
            let textLines = lines
            let width = textLines.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }.max() ?? 0
            return CGRect(x: a.x, y: a.y, width: max(1, ceil(width)), height: fontSize * CGFloat(textLines.count) * 1.25)
        case .pencil, .arrow:
            return path.boundingBoxOfPath
        default:
            return CGRect(spanning: a, b)
        }
    }

    var handles: [CGPoint] {
        switch tool {
        case .arrow: [a, b, bend ?? CGRect(spanning: a, b).centerPoint]
        case .line: [a, b]
        case .rectangle, .ellipse, .redact, .highlight, .select: [a, b]
        default: []
        }
    }

    private var path: CGPath {
        let result = CGMutablePath()
        let box = CGRect(spanning: a, b)
        switch tool {
        case .ellipse: result.addEllipse(in: box)
        case .rectangle: result.addRect(box)
        case .pencil:
            result.move(to: a)
            for point in trail { result.addLine(to: point) }
            result.addLine(to: b)
        case .line, .arrow:
            result.move(to: a)
            var tangent = a
            if let bend, tool == .arrow {
                tangent = CGPoint(x: 2 * bend.x - box.midX, y: 2 * bend.y - box.midY)
                result.addQuadCurve(to: b, control: tangent)
            } else {
                result.addLine(to: b)
            }
            if tool == .arrow {
                let angle = atan2(tangent.y - b.y, tangent.x - b.x)
                let length = min(max(10, weight * 4.0), a.canvasDistance(to: b) * 0.5)
                for side: CGFloat in [-0.46, 0.46] {
                    result.move(to: b)
                    result.addLine(to: CGPoint(x: b.x + length * cos(angle + side), y: b.y + length * sin(angle + side)))
                }
            }
        default: break
        }
        return result
    }

    func contains(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        switch tool {
        case .line, .arrow, .pencil, .ellipse, .rectangle:
            let shape = path
            if filled && (tool == .ellipse || tool == .rectangle) && shape.contains(point) { return true }
            return shape.copy(strokingWithWidth: weight + 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 2).contains(point)
        case .number: return point.canvasDistance(to: a) <= radius + tolerance
        default: return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    func offset(dx: CGFloat, dy: CGFloat) -> Self {
        var next = self
        let transform = CGAffineTransform(translationX: dx, y: dy)
        next.a = a.applying(transform)
        next.b = b.applying(transform)
        next.bend = bend?.applying(transform)
        next.trail = trail.map { $0.applying(transform) }
        return next
    }

    /// Keep a translated redaction fully inside the crop. Dragging it off an
    /// edge must not silently reduce its area or erase it. A crop can already
    /// intersect the original mask, in which case only its visible part moves.
    func translated(dx: CGFloat, dy: CGFloat, in crop: CGRect) -> Self {
        guard tool == .redact else { return offset(dx: dx, dy: dy) }
        let visible = bounds.integral.intersection(crop)
        guard visible.isValidRegion else { return self }
        var result = self
        let minX = min(crop.maxX - visible.width, max(crop.minX, visible.minX + dx.rounded()))
        let minY = min(crop.maxY - visible.height, max(crop.minY, visible.minY + dy.rounded()))
        result.a = CGPoint(x: minX, y: minY)
        result.b = CGPoint(x: minX + visible.width, y: minY + visible.height)
        return result
    }

    var accessibleName: String {
        if overlay != nil { return tr("Bildebene", "Image layer") }
        return tool.label.name
    }

    private func drawText(_ line: CTLine, baseline: CGPoint, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: baseline.x, y: baseline.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }

    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if let overlay {
            context.setAlpha(opacity)
            context.drawUpright(overlay, in: bounds)
            return
        }
        context.setFillColor(ink.color)
        context.setStrokeColor(ink.color)
        context.setLineWidth(weight)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setAlpha(opacity)
        switch tool {
        case .line, .arrow, .pencil, .ellipse, .rectangle:
            context.addPath(path)
            context.drawPath(using: filled && (tool == .rectangle || tool == .ellipse) ? .fill : .stroke)
        case .highlight:
            context.setAlpha(0.7 * opacity)
            context.setBlendMode(.multiply)
            let r = min(4, min(bounds.width, bounds.height) * 0.1)
            context.addPath(CGPath(roundedRect: bounds, cornerWidth: r, cornerHeight: r, transform: nil))
            context.fillPath()
        case .text:
            for (index, line) in lines.enumerated() {
                drawText(line, baseline: CGPoint(x: a.x, y: a.y + fontSize * (1 + CGFloat(index) * 1.25)), in: context)
            }
        case .number:
            context.fillEllipse(in: bounds)
            let contrast: CanvasInk = (ink == .white || ink == .yellow) ? .black : .white
            let label = line(text, size: max(11, weight * 1.95), color: contrast.color)
            let rect = CTLineGetBoundsWithOptions(label, .useGlyphPathBounds)
            drawText(label, baseline: CGPoint(x: a.x - rect.midX, y: a.y + rect.midY), in: context)
        case .redact:
            context.applyMask(bounds.integral)
        default: break
        }
    }
}

extension CGContext {
    /// Destination context has a top-left origin, like the document.
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }

    func applyMask(_ rect: CGRect) {
        saveGState()
        setShouldAntialias(false)
        setBlendMode(.copy)
        setAlpha(1)
        setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        fill(rect)
        restoreGState()
    }
}

/// Distances are measured between pixel boundaries, never in screen points.
/// Angles follow image conventions (positive clockwise from the x axis).
struct CanvasMeasurement {
    let sourceStart: CGPoint
    let sourceEnd: CGPoint
    let dx: CGFloat
    let dy: CGFloat
    var distance: CGFloat { hypot(dx, dy) }
    var degrees: CGFloat { distance == 0 ? 0 : atan2(dy, dx) * 180 / .pi }
    var summary: String {
        String(format: "%.2f px   ·   Δx %.1f   Δy %.1f   ·   %.1f°", distance, dx, dy, degrees)
    }

    init(from start: CGPoint, to end: CGPoint, transform: CGAffineTransform, snap: Bool) {
        func convert(_ point: CGPoint) -> CGPoint {
            let raw = point.applying(transform)
            return snap ? CGPoint(x: raw.x.rounded(), y: raw.y.rounded()) : raw
        }
        let a = convert(start), b = convert(end)
        dx = b.x - a.x
        dy = b.y - a.y
        let inverse = transform.inverted()
        sourceStart = a.applying(inverse)
        sourceEnd = b.applying(inverse)
    }
}
