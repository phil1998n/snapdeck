import AppKit

/// Boundary between a running scroll session and the operating system.
@MainActor protocol ScrollDriver: AnyObject {
    var scrollSessionPermitted: Bool { get }
    var scrollTargetVisible: Bool { get }
    func cancelFrame()
    func requestFrame(completion: @escaping CaptureController.Completion)
}

extension Coordinator: ScrollDriver {
    var scrollSessionPermitted: Bool { capture.scrollSessionPermitted }
    var scrollTargetVisible: Bool { capture.scrollTargetVisible }
    func cancelFrame() { capture.cancel() }
    func requestFrame(completion: @escaping CaptureController.Completion) {
        capture.nextScrollFrame(completion: completion)
    }
}

enum ScrollPanelPlacement {
    static let size = CGSize(width: 532,height: 164)
    static func place(in visible: CGRect, avoiding center: CGPoint,
                      selection: CGRect = .null, pointer: CGPoint? = nil) -> CGRect {
        let margin = min(22,max(0,(visible.width - size.width)/2),max(0,(visible.height - size.height)/2))
        let x = max(visible.minX,visible.maxX - size.width - margin)
        let y = max(visible.minY,visible.maxY - size.height - margin)
        let options = [
            CGPoint(x: x,y: visible.minY + margin), CGPoint(x: visible.minX + margin,y: visible.minY + margin),
            CGPoint(x: x,y: y), CGPoint(x: visible.minX + margin,y: y)
        ].map { CGRect(origin: $0,size: size).integral }
        // Keep the native wheel/trackpad path clear, especially at mouse-up.
        // On very large selections keep both the release point and center clear
        // and minimize the area covered by the controls.
        func score(_ rect: CGRect) -> CGFloat {
            let outer = rect.insetBy(dx: -12,dy: -12)
            let overlap = outer.intersection(selection)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            let blocked = (outer.contains(center) ? 2 : 0) + (pointer.map { outer.contains($0) } == true ? 1 : 0)
            return area + CGFloat(blocked) * 1_000_000
        }
        return options.min { score($0) < score($1) } ?? options[0]
    }
}
