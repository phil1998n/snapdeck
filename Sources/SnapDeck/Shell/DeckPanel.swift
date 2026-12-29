import SwiftUI

enum DeckLayout {
    static let width: CGFloat = 312
    static let compactHeight: CGFloat = 328
    static let rowHeight: CGFloat = 184
    static let gap: CGFloat = 10
    static let chrome: CGFloat = 66

    static func frame(visible: CGRect, count: Int, left: Bool, expanded: Bool) -> CGRect {
        let w = min(width,visible.width)
        let inset = min(22,max(0,(visible.width - w)/2))
        let bottom = min(24,max(0,(visible.height - compactHeight)/2))
        let rows = CGFloat(max(1,min(20,count)))
        let requested = expanded ? max(compactHeight,chrome + rows * rowHeight + (rows-1)*gap) : compactHeight
        let height = min(requested,visible.height - bottom * 2)
        return CGRect(x: left ? visible.minX + inset : visible.maxX - inset - w,
                      y: visible.minY + bottom,width: w,height: height)
    }

    // Only the visible panel participates. The region above a folded deck
    // remains completely free for interaction with the underlying application.
    static func transition(inside: Bool, expanded: Bool, hover: Bool, count: Int,
                           pressed: Bool, dragging: Bool, modal: Bool) -> Bool? {
        guard !pressed, !dragging, !modal else { return nil }
        if inside && hover && !expanded && count > 1 { return true }
        if !inside && expanded { return false }
        return nil
    }
}

// A single window resize happens before revealing more content, or after
// hiding it. A change of display or size interrupts the transition immediately.
struct DeckTransition {
    static let duration: CFTimeInterval = 0.125
    let startFrame: CGRect
    let finalFrame: CGRect
    let animated: Bool
    let expanding: Bool

    init(from old: CGRect, to target: CGRect, expanding: Bool, animate: Bool) {
        self.expanding = expanding
        finalFrame = target
        animated = animate && old.origin == target.origin && old.width == target.width
            && (expanding ? target.height > old.height : target.height < old.height)
        startFrame = animated && !expanding ? old : target
    }

    var compactHeight: CGFloat { min(DeckLayout.compactHeight,startFrame.height) }

    func revealBounds(flipped: Bool, open: Bool) -> CGRect {
        let h = open ? startFrame.height : compactHeight
        return CGRect(x: 0,y: flipped ? startFrame.height - h : 0,width: startFrame.width,height: h)
    }
}

@MainActor private final class DeckHost: NSHostingView<DeckView> {
    var interactive = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { interactive ? super.hitTest(point) : nil }
}

// The hosts retain their identity and layout while the compositor reveals
// the fan. In particular there are no per-frame window or scroll view resizes.
@MainActor private final class DeckStage: NSView {
    let pile: DeckHost
    let fan: DeckHost
    private var region: NSTrackingArea?

    init(owner: Coordinator) {
        pile = DeckHost(rootView: DeckView(app: owner,store: owner.store,wide: false))
        fan = DeckHost(rootView: DeckView(app: owner,store: owner.store,wide: true))
        super.init(frame: .zero)
        wantsLayer = true
        for host in [fan,pile] {
            host.sizingOptions = []
            host.wantsLayer = true
            host.isHidden = true
            addSubview(host)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // inVisibleRect follows the panel automatically. Replacing the tracker
        // during layout would produce spurious exit/enter pairs under the mouse.
        guard region == nil else { return }
        let area = NSTrackingArea(rect: .zero,options: [.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.enabledDuringMouseDrag],
                                  owner: self,userInfo: nil)
        addTrackingArea(area)
        region = area
    }
    override func mouseEntered(with event: NSEvent) { (window as? DeckPanel)?.pointer(inside: true) }
    override func mouseExited(with event: NSEvent) { (window as? DeckPanel)?.pointer(inside: false) }

    func finish(expanded: Bool) {
        pile.isHidden = expanded
        fan.isHidden = !expanded
        fan.layer?.mask = nil
        pile.layer?.removeAnimation(forKey: "deckFade")
        fan.layer?.removeAnimation(forKey: "deckFade")
    }

    func prepare(_ change: DeckTransition) {
        finish(expanded: change.expanding)
        pile.interactive = !change.expanding
        fan.interactive = change.expanding
        pile.frame = CGRect(x: 0,y: 0,width: change.startFrame.width,height: change.compactHeight)
        if change.expanding || change.animated {
            fan.frame = CGRect(origin: .zero,size: change.startFrame.size)
        }
        if change.animated {
            pile.isHidden = false
            fan.isHidden = false
        }
        layoutSubtreeIfNeeded()
    }

    func reveal(_ change: DeckTransition) {
        guard let layer = fan.layer else { return }
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        mask.cornerRadius = 20
        let flipped = layer.isGeometryFlipped
        let start = change.revealBounds(flipped: flipped,open: !change.expanding)
        let end = change.revealBounds(flipped: flipped,open: change.expanding)
        mask.anchorPoint = CGPoint(x: 0,y: flipped ? 1 : 0)
        mask.position = CGPoint(x: 0,y: flipped ? layer.bounds.height : 0)
        mask.bounds = CGRect(origin: .zero,size: end.size)
        layer.mask = mask
        let reveal = CABasicAnimation(keyPath: "bounds.size.height")
        reveal.fromValue = start.height
        reveal.toValue = end.height
        reveal.duration = DeckTransition.duration
        reveal.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mask.add(reveal,forKey: "deckReveal")
        for host in [pile,fan] {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = host.interactive ? 0 : 1
            fade.toValue = host.interactive ? 1 : 0
            fade.duration = reveal.duration
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            host.layer?.add(fade,forKey: "deckFade")
        }
    }
}

@MainActor final class DeckPanel: NSPanel {
    weak var owner: Coordinator?
    private var scheduled: Task<Void,Never>?
    private var dragging = false
    private var entered = false
    private var ignoreUntilExit = false
    private var wide = false
    private var animationID: UUID?

