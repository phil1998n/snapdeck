import AppKit

/// Only explicitly whitelisted fields can reach the clipboard. Aliases start
/// again at W1 on every selection. No titles, identifiers or image samples.
struct ScrollDiagnostic: LocalizedError {
    let reason: ScrollSelectionError
    let report: String
    // Session-local lookup keys only. Never interpolate these into report.
    var localOwners = [String:pid_t]()

    @MainActor func appLabels(resolve: (pid_t) -> String?) -> String {
        localOwners.keys.sorted().map { key in
            let label = localOwners[key].flatMap(resolve) ?? tr("Unbekannt","Unknown")
            return key + " · " + label
        }.joined(separator: "\n")
    }
    var errorDescription: String? { reason.errorDescription }

    static func interruption(at stage: ScrollTrace.Stage) -> Self {
        Self(reason: .interrupted,report: "SnapDeck 1.0.1 b14 | interrupted | stage=\(stage.rawValue)")
    }

    @MainActor func pasteboardItem() -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        return item.setString(report,forType: .string) ? item : nil
    }

    @MainActor @discardableResult
    func copy(to board: NSPasteboard) -> Bool {
        guard let item = pasteboardItem() else { return false }
        board.prepareForNewContents(with: .currentHostOnly)
        return board.writeObjects([item])
    }
}

@MainActor final class ScrollTrace {
    enum Stage: String {
        case selection, orderOut, focus, settling, beforeTarget, afterTarget
        case authorization, approved, focusReturn, delivery, firstFrame, stitch, output, retry
        case frozenComparison, liveComparison, afterComparison, accepted, monitor
    }

    private var aliases = [CGWindowID:Int]()
    private var entries = [String]()
    private var localOwners = [String:pid_t]()
    private let region: CGRect
    private let own: pid_t
    private let target: CaptureWindow?
    private let selectedOwner: pid_t?
    private let trigger: CaptureTrigger?
    private var stage = Stage.selection

    init(region: CGRect, ownPID: pid_t, target: CaptureWindow?, front: pid_t?, trigger: CaptureTrigger? = nil) {
        self.region = region
        self.trigger = trigger
        own = ownPID
        self.target = target
        selectedOwner = target?.owner ?? front
        if let target { aliases[target.id] = 1 }
    }

    private func category(_ pid: pid_t?, system: Bool = false) -> String {
        guard let pid else { return "none" }
        if pid == own { return "own" }
        if pid == selectedOwner { return "same" }
        return system ? "system" : "other"
    }

    private func number(_ n: CGFloat) -> String {
        guard n.isFinite, abs(n) <= 1_000_000 else { return "?" }
        return String(Double((n*2).rounded())/2)
    }

    func record(_ phase: Stage, _ rows: [ScrollWindowRecord?], front: pid_t?, shareable: [CaptureWindow]? = nil) {
        stage = phase
        if phase == .selection, let front { localOwners["Start"] = front }
        var lines = ["\(phase.rawValue) front=\(category(front))"]
        for entry in rows {
            guard let row = entry else { lines.append("incomplete"); break }
            let w = row.window
            let isTarget = w.id == target?.id
            if !isTarget && (w.frame.intersection(region).isEmpty || lines.count > 8) { continue }
            if aliases[w.id] == nil && aliases.count < 64 { aliases[w.id] = aliases.count + 1 }
            let name = aliases[w.id].map { "W\($0)" } ?? "W+"
            if phase == .selection && name != "W+" && w.owner > 0 { localOwners[name] = w.owner }
            let rect = [w.frame.minX-region.minX,w.frame.minY-region.minY,w.frame.width,w.frame.height]
                .map(number).joined(separator: ",")
            let opacity = (0...1).contains(row.opacity) ? String(Int((row.opacity*1000).rounded())) : "?"
            let sc = shareable.map { list in
                list.contains(w) ? "exact" : list.contains { $0.id == w.id && $0.owner == w.owner } ? "bounds" : "absent"
            } ?? "-"
            lines.append("\(name) \(category(w.owner,system: row.systemOwner)) layer=\(row.layer) xywh=\(rect) alpha1000=\(opacity) sc=\(sc)")
            if isTarget { break }
        }
        let block = lines.joined(separator: "\n")
        if entries.last != block {
            if entries.count >= 10 { entries.remove(at: 3) }
            entries.append(block)
        }
    }

    func mark(_ phase: Stage) { stage = phase }

    func failure(_ reason: ScrollSelectionError) -> ScrollDiagnostic {
        let header = "SnapDeck 1.0.1 b14 | \(reason) | stage=\(stage.rawValue) | crop=\(number(region.width))x\(number(region.height)) pt | target=\(target == nil ? "-" : "W1")"
        let source = trigger.map { $0 == .shortcut ? " trigger=shortcut" : " trigger=menu" } ?? ""
        return ScrollDiagnostic(reason: reason,report: ([header + source] + entries).joined(separator: "\n"),localOwners: localOwners)
    }
}
