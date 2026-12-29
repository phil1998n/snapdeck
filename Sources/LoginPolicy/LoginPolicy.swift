import Foundation
import Darwin

/// Shared with the small, per-user login item. The normal application entry
/// point never consults this gate, so manual starts always work.
public enum LoginMode: String, CaseIterable {
    case off, everyLogin, firstLogin
    public static let mainID = "io.github.phil1998n.SnapDeck"
    public static let helperID = mainID + ".Login"
    public static let preference = "login.mode"
    public static let selectedBoot = "login.selectedBoot"
    public static let completedBoot = "login.completedBoot"

    public init(stored: String?) { self = stored.flatMap(Self.init(rawValue:)) ?? .off }

    public func shouldOpen(boot: Int?, selected: Int, completed: Int) -> Bool {
        switch self {
        case .off: return false
        case .everyLogin: return true
        case .firstLogin:
            guard let boot, boot > 0 else { return false }
            return boot != selected && boot != completed
        }
    }

    /// The kernel boot time is local to this Mac. No device identifiers.
    public static func bootTime() -> Int? {
        var mib: [Int32] = [CTL_KERN,KERN_BOOTTIME]
        var stamp = timeval()
        var size = MemoryLayout.size(ofValue: stamp)
        guard sysctl(&mib,2,&stamp,&size,nil,0) == 0,
              size == MemoryLayout.size(ofValue: stamp), stamp.tv_sec > 0 else { return nil }
        return stamp.tv_sec
    }

    public static func parent(of helper: URL) -> URL? {
        guard helper.lastPathComponent == "SnapDeckLogin.app" else { return nil }
        var parent = helper.deletingLastPathComponent()
        for part in ["LoginItems","Library","Contents"] {
            guard parent.lastPathComponent == part else { return nil }
            parent.deleteLastPathComponent()
        }
        return parent.pathExtension == "app" ? parent : nil
    }
}
