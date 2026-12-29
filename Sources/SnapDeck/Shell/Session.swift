import AppKit

/// Wake, screen wake and user switch notifications can arrive in any order.
/// Each resume clears only its matching reason.
struct SessionBarrier {
    enum Reason: Hashable { case sleep, displays, inactive, termination }
    private var reasons = Set<Reason>()
    var suspended: Bool { !reasons.isEmpty }
    @discardableResult mutating func suspend(_ reason: Reason) -> Bool {
        let wasOpen = reasons.isEmpty
        reasons.insert(reason)
        return wasOpen
    }
    @discardableResult mutating func resume(_ reason: Reason) -> Bool {
        guard reason != .termination, reasons.remove(reason) != nil else { return false }
        return reasons.isEmpty
    }
}

struct DisplayTarget: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat
    let name: String
    let rotation: Double

    var title: String {
        let size = "\(Int((frame.width * scale).rounded())) × \(Int((frame.height * scale).rounded()))"
        return name + " · " + size + " px"
    }

    func valid(in current: [DisplayTarget]) -> Bool {
        id != kCGNullDirectDisplay && current.contains(self)
    }

    @MainActor static func connected() -> [DisplayTarget] {
        NSScreen.screens.compactMap { screen in
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  CGDisplayIsActive(id) != 0, CGDisplayIsAsleep(id) == 0,
                  CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
            return Self(id: id, frame: screen.frame, scale: screen.backingScaleFactor,
                        name: screen.localizedName, rotation: CGDisplayRotation(id))
        }
    }

    @MainActor static func atPointer() -> DisplayTarget? {
        let targets = connected()
        let id = CaptureScreenChoice.select(targets.map { .init(id: $0.id,frame: $0.frame) },
                                            requested: nil,pointer: NSEvent.mouseLocation)
        return targets.first { $0.id == id }
    }
}

struct DisplayCommand {
    let target: DisplayTarget
    let mode: CaptureMode
}
