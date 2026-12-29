import AppKit

enum CaptureTrigger {
    case shortcut, menu

    func capturesOnRelease(_ mode: CaptureMode) -> Bool {
        switch mode {
        case .window, .display: return false
        case .scroll: return true
        default: return self == .shortcut
        }
    }
}

/// A nonactivating panel leaves the target application and its selection intact.
@MainActor
final class CapturePanel: NSPanel {
    private let selection: CaptureSelection

    init(frame: CGRect, image: CGImage, mode: CaptureMode, windows: [CaptureWindow],
         trigger: CaptureTrigger = .menu, scrollWindows: [CaptureWindow] = [], perform: @escaping (CaptureChoice) -> Void) {
        selection = CaptureSelection(size: frame.size, image: image, mode: mode,
                                     windows: windows, trigger: trigger, scrollWindows: scrollWindows, perform: perform)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        isFloatingPanel = true
        level = .popUpMenu
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = selection
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func present() {
        makeKeyAndOrderFront(nil)
        makeFirstResponder(selection)
        selection.updatePointer(mouseLocationOutsideOfEventStream)
        if !isKeyWindow { selection.resolve(.cancel) }
    }

    var selectingScroll: Bool { selection.selectingScroll }

    func dismiss() {
        selection.perform = nil
        ignoresMouseEvents = true
        orderOut(nil)
        close()
    }

    override func resignKey() {
        super.resignKey()
        selection.resolve(.cancel)
    }

    override func cancelOperation(_ sender: Any?) { selection.resolve(.cancel) }
}

private enum CapturePalette {
    static let yellow = NSColor(srgbRed: 1, green: 203 / 255, blue: 31 / 255, alpha: 1)
    static let ink = NSColor(srgbRed: 21 / 255, green: 23 / 255, blue: 28 / 255, alpha: 1)
}

@MainActor
final class CaptureSelection: NSView {
    let image: CGImage
    let geometry: CaptureGeometry
    let windows: [CaptureWindow]
    var perform: ((CaptureChoice) -> Void)?
    private var mode: CaptureMode
    private let trigger: CaptureTrigger
    private var pointer = CGPoint.zero
    private var selected: CGRect?
    private var target: CaptureWindow?
    private var anchor: CGPoint?
    private var previous: CGPoint?
    private let scrollWindows: [CaptureWindow]
    private var retryScroll = false
    private var scrollOrigin: CGPoint?

    // Compare the actual outward-rounded pixel crop to window edges in local
    // AppKit points. A small helper at the press point need not be the target.
    var scrollGuide: (outline: CGRect, outside: Bool)? {
        guard mode == .scroll else { return nil }
        let start = scrollOrigin ?? pointer
        let hit = scrollWindows.first { $0.frame.contains(start) }
        guard let selected, let pixels = geometry.pixelRect(for: selected) else {
            return hit.map { ($0.frame.intersection(bounds),false) }
        }
        let aligned = CaptureGeometry.localWindow(geometry.sourceRect(pixels),on: bounds)
        if let match = scrollWindows.first(where: { $0.frame.contains(aligned) }) {
            // A larger window behind the pressed one cannot extend its edge.
            if let hit, hit.owner != match.owner {
                return (hit.frame.intersection(bounds),true)
            }
            return (match.frame.intersection(bounds),false)
        }
        guard let edge = hit ?? scrollWindows.first(where: { $0.frame.intersects(aligned) }) else { return nil }
        return (edge.frame.intersection(bounds),true)
    }

    private var resizeRatio: CGFloat = 1
    private var moving = false
    private var space = false
    private var toolbar = NSView()
    private var buttons = [NSButton]()
    private var tracking: NSTrackingArea?
    private var lastPixel: CGPoint?
    private var lastHex = ""
    private let modes: [(CaptureMode, String, String)] = [
        (.region, "viewfinder", tr("Bereich", "Area")), (.window, "macwindow", tr("Fenster", "Window")),
        (.display, "display", tr("Bildschirm", "Screen")), (.scroll, "scroll", tr("Scrollen", "Scroll")),
        (.text, "text.viewfinder", tr("Text", "Text"))
    ]

