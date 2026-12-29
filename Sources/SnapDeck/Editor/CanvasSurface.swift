import SwiftUI
import AppKit

struct CanvasViewport: Equatable {
    var zoom: CGFloat?
    var pan = CGPoint.zero

    func scale(for size: CGSize, in bounds: CGRect) -> CGFloat {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return 1 }
        if let zoom, zoom.isFinite, zoom > 0 { return min(32, zoom) }
        return min(1, max(1, bounds.width - 80) / size.width, max(1, bounds.height - 64) / size.height)
    }

    func matrix(for size: CGSize, in bounds: CGRect) -> CGAffineTransform {
        let factor = scale(for: size, in: bounds)
        let x = bounds.midX + pan.x - size.width * factor / 2
        let y = bounds.midY + pan.y - size.height * factor / 2
        return CGAffineTransform(a: factor, b: 0, c: 0, d: factor, tx: x, ty: y)
    }

    mutating func magnify(by multiplier: CGFloat, around anchor: CGPoint, size: CGSize, bounds: CGRect) {
        guard multiplier.isFinite, multiplier > 0, anchor.x.isFinite, anchor.y.isFinite else { return }
        let initial = scale(for: size, in: bounds)
        let fit = CanvasViewport().scale(for: size, in: bounds)
        let final = max(min(fit, 0.02), min(32, initial * multiplier))
        let ratio = final / initial
        let x = anchor.x - bounds.midX, y = anchor.y - bounds.midY
        pan = CGPoint(x: x - (x - pan.x) * ratio, y: y - (y - pan.y) * ratio)
        zoom = final
    }
}

struct CanvasBridge: NSViewRepresentable {
    @ObservedObject var document: CanvasDocument
    @Binding var viewport: CanvasViewport
    @Binding var editing: CanvasLayer?

    func makeNSView(context: Context) -> CanvasSurface { CanvasSurface(self) }

    func updateNSView(_ view: CanvasSurface, context: Context) {
        view.sync(self)
    }
}

@MainActor
final class CanvasSurface: NSView {
    private var bridge: CanvasBridge
    private var doc: CanvasDocument { bridge.document }
    private var scene: CanvasScene { doc.scene }
    private var outputMatrix: CGAffineTransform { bridge.viewport.matrix(for: doc.outputSize, in: bounds) }
    private var matrix: CGAffineTransform { scene.transform.concatenating(outputMatrix) }
    private var scale: CGFloat { hypot(matrix.a, matrix.b) }
    private var cropDrag: CropFrame.Drag?
    private var start: CGPoint?
    private var initial: CanvasLayer?
    private var draft: CanvasLayer?
    private var handle: Int?
    private var panStart: CGPoint?
    private var holdingSpace = false
    private var tool: CanvasTool
    private var revision: UInt64

    init(_ bridge: CanvasBridge) {
        self.bridge = bridge
        tool = bridge.document.tool
        revision = bridge.document.revision
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(tr("Arbeitsfläche", "Canvas"))
        setAccessibilityHelp(tr("Mit Wahltaste und Pfeil nach oben oder unten Ebenen auswählen. Pfeiltasten verschieben.",
                                "Use Option and Up or Down to select layers. Arrow keys move the selection."))
        refreshAccessibility()
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { window.makeFirstResponder(self) }
    }

    private func refreshAccessibility() {
        let size = doc.cropFrame?.pixels.size ?? doc.outputSize
        let name = doc.selected?.accessibleName ?? doc.tool.label.name
        let status = doc.message.map { " · " + $0 } ?? ""
        setAccessibilityValue("\(name) · \(Int(size.width)) × \(Int(size.height)) px" + status)
    }

    func sync(_ new: CanvasBridge) {
        let enteringCrop = new.document.tool == .crop && (new.document !== doc || tool != .crop)
        if new.document !== doc || new.document.revision != revision || new.document.tool != tool {
            cancel()
            revision = new.document.revision
            tool = new.document.tool
            window?.invalidateCursorRects(for: self)
        }
        bridge = new
        if enteringCrop { window?.makeFirstResponder(self) }
        if doc.cropFrame != nil { window?.invalidateCursorRects(for: self) }
        refreshAccessibility()
        needsDisplay = true
    }

