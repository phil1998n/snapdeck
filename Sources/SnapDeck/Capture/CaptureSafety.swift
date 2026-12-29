import AppKit

/// Reserve before any synchronous permission dialog. A late callback from
/// an interrupted operation cannot complete a later operation.
struct CaptureRequest<Value> {
    private(set) var id: UUID?
    private var value: Value?

    mutating func reserve(_ newValue: Value) -> UUID? {
        guard id == nil else { return nil }
        let token = UUID()
        id = token
        value = newValue
        return token
    }

    mutating func take(_ token: UUID) -> Value? {
        guard id == token else { return nil }
        defer { id = nil; value = nil }
        return value
    }
}

struct CaptureScreenChoice {
    let id: CGDirectDisplayID
    let frame: CGRect

    static func select(_ screens: [Self], requested: CGDirectDisplayID?, pointer: CGPoint?) -> CGDirectDisplayID? {
        if let requested {
            guard requested != kCGNullDirectDisplay, screens.contains(where: { $0.id == requested }) else { return nil }
            return requested
        }
        guard let pointer else { return nil }
        let hit = screens.first { $0.frame.contains(pointer) } ?? screens.first {
            pointer.x >= $0.frame.minX && pointer.x <= $0.frame.maxX &&
            pointer.y >= $0.frame.minY && pointer.y <= $0.frame.maxY
        }
        return hit?.id
    }
}

struct CaptureSessionState {
    let onConsole: Bool
    let loggedIn: Bool
    let foreground: pid_t?
    let protectedUI: Bool

    var active: Bool { onConsole && loggedIn && (foreground ?? 0) > 0 && !protectedUI }

    func permits(initiator: pid_t?, access: Bool, displayActive: Bool) -> Bool {
        active && foreground == initiator && access && displayActive
    }
}

/// Quartz frames use global top-left points. Keep all visible layers for
/// safety checks, including system windows absent from SCShareableContent.
struct ScrollWindowRecord: Equatable {
    let window: CaptureWindow
    let layer: Int
    let opacity: Double
    let systemOwner: Bool

    init(window: CaptureWindow, layer: Int = 0, opacity: Double = 1, systemOwner: Bool = false) {
        self.window = window
        self.layer = layer
        self.opacity = opacity
        self.systemOwner = systemOwner
    }

    init?(_ row: [String: Any]) {
        guard let id = row[kCGWindowNumber as String] as? CGWindowID,
              let owner = row[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = row[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              let level = row[kCGWindowLayer as String] as? Int,
              let alpha = row[kCGWindowAlpha as String] as? Double else { return nil }
        self.init(window: CaptureWindow(id: id, owner: owner, frame: rect), layer: level, opacity: alpha,
                  systemOwner: ["Window Server","WindowServer"].contains(row[kCGWindowOwnerName as String] as? String ?? ""))
    }

    // Quartz returns front to back. Missing data above the target is unsafe.
    // Unrelated windows *behind* it cannot occlude it or receive the input.
    static func frontThroughTarget(_ id: CGWindowID, in rows: [[String:Any]]) -> [Self]? {
        var visible = [Self]()
        for row in rows {
            guard let record = Self(row) else { return nil }
            visible.append(record)
            if record.window.id == id { return visible }
        }
        return nil
    }

    static func visibleTarget(_ expected: CaptureWindow, region: CGRect, in records: [Self],
                              foreground: pid_t?, ownPID: pid_t) -> Bool {
        guard expected.id != kCGNullWindowID, expected.owner > 0, expected.owner != ownPID,
              foreground == expected.owner, !region.isNull, !region.isInfinite, !region.isEmpty,
              expected.frame.contains(region) else { return false }
        for record in records {
            let item = record.window
            guard record.opacity.isFinite else { return false }
            guard record.opacity > 0, !item.frame.isEmpty else { continue }
            if item.id == expected.id {
                return item == expected && record.layer == 0 && record.opacity == 1
            }
            if item.owner == ownPID { continue }
            if !item.frame.intersection(region).isEmpty { return false }
        }
        return false
    }
}