    init(size: CGSize, image: CGImage, mode: CaptureMode, windows: [CaptureWindow],
         trigger: CaptureTrigger = .menu, scrollWindows: [CaptureWindow] = [], perform: @escaping (CaptureChoice) -> Void) {
        self.image = image
        self.mode = mode
        self.trigger = trigger
        self.windows = windows
        self.scrollWindows = scrollWindows
        self.perform = perform
        let rect = CGRect(origin: .zero, size: size)
        geometry = CaptureGeometry(frame: rect, pixels: CGSize(width: image.width, height: image.height))
        super.init(frame: rect)
        wantsLayer = true
        configureToolbar()
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cancelOperation(_ sender: Any?) { resolve(.cancel) }
    override func rightMouseDown(with event: NSEvent) { resolve(.cancel) }

    var selectingScroll: Bool { mode == .scroll }

    override func hitTest(_ point: NSPoint) -> NSView? {
        perform == nil ? nil : super.hitTest(point)
    }

    func resolve(_ choice: CaptureChoice) {
        let callback = perform
        perform = nil
        callback?(choice)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: mode == .window ? .pointingHand : .crosshair)
        if !toolbar.isHidden { addCursorRect(toolbar.frame, cursor: .arrow) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func configureToolbar() {
        toolbar.wantsLayer = true
        toolbar.layer?.cornerRadius = 15
        toolbar.layer?.backgroundColor = CapturePalette.ink.cgColor
        toolbar.frame.size = CGSize(width: 504, height: 66)
        addSubview(toolbar)
        for (i, entry) in modes.enumerated() {
            let item = NSButton(title: entry.2, target: self, action: #selector(changeMode(_:)))
            item.image = NSImage(systemSymbolName: entry.1, accessibilityDescription: entry.2)
            item.imagePosition = .imageAbove
            item.isBordered = false
            item.focusRingType = .none
            item.wantsLayer = true
            item.layer?.cornerRadius = 9
            item.font = .systemFont(ofSize: 11, weight: .medium)
            item.tag = i
            item.frame = CGRect(x: 8 + 70 * i, y: 8, width: 68, height: 50)
            toolbar.addSubview(item)
            buttons.append(item)
        }
        let divider = NSView(frame: CGRect(x: 361, y: 17, width: 1, height: 32))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.24).cgColor
        toolbar.addSubview(divider)
        let button = NSButton(title: tr("Aufnehmen", "Capture"), target: self, action: #selector(confirm))
        button.frame = CGRect(x: 375, y: 11, width: 120, height: 44)
        button.isBordered = false
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 14, weight: .semibold)
        button.wantsLayer = true
        button.layer?.cornerRadius = 9
        button.layer?.backgroundColor = CapturePalette.yellow.cgColor
        button.contentTintColor = CapturePalette.ink
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .foregroundColor: CapturePalette.ink, .font: NSFont.systemFont(ofSize: 14, weight: .semibold)
        ])
        toolbar.addSubview(button)
        refreshToolbar()
    }

    private func refreshToolbar() {
        for button in buttons {
            let active = modes[button.tag].0 == mode
            let color: NSColor = active ? CapturePalette.ink : .white
            button.contentTintColor = color
            button.attributedTitle = NSAttributedString(string: modes[button.tag].2, attributes: [
                .foregroundColor: color, .font: NSFont.systemFont(ofSize: 11, weight: .medium)
            ])
            button.layer?.backgroundColor = active ? CapturePalette.yellow.cgColor : nil
        }
        placeToolbar()
    }

    private func placeToolbar() {
        defer { window?.invalidateCursorRects(for: self) }
        guard let rect = selected, !rect.isEmpty, anchor == nil, mode != .window,
              bounds.width > toolbar.frame.width + 12 else { toolbar.isHidden = true; return }
        toolbar.isHidden = false
        let x = min(max(6, rect.midX - toolbar.frame.width / 2), bounds.width - toolbar.frame.width - 6)
        var y = rect.minY - toolbar.frame.height - 16
        if y < 36 {
            y = rect.maxY + 16
            if y + toolbar.frame.height > bounds.height - 6 { y = 36 }
        }
        toolbar.setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
    }