    override func resetCursorRects() {
        let cursor: NSCursor = holdingSpace ? .openHand : (doc.tool == .select ? .arrow : .crosshair)
        addCursorRect(bounds, cursor: cursor)
        guard !holdingSpace, let crop = doc.cropFrame else { return }
        let box = crop.sourceRect.applying(matrix)
        if crop.pixels != crop.extent, box.width > 18, box.height > 18 {
            let inside = box.insetBy(dx: 9, dy: 9).intersection(bounds)
            if inside.isValidRegion { addCursorRect(inside, cursor: .openHand) }
        }
        if box.height > 18 {
            for x in [box.minX, box.maxX] {
                let edge = CGRect(x: x - 9, y: box.minY + 9, width: 18, height: box.height - 18)
                if edge.intersects(bounds) { addCursorRect(edge.intersection(bounds), cursor: .resizeLeftRight) }
            }
        }
        if box.width > 18 {
            for y in [box.minY, box.maxY] {
                let edge = CGRect(x: box.minX + 9, y: y - 9, width: box.width - 18, height: 18)
                if edge.intersects(bounds) { addCursorRect(edge.intersection(bounds), cursor: .resizeUpDown) }
            }
        }
    }

    private func local(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func source(_ event: NSEvent) -> CGPoint { local(event).applying(matrix.inverted()) }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        var preview = scene
        if let draft, draft.tool != .measure {
            if let index = preview.layers.firstIndex(where: { $0.id == draft.id }) {
                preview.layers[index] = draft
            } else { preview.layers.append(draft) }
        }
        let frame = CGRect(origin: .zero, size: doc.outputSize).applying(outputMatrix)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -6), blur: 20, color: CGColor(gray: 0, alpha: 0.19))
        context.setFillColor(NSColor.controlBackgroundColor.cgColor)
        context.fill(frame)
        context.restoreGState()
        context.saveGState()
        context.clip(to: frame)
        context.concatenate(outputMatrix)
        do {
            try preview.drawInteractive(in: context)
        } catch {
            context.restoreGState()
            (error.localizedDescription as NSString).draw(at: frame.origin, withAttributes: [.foregroundColor: NSColor.systemRed])
            return
        }
        context.restoreGState()

        let accent = CanvasInk.yellow.color
        context.setLineWidth(2)
        context.setStrokeColor(accent)
        if let crop = doc.cropFrame {
            crop.draw(in: context, output: frame, matrix: matrix)
        } else if doc.tool == .measure, let result = doc.measurement {
            let a = result.sourceStart.applying(matrix), b = result.sourceEnd.applying(matrix)
            context.saveGState()
            context.setLineCap(.round)
            context.setStrokeColor(CGColor(gray: 0, alpha: 0.7))
            context.setLineWidth(4)
            context.strokeLineSegments(between: [a, b])
            context.setStrokeColor(accent)
            context.setLineWidth(2)
            context.strokeLineSegments(between: [a, b])
            context.restoreGState()
            drawHandles([result.sourceStart, result.sourceEnd], in: context)
        } else if doc.tool == .select, let layer = draft ?? doc.selected {
            if !layer.isSegment {
                context.stroke(layer.bounds.applying(matrix).insetBy(dx: -1, dy: -1))
            }
            drawHandles(layer.handles, in: context)
        }
    }

    private func drawHandles(_ points: [CGPoint], in context: CGContext) {
        context.setLineWidth(2)
        context.setFillColor(CanvasInk.white.color)
        context.setStrokeColor(CanvasInk.black.color)
        for point in points {
            let center = point.applying(matrix)
            context.addEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
            context.drawPath(using: .fillStroke)
        }
    }

    private func cancel() {
        if doc.pendingRegion === self { doc.pendingRegion = nil }
        cropDrag = nil
        start = nil
        draft = nil
        initial = nil
        handle = nil
        panStart = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        revision = doc.revision
        tool = doc.tool
        cancel()
        doc.message = nil
        if holdingSpace || event.modifierFlags.contains(.option) {
            let p = local(event), pan = bridge.viewport.pan
            panStart = CGPoint(x: p.x - pan.x, y: p.y - pan.y)
            return
        }
        if let crop = doc.cropFrame {
            cropDrag = CropFrame.Drag(frame: crop, point: local(event), matrix: matrix)
            return
        }
        let point = source(event)
        if doc.tool == .select {
            start = point
            if let layer = doc.selected,
               let index = layer.handles.firstIndex(where: { $0.applying(matrix).canvasDistance(to: local(event)) < 9 }) {
                initial = layer
                handle = index
            } else if scene.crop.contains(point), let layer = doc.hit(point, tolerance: 4 / scale) {
                doc.selectedID = layer.id
                if event.clickCount == 2 && layer.tool == .text {
                    bridge.editing = layer
                } else { initial = layer }
            } else { doc.selectedID = nil }
            if initial?.tool == .redact { doc.pendingRegion = self }
            return
        }
        if doc.tool == .color {
            let pixel = local(event).applying(outputMatrix.inverted())
            guard CGRect(origin: .zero, size: doc.outputSize).contains(pixel) else { return }
            do {
                let sample = try CanvasSample.read(from: doc.render(), at: pixel, radius: doc.samplingRadius)
                doc.sampledHex = sample.hex
                let area = try CanvasSample.region(in: doc.outputSize, at: pixel, radius: doc.samplingRadius)
                doc.message = "sRGB \(sample.hex)   α \(sample.alpha)/255   ·   \(Int(area.width)) × \(Int(area.height)) px   ·   (\(Int(pixel.x)), \(Int(pixel.y)))"
            } catch { doc.message = error.localizedDescription }
            return
        }
        // Accept overshoot at the edge for full-width masks.
        let first = point.limited(to: scene.crop)
        guard first.applying(matrix).canvasDistance(to: local(event)) <= 12 else { return }
        let layer = doc.makeLayer(doc.tool, at: first, to: first)
        switch doc.tool {
        case .text: bridge.editing = layer
        case .number: doc.append(layer)
        default:
            if layer.tool == .redact { doc.pendingRegion = self }
            start = first
            draft = layer
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard revision == doc.revision, tool == doc.tool else { cancel(); return }
        if let base = panStart {
            bridge.viewport.pan = CGPoint(x: local(event).x - base.x, y: local(event).y - base.y)
            return
        }
        if let cropDrag {
            let frame = cropDrag.updated(to: local(event), constrained: event.modifierFlags.contains(.shift))
            doc.setCropPixels(frame.pixels)
            needsDisplay = true
            return
        }
        guard let start else { return }
        let end = source(event).limited(to: scene.crop)
        let shift = event.modifierFlags.contains(.shift)
        defer { needsDisplay = true }
        if var layer = initial {
            // Merely clicking near a handle must not change its geometry.
            if source(event).canvasDistance(to: start) * scale < 0.5 {
                draft = nil
                return
            }
            switch handle {
            case 0: layer.a = end
            case 1: layer.b = end
            case 2: layer.bend = end
            default: layer = layer.translated(dx: end.x - start.x, dy: end.y - start.y, in: scene.crop)
            }
            draft = layer
        } else if draft != nil {
            var next = end
            if shift {
                let x = end.x - start.x, y = end.y - start.y
                if draft?.isSegment == true || doc.tool == .measure {
                    let step = CGFloat.pi / 4
                    let angle = (atan2(y, x) / step).rounded() * step
                    let distance = hypot(x, y)
                    next = CGPoint(x: start.x + distance * cos(angle), y: start.y + distance * sin(angle))
                } else if [.ellipse, .rectangle].contains(doc.tool) {
                    let side = max(abs(x), abs(y))
                    next = CGPoint(x: start.x + (x < 0 ? -side : side), y: start.y + (y < 0 ? -side : side))
                }
            }
            next = next.limited(to: scene.crop)
            if let previous = draft?.b, doc.tool == .pencil, previous.canvasDistance(to: next) * scale > 0.5 {
                if let count = draft?.trail.count, count >= CanvasDocument.maxTrailCount {
                    // Decimate old points instead of ending a long stroke abruptly.
                    if let trail = draft?.trail {
                        draft?.trail = stride(from: 0, to: trail.count, by: 2).map { trail[$0] }
                    }
                }
                draft?.trail.append(previous)
            }
            draft?.b = next
            if doc.tool == .highlight {
                let half = max(4, doc.weight * 1.5)
                let horizontal = abs(next.y - start.y) < half / 2 && abs(next.x - start.x) > half
                draft?.a = horizontal ? CGPoint(x: start.x, y: start.y - half).limited(to: scene.crop) : start
                if horizontal { draft?.b = CGPoint(x: next.x, y: start.y + half).limited(to: scene.crop) }
            }
            if doc.tool == .measure {
                doc.measure(from: start, to: next)
            } else if doc.tool == .redact {
                let box = CGRect(spanning: start, next).integral
                doc.message = "\(Int(box.width)) × \(Int(box.height)) px"
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if cropDrag != nil {
            mouseDragged(with: event)
            cropDrag = nil
            window?.invalidateCursorRects(for: self)
            return
        }
        guard start != nil else { panStart = nil; return }
        mouseDragged(with: event)
        guard var layer = draft else { cancel(); return }
        if layer.tool == .measure { start = nil; return }
        defer { cancel() }
        if layer.tool == .redact { doc.message = nil }
        if let original = initial {
            guard layer.a != original.a || layer.b != original.b || layer.bend != original.bend else { return }
            guard !layer.bounds.intersection(scene.crop).isNull else { return }
            if layer.tool == .redact {
                let mask = layer.bounds.integral.intersection(scene.crop)
                guard !mask.isEmpty else { return }
                layer.a = mask.origin
                layer.b = mask.lowerRight
            }
            if !layer.isSegment && layer.tool != .pencil && layer.bounds.isEmpty { return }
            doc.replace(layer)
            return
        }
        switch layer.tool {
        case .redact: doc.redact(layer.bounds)
        case .pencil: doc.append(layer)
        case .line, .arrow:
            if layer.a != layer.b { doc.append(layer) }
        case .rectangle, .ellipse, .highlight:
            if !layer.bounds.isEmpty { doc.append(layer) }
        default: break
        }
    }

    override func magnify(with event: NSEvent) {
        guard start == nil, cropDrag == nil else { return }
        bridge.viewport.magnify(by: 1 + event.magnification, around: local(event), size: doc.outputSize, bounds: bounds)
    }

    override func scrollWheel(with event: NSEvent) {
        guard start == nil, cropDrag == nil else { return }
        let amount: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        if event.modifierFlags.contains(.command) {
            bridge.viewport.magnify(by: exp(event.scrollingDeltaY * amount / 180), around: local(event), size: doc.outputSize, bounds: bounds)
        } else {
            bridge.viewport.pan.x += event.scrollingDeltaX * amount
            bridge.viewport.pan.y += event.scrollingDeltaY * amount
        }
    }

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if (start != nil || cropDrag != nil) && event.keyCode != 53 { return }
        if doc.cropFrame != nil && !modifiers.contains(.command) {
            switch event.keyCode {
            case 53:
                cancel()
                doc.cancelCrop()
            case 36, 76: doc.applyCrop()
            case 123...126:
                let step: CGFloat = modifiers.contains(.shift) ? 10 : 1
                let dx: CGFloat = event.keyCode == 123 ? -step : (event.keyCode == 124 ? step : 0)
                let dy: CGFloat = event.keyCode == 126 ? -step : (event.keyCode == 125 ? step : 0)
                doc.moveCrop(x: dx, y: dy)
            case 49:
                holdingSpace = true
                window?.invalidateCursorRects(for: self)
            default: break
            }
            needsDisplay = true
            return
        }
        if modifiers == .option && (event.keyCode == 125 || event.keyCode == 126) {
            doc.cycleSelection(backwards: event.keyCode == 126)
            return
        }
        if modifiers.contains(.command) && modifiers.intersection([.control, .option]).isEmpty {
            switch key {
            case "0": bridge.viewport = CanvasViewport()
            case "1": bridge.viewport = CanvasViewport(zoom: 1)
            case "=", "+", "-":
                bridge.viewport.magnify(by: key == "-" ? 0.8 : 1.25, around: bounds.centerPoint, size: doc.outputSize, bounds: bounds)
            case "d" where modifiers == .command:
                if !event.isARepeat { doc.duplicate() }
            default: super.keyDown(with: event)
            }
            return
        }
        if !event.modifierFlags.intersection([.option, .control]).isEmpty {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 49:
            holdingSpace = true
            window?.invalidateCursorRects(for: self)
        case 53:
            cancel()
            doc.choose(.select)
        case 51, 117: doc.removeSelection()
        case 36:
            if let layer = doc.selected, layer.tool == .text { bridge.editing = layer }
        case 123...126:
            guard doc.selected != nil else { super.keyDown(with: event); return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -step : (event.keyCode == 124 ? step : 0)
            let dy: CGFloat = event.keyCode == 126 ? -step : (event.keyCode == 125 ? step : 0)
            doc.nudge(dx: dx, dy: dy)
        default:
            if let tool = CanvasTool(rawValue: key) { doc.choose(tool) }
            else { super.keyDown(with: event) }
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            holdingSpace = false
            window?.invalidateCursorRects(for: self)
        } else { super.keyUp(with: event) }
    }

    override func resignFirstResponder() -> Bool {
        holdingSpace = false
        cancel()
        return super.resignFirstResponder()
    }
}