    func display(owner: Coordinator, frame target: CGRect, expanded: Bool, animated: Bool) {
        self.owner = owner
        let changed = wide != expanded
        let change = DeckTransition(from: frame,to: target,expanding: expanded,
                                    animate: animated && changed && isVisible && !dragging
                                      && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        wide = expanded
        animationID = nil
        scheduled?.cancel()
        let stage: DeckStage
        if let current = contentView as? DeckStage {
            stage = current
        } else {
            animationBehavior = .none
            stage = DeckStage(owner: owner)
            contentView = stage
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != change.startFrame { setFrame(change.startFrame,display: false,animate: false) }
        stage.prepare(change)
        if change.animated {
            let id = UUID()
            animationID = id
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor in self?.complete(change,id: id) }
            }
            stage.reveal(change)
        }
        CATransaction.commit()
        if !isVisible { orderFrontRegardless() }
        if !expanded && changed { ignoreUntilExit = target.contains(NSEvent.mouseLocation) }
        if !change.animated { pointer(inside: target.contains(NSEvent.mouseLocation)) }
    }

    private func complete(_ change: DeckTransition,id: UUID) {
        guard id == animationID, let stage = contentView as? DeckStage else { return }
        animationID = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.finish(expanded: change.expanding)
        if frame != change.finalFrame { setFrame(change.finalFrame,display: false,animate: false) }
        CATransaction.commit()
        pointer(inside: frame.contains(NSEvent.mouseLocation))
    }

    func pointer(inside: Bool) {
        if inside { entered = true }
        guard animationID == nil else { return }
        scheduled?.cancel()
        if !inside {
            ignoreUntilExit = false
            if !wide { entered = false }
        }
        guard inside || entered else { return }
        guard inside != wide, !dragging, !ignoreUntilExit else { return }
        scheduled = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(inside ? 220 : 240)) } catch { return }
            self?.settle()
        }
    }

    private func settle() {
        guard let owner, owner.deckPanel === self, isVisible, !owner.suspended,
              !owner.capturing, owner.scroll == nil, !dragging else { return }
        let inside = frame.contains(NSEvent.mouseLocation)
        let pressed = NSEvent.pressedMouseButtons != 0
        let modal = NSApp.modalWindow != nil || attachedSheet != nil
        if pressed || modal {
            pointer(inside: inside)
            return
        }
        let hover = owner.prefs.object(forKey: "hover") as? Bool ?? true
        guard let expand = DeckLayout.transition(inside: inside,expanded: wide,hover: hover,
                                                count: owner.store.deck.count,pressed: pressed,
                                                dragging: dragging,modal: modal) else { return }
        owner.showDeck(expand)
    }

    func dragChanged(_ active: Bool) {
        dragging = active
        scheduled?.cancel()
        if !active { pointer(inside: frame.contains(NSEvent.mouseLocation)) }
    }

    override func close() {
        animationID = nil
        scheduled?.cancel()
        super.close()
    }
}