    @objc private func changeMode(_ button: NSButton) {
        if mode == .display { selected = nil }
        mode = modes[button.tag].0
        if mode == .window {
            selected = nil
            target = nil
        } else if mode == .display { selected = bounds }
        refreshToolbar()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    @objc private func confirm() {
        guard anchor == nil, perform != nil else { return }
        if mode == .window {
            if let target { resolve(.window(target,pointer)) }
            else if trigger == .shortcut { resolve(.cancel) }
        } else if let selected, !selected.isEmpty {
            if trigger.capturesOnRelease(mode) {
                guard let pixels = geometry.pixelRect(for: selected) else { resolve(.cancel); return }
                let pointSample = mode == .color && pixels.width == 1 && pixels.height == 1
                guard pointSample || (selected.width >= 2 && selected.height >= 2) else { resolve(.cancel); return }
                if mode == .scroll && (pixels.width < 8 || pixels.height < 16) { resolve(.cancel); return }
            }
            if scrollGuide?.outside == true {
                retryScroll = true
                needsDisplay = true
                return
            }
            resolve(.area(selected, mode))
        }
    }

    func updatePointer(_ point: CGPoint) {
        pointer = CGPoint(x: min(max(0, point.x), bounds.width), y: min(max(0, point.y), bounds.height))
        if mode == .window {
            target = bounds.contains(point) ? windows.first { $0.frame.contains(pointer) } : nil
            selected = target?.frame.intersection(bounds)
        }
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { updatePointer(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) {
        if mode == .window {
            target = nil
            selected = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard perform != nil else { return }
        window?.makeFirstResponder(self)
        updatePointer(event.locationInWindow)
        if mode == .window || mode == .display { confirm(); return }
        if event.clickCount > 1, selected?.contains(pointer) == true { confirm(); return }
        if mode == .scroll {
            scrollOrigin = pointer
            if retryScroll { selected = nil; retryScroll = false }
        }
        anchor = pointer
        previous = pointer
        moving = false
        resizeRatio = 1
        if let rect = selected, !rect.isEmpty {
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY)
            ]
            if let corner = corners.first(where: { abs($0.x - pointer.x) < 7 && abs($0.y - pointer.y) < 7 }) {
                resizeRatio = rect.width / rect.height
                anchor = CGPoint(x: 2 * rect.midX - corner.x, y: 2 * rect.midY - corner.y)
            } else if rect.contains(pointer) { moving = true }
            else { selected = nil }
        }
        placeToolbar()
    }

    private func shift(_ dx: CGFloat, _ dy: CGFloat) {
        guard let rect = selected else { return }
        let x = min(max(dx, -rect.minX), bounds.maxX - rect.maxX)
        let y = min(max(dy, -rect.minY), bounds.maxY - rect.maxY)
        selected = rect.offsetBy(dx: x, dy: y)
        if let anchor { self.anchor = CGPoint(x: anchor.x + x, y: anchor.y + y) }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = anchor, let last = previous else { return }
        updatePointer(event.locationInWindow)
        if moving || (space && selected != nil) {
            shift(pointer.x - last.x, pointer.y - last.y)
        } else {
            selected = CaptureGeometry.drag(from: origin, to: pointer,
                                            ratio: event.modifierFlags.contains(.shift) ? resizeRatio : nil)
        }
        previous = pointer
    }

    override func mouseUp(with event: NSEvent) {
        guard perform != nil, let origin = anchor else { return }
        if event.locationInWindow != previous { mouseDragged(with: event) }
        if selected?.isEmpty != false, mode == .color, pointer == origin {
            let pixel = geometry.pixel(at: origin)
            let source = geometry.sourceRect(CGRect(origin: pixel, size: CGSize(width: 1, height: 1)))
            selected = CGRect(x: source.minX, y: bounds.maxY - source.maxY, width: source.width, height: source.height)
        }
        moving = false
        previous = nil
        anchor = nil
        if trigger.capturesOnRelease(mode) {
            guard let selected, !selected.isEmpty else { resolve(.cancel); return }
            confirm()
            return
        }
        placeToolbar()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = (event.modifierFlags.contains(.shift) ? 10 : 1) * bounds.width / geometry.pixels.width
        switch event.keyCode {
        case 53: resolve(.cancel)
        case 36, 76: confirm()
        case 49: space = true
        case 123...126 where mode != .window && mode != .display && anchor == nil:
            switch event.keyCode {
            case 123: shift(-step, 0)
            case 124: shift(step, 0)
            case 125: shift(0, -step)
            default: shift(0, step)
            }
            placeToolbar()
        default: super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { space = false }
        else { super.keyUp(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .none
        context.draw(image, in: bounds)
        let shade = NSBezierPath(rect: bounds)
        shade.windingRule = .evenOdd
        if let rect = selected, !rect.isEmpty { shade.append(NSBezierPath(rect: rect)) }
        CapturePalette.ink.withAlphaComponent(0.59).setFill()
        shade.fill()
        let guide = scrollGuide
        if let guide {
            context.saveGState()
            context.setLineDash(phase: 0,lengths: [8,5])
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(2)
            context.stroke(guide.outline.insetBy(dx: 2,dy: 2))
            context.restoreGState()
        }
        if let rect = selected, let pixels = geometry.pixelRect(for: rect) {
            drawSelection(rect, pixels: pixels, outside: guide?.outside == true)
        }
        let hint: String
        if guide?.outside == true {
            hint = tr("S2-E · Außerhalb des Fensters. Innerhalb der gestrichelten Linie neu aufziehen • esc abbrechen",
                      "S2-E · Outside the window. Redraw within the dashed outline • esc to cancel")
        } else if mode == .window {
            hint = tr("Fenster anklicken • gesamter Inhalt ohne Schatten • esc abbrechen",
                      "Click a window • entire contents without shadow • esc to cancel")
        } else if selected?.isEmpty != false {
            switch mode {
            case .scroll:
                hint = tr("1 · Bereich aufziehen und loslassen • Erst danach scrollen • esc abbrechen",
                          "1 · Drag across the page and release • Scroll afterwards • esc to cancel")
            case .color:
                hint = tr("Punkt anklicken oder Bereich aufziehen • esc abbrechen",
                          "Click a pixel or drag an area • esc to cancel")
            case _ where trigger.capturesOnRelease(mode):
                hint = tr("Bereich aufziehen • Loslassen nimmt auf • esc abbrechen",
                          "Drag an area • release to capture • esc to cancel")
            default:
                hint = tr("Bereich aufziehen • ⇧ Quadrat • esc abbrechen",
                          "Drag an area • ⇧ square • esc to cancel")
            }
        } else if mode == .scroll {
            hint = anchor == nil
                ? tr("↩ Auswahl bestätigen • danach im Fenster scrollen • esc abbrechen",
                     "↩ confirm the area • then scroll in the window • esc to cancel")
                : tr("1 · Loslassen • Sobald das Bedienfeld erscheint, im Fenster scrollen",
                     "1 · Release • Scroll in the window when the controls appear")
        } else if trigger.capturesOnRelease(mode) {
            hint = tr("Loslassen nimmt auf • Leertaste verschieben • ⇧ Verhältnis halten • esc abbrechen",
                      "Release to capture • Space to move • ⇧ lock ratio • esc to cancel")
        } else {
            hint = tr("Leertaste verschieben   ⇧ Verhältnis halten   ↩ aufnehmen   esc abbrechen",
                      "Space to move   ⇧ lock ratio   ↩ capture   esc to cancel")
        }
        let center = toolbar.isHidden ? bounds.midX : toolbar.frame.midX
        let y = toolbar.isHidden ? 20 : toolbar.frame.minY - 31
        badge(hint, center: CGPoint(x: center, y: y + 11), accent: false, size: 12)
        if mode != .window, mode != .display, (toolbar.isHidden || !toolbar.frame.contains(pointer)) {
            drawLoupe(context)
        }
    }

    private func drawSelection(_ rect: CGRect, pixels: CGRect, outside: Bool) {
        (outside ? NSColor.systemRed : CapturePalette.yellow).setStroke()
        let frame = NSBezierPath(rect: rect.insetBy(dx: min(0.5, rect.width / 2), dy: min(0.5, rect.height / 2)))
        frame.lineWidth = 1
        frame.stroke()
        let arm = min(30, rect.width / 3, rect.height / 3)
        let corners = NSBezierPath()
        corners.lineWidth = 6
        corners.lineJoinStyle = .round
        corners.lineCapStyle = .round
        corners.move(to: NSPoint(x: rect.minX, y: rect.maxY - arm))
        corners.line(to: NSPoint(x: rect.minX, y: rect.maxY))
        corners.line(to: NSPoint(x: rect.minX + arm, y: rect.maxY))
        corners.move(to: NSPoint(x: rect.maxX - arm, y: rect.minY))
        corners.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        corners.line(to: NSPoint(x: rect.maxX, y: rect.minY + arm))
        corners.stroke()
        let w = mode == .window ? target?.frame.width ?? rect.width : pixels.width
        let h = mode == .window ? target?.frame.height ?? rect.height : pixels.height
        let label = "\(Int(w)) × \(Int(h))" + (mode == .window ? " pt" : " px")
        badge(label, center: CGPoint(x: rect.minX + 61, y: min(rect.maxY + 24, bounds.height - 22)),
              accent: true, size: 14)
    }

    private func badge(_ title: String, center: CGPoint, accent: Bool, size: CGFloat) {
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: accent ? CapturePalette.ink : NSColor.white
        ])
        let extent = text.size()
        let x = max(13, min(bounds.width - extent.width - 13, center.x - extent.width / 2)).rounded()
        let y = (center.y - extent.height / 2).rounded()
        let rect = CGRect(x: x, y: y, width: extent.width, height: extent.height)
        (accent ? CapturePalette.yellow : CapturePalette.ink).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -10, dy: -5), xRadius: 8, yRadius: 8).fill()
        text.draw(at: rect.origin)
    }

    private func drawLoupe(_ context: CGContext) {
        let pixel = geometry.pixel(at: pointer)
        let diameter: CGFloat = 117
        let pitch: CGFloat = 9
        let y = max(68, min(bounds.height - diameter - 12, pointer.y - diameter / 2))
        var lens = CGRect(x: pointer.x + 24, y: y, width: diameter, height: diameter)
        if lens.maxX > bounds.maxX - 10 || (!toolbar.isHidden && toolbar.frame.intersects(lens)) {
            lens.origin.x = max(10, pointer.x - diameter - 24)
        }
        lens.origin.x = lens.origin.x.rounded()
        lens.origin.y = lens.origin.y.rounded()
        let source = CGRect(x: pixel.x - 6, y: pixel.y - 6, width: 13, height: 13)
        let part = source.intersection(CGRect(origin: .zero, size: geometry.pixels))
        guard let detail = image.cropping(to: part) else { return }
        let dst = CGRect(x: lens.minX + (part.minX - source.minX) * pitch,
                         y: lens.minY + (source.maxY - part.maxY) * pitch,
                         width: part.width * pitch, height: part.height * pitch)
        context.saveGState()
        context.addEllipse(in: lens)
        context.clip()
        context.setFillColor(CapturePalette.ink.cgColor)
        context.fill(lens)
        context.draw(detail, in: dst)
        context.setStrokeColor(NSColor.gray.withAlphaComponent(0.45).cgColor)
        context.setLineWidth(0.5)
        for i in 1...12 {
            let offset = CGFloat(i) * pitch
            context.move(to: CGPoint(x: lens.minX + offset, y: lens.minY))
            context.addLine(to: CGPoint(x: lens.minX + offset, y: lens.maxY))
            context.move(to: CGPoint(x: lens.minX, y: lens.minY + offset))
            context.addLine(to: CGPoint(x: lens.maxX, y: lens.minY + offset))
        }
        context.strokePath()
        let focus = lens.insetBy(dx: 6 * pitch, dy: 6 * pitch)
        context.setLineWidth(4)
        context.setStrokeColor(CapturePalette.ink.cgColor)
        context.stroke(focus)
        context.setLineWidth(2)
        context.setStrokeColor(CapturePalette.yellow.cgColor)
        context.stroke(focus)
        context.restoreGState()
        context.setStrokeColor(CapturePalette.ink.cgColor)
        context.setLineWidth(3)
        context.strokeEllipse(in: lens)
        if pixel != lastPixel {
            lastPixel = pixel
            lastHex = CaptureGeometry.hex(at: pixel, in: image) ?? "—"
        }
        badge("\(Int(pixel.x)), \(Int(pixel.y))  \(lastHex)",
              center: CGPoint(x: lens.midX, y: lens.minY - 21), accent: false, size: 12)
    }
}
