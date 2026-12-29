import AppKit

/// A Quartz window's global alpha is not its per-pixel coverage. This plan
/// nominates a single window. Admission of an ambiguous manual capture also
/// requires a byte comparison with the frozen preview the user selected.
struct ScrollWindowPlan {
    let target: ScrollTarget
    private let overlaps: [ScrollWindowRecord]

    static func guides(records: [ScrollWindowRecord?], windows: [CaptureWindow],
                       display: CGRect, ownPID: pid_t) -> [CaptureWindow] {
        let byID = Dictionary(windows.map { ($0.id,$0) },uniquingKeysWith: { first,_ in first })
        return records.compactMap { row in
            guard let row, row.layer == 0, row.opacity == 1, row.window.owner != ownPID,
                  let match = byID[row.window.id], match.owner == row.window.owner else { return nil }
            let valid = match.frame.intersection(row.window.frame).intersection(display)
            guard !valid.isEmpty else { return nil }
            return CaptureWindow(id: match.id,owner: match.owner,frame: CaptureGeometry.localWindow(valid,on: display))
        }
    }

    var requiresComparison: Bool { !overlaps.isEmpty }

    /// Only the user's frozen selection may nominate an inactive window.
    /// No pixel read is authorized until the target is active and refreshed.
    static func nominate(region: CGRect,records: [ScrollWindowRecord?],windows: [CaptureWindow],
                         initiator: pid_t?,ownPID: pid_t) throws -> (plan: Self, focus: ScrollFocus) {
        guard let initiator, initiator > 0 else { throw ScrollSelectionError.inactive }
        let plan = try Self(region: region,records: records,windows: windows,foreground: initiator,
                            ownPID: ownPID,selection: true)
        return (plan,ScrollFocus(initiator: initiator,ownPID: ownPID,target: plan.target.quartz.owner))
    }

    init(region: CGRect, records: [ScrollWindowRecord?], windows: [CaptureWindow],
         foreground: pid_t?, ownPID: pid_t) throws {
        try self.init(region: region,records: records,windows: windows,foreground: foreground,
                      ownPID: ownPID,selection: false)
    }

    private init(region: CGRect, records: [ScrollWindowRecord?], windows: [CaptureWindow],
                 foreground: pid_t?, ownPID: pid_t, selection: Bool) throws {
        guard !region.isNull, !region.isEmpty, !region.isInfinite else { throw CaptureError.size }
        var pending = [ScrollWindowRecord]()
        for entry in records {
            guard let row = entry else { throw ScrollSelectionError.metadata }
            let item = row.window
            if item.owner == ownPID { continue }
            guard (0...1).contains(row.opacity), !item.frame.isNull, !item.frame.isInfinite
            else { throw ScrollSelectionError.metadata }
            guard row.opacity > 0, !item.frame.intersection(region).isEmpty else { continue }
            if row.layer != 0 || !item.frame.contains(region) {
                guard item.id != kCGNullWindowID, item.owner > 0, pending.count < 32
                else { throw ScrollSelectionError.metadata }
                pending.append(row)
                continue
            }
            guard row.opacity == 1 else { throw ScrollSelectionError.translucent }
            // A foreign normal window partially covering the candidate blocks
            // even nomination. Higher layers still require proof, but they say
            // nothing about which app owned focus when the shortcut fired.
            guard !pending.contains(where: { $0.layer == 0 && $0.window.owner != item.owner })
            else { throw ScrollSelectionError.foreign }
            guard selection || pending.isEmpty || item.owner == foreground || foreground == ownPID
            else { throw ScrollSelectionError.foreign }
            target = try ScrollTarget.select(region: region,records: [row],windows: windows,ownPID: ownPID)
            overlaps = pending
            return
        }
        throw pending.contains(where: { $0.layer == 0 }) ? ScrollSelectionError.edge : ScrollSelectionError.missing
    }

    /// Rebuild the front stack without rebinding the selected window. This
    /// only establishes eligibility for a manual check, never visibility.
    func refreshed(records: [ScrollWindowRecord?], windows: [CaptureWindow], front: pid_t?, ownPID: pid_t) throws -> Self {
        guard front == target.quartz.owner else { throw ScrollSelectionError.inactive }
        guard windows.contains(target.shareable) else { throw ScrollSelectionError.changed }
        let current = try Self(region: target.region,records: records,windows: windows,foreground: front,ownPID: ownPID)
        guard current.target.quartz.id == target.quartz.id else { throw ScrollSelectionError.covered }
        guard current.target.quartz == target.quartz, current.target.shareable == target.shareable else {
            throw ScrollSelectionError.changed
        }
        return current
    }

    func sameStack(as other: Self) -> Bool {
        target.quartz == other.target.quartz && target.shareable == other.target.shareable &&
        target.region == other.target.region && overlaps == other.overlaps
    }

    /// The frozen preview and any explicitly authorized, current comparison
    /// crop are temporary. Only the isolated target can enter the stitcher.
    func confirm(first: CGImage, preview: CGImage?) throws {
        guard requiresComparison else { return }
        guard let preview, first.width == preview.width, first.height == preview.height,
              first.width <= 8192, first.height <= 8192, first.width * first.height <= 8_388_608
        else { throw Stitcher.Failure.frameSize }
        let bounds = CGRect(x: 0,y: 0,width: first.width,height: first.height)
        guard let a = CaptureGeometry.copyPixels(bounds,from: first)?.dataProvider?.data,
              let b = CaptureGeometry.copyPixels(bounds,from: preview)?.dataProvider?.data,
              CFDataGetLength(a) == first.width * first.height * 4,
              CFEqual(a,b) else {
            throw overlaps.contains(where: { $0.layer == 0 }) ? ScrollSelectionError.helperPixels : ScrollSelectionError.layerPixels
        }
    }

    // Strict verification within a sample. A change requires a new plan.
    func manualRows(_ rows: [ScrollWindowRecord]) -> [ScrollWindowRecord] {
        rows.filter { !overlaps.contains($0) }
    }

    func verify(records: [ScrollWindowRecord?], windows: [CaptureWindow], ownPID: pid_t) throws {
        let rows = records.filter { row in
            guard let row else { return true }
            return !overlaps.contains(row)
        }
        try target.verify(records: rows,windows: windows,ownPID: ownPID)
    }
}
