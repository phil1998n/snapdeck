import AppKit

enum ScrollSelectionError: LocalizedError {
    case missing, covered, changed, inactive, metadata, edge, foreign, translucent, layerPixels, helperPixels

    case interrupted, declined, approvalTimeout, focusTimeout, staleRequest

    var errorDescription: String? {
        switch self {
        case .interrupted:
            return tr("S7 · Die Verarbeitung wurde unterbrochen. Das aktuelle Teilbild wurde nicht übernommen.",
                      "S7 · Processing was interrupted. The current frame was discarded.")
        case .declined:
            return tr("S7-D · Sichtprüfung abgebrochen. Es wurde kein weiteres Bild aufgenommen.",
                      "S7-D · Visibility check cancelled. No additional image was captured.")
        case .approvalTimeout:
            return tr("S7-T · Die Freigabe ist nach 30 Sekunden abgelaufen. Bitte erneut starten.",
                      "S7-T · Approval timed out after 30 seconds. Please start again.")
        case .focusTimeout:
            return tr("S7-F · Das Zielfenster wurde nach der Freigabe nicht wieder aktiv. Bitte dort neu starten.",
                      "S7-F · The target did not regain focus after approval. Restart in that window.")
        case .staleRequest:
            return tr("S7-R · Die Anfrage ist nicht mehr aktuell. Bitte die Aufnahme neu starten.",
                      "S7-R · The request is no longer active. Please restart capture.")
        case .missing:
            return tr("S1 · Kein aufnehmbares Fenster gefunden. Wähle nur den Seiteninhalt.",
                      "S1 · No capturable window found. Select just the page content.")
        case .covered:
            return tr("S2-Z · Vor dem Ziel liegt jetzt ein anderes Fenster. Einblendungen schließen und erneut auswählen.",
                      "S2-Z · A different window is now in front of the target. Dismiss overlays and select again.")
        case .edge:
            return tr("S2-E · Der Ausschnitt reicht über den Fensterrand. Innerhalb der gestrichelten Linie bleiben.",
                      "S2-E · The selection crosses a window edge. Stay within the dashed outline.")
        case .foreign:
            return tr("S2-F · Ein Fenster einer anderen App liegt vor der Auswahl. Zielfenster nach vorne holen.",
                      "S2-F · Another app window is in front of the selection. Bring the target window forward.")
        case .translucent:
            return tr("S2-A · Das Zielfenster ist nicht vollständig deckend. Übergang abwarten oder anderes Fenster wählen.",
                      "S2-A · The target window is translucent. Wait for the transition or select another window.")
        case .layerPixels:
            return tr("S2-L · Eine höhere Ebene überlappt die Seite und die Bilder weichen ab. Einblendungen schließen und ruhigen Ausschnitt wählen.",
                      "S2-L · A higher layer overlaps the page and the images differ. Dismiss overlays and select a static area.")
        case .helperPixels:
            return tr("S2-H · Ein weiteres Fenster derselben App überlappt die Seite und die Bilder weichen ab. Pop-ups schließen und erneut versuchen.",
                      "S2-H · Another window of this app overlaps the page and the images differ. Close pop-ups and retry.")
        case .changed:
            return tr("S3 · Fenster oder Position haben sich geändert. Bitte erneut auswählen.",
                      "S3 · The window or its position changed. Please select again.")
        case .inactive:
            return tr("S4 · Das gewählte Fenster ist nicht aktiv. Aktiviere es und starte die Aufnahme erneut.",
                      "S4 · The selected window is inactive. Activate it and start capture again.")
        case .metadata:
            return tr("S5 · Die Fensterreihenfolge ist nicht eindeutig. Bitte Einblendungen schließen und erneut versuchen.",
                      "S5 · Window order could not be verified. Close overlays and try again.")
        }
    }
}

/// Both snapshots use Quartz global points. Compare each API to its own
/// original bounds, allowing rounding only between APIs, never across time.
struct ScrollTarget {
    let quartz: CaptureWindow
    let shareable: CaptureWindow
    let region: CGRect

    static func select(region: CGRect, records: [ScrollWindowRecord?], windows: [CaptureWindow],
                       ownPID: pid_t) throws -> Self {
        guard !region.isNull, !region.isInfinite, !region.isEmpty else { throw CaptureError.size }
        for record in records {
            guard let record else { throw ScrollSelectionError.metadata }
            let item = record.window
            if item.owner == ownPID { continue }
            guard record.opacity.isFinite, (0...1).contains(record.opacity),
                  !item.frame.isNull, !item.frame.isInfinite else { throw ScrollSelectionError.metadata }
            guard record.opacity > 0, !item.frame.intersection(region).isEmpty else { continue }
            guard record.layer == 0, record.opacity == 1, item.frame.contains(region)
            else { throw ScrollSelectionError.covered }
            guard item.id != kCGNullWindowID, item.owner > 0,
                  let match = windows.first(where: { $0.id == item.id && $0.owner == item.owner })
            else { throw ScrollSelectionError.missing }
            let a = item.frame, b = match.frame
            guard b.contains(region), abs(a.minX-b.minX) <= 1, abs(a.maxX-b.maxX) <= 1,
                  abs(a.minY-b.minY) <= 1, abs(a.maxY-b.maxY) <= 1
            else { throw ScrollSelectionError.changed }
            return Self(quartz: item, shareable: match, region: region)
        }
        throw ScrollSelectionError.missing
    }

    func verify(records: [ScrollWindowRecord?], windows: [CaptureWindow], ownPID: pid_t) throws {
        guard windows.contains(shareable) else { throw ScrollSelectionError.changed }
        let current = try Self.select(region: region, records: records, windows: windows, ownPID: ownPID)
        guard current.quartz.id == quartz.id else { throw ScrollSelectionError.covered }
        guard current.quartz == quartz, current.shareable == shareable else { throw ScrollSelectionError.changed }
    }
}

struct ScrollFocus {
    let initiator: pid_t
    let ownPID: pid_t
    var target: pid_t?

    func permits(_ pid: pid_t?) -> Bool {
        guard let pid, pid > 0 else { return false }
        return pid == initiator || pid == ownPID || pid == target
    }

    func ready(_ pid: pid_t?, active: Bool) -> Bool {
        active && target != nil && pid == target && target != ownPID
    }
}
