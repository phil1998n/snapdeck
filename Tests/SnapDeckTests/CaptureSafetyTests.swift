import CoreGraphics
import Foundation
import Testing
@testable import SnapDeck

/// Pure safety decisions. No running application, display queries, TCC checks,
/// Accessibility requests, event creation or window-server calls.
@Suite("Capture • request, session and visibility")
struct CaptureSafetyTests {
    @Test func aReentrantRequestCannotStealCompletion() throws {
        var request = CaptureRequest<Int>()
        let firstToken = request.reserve(1)
        let first = try #require(firstToken)
        let duplicate = request.reserve(2)
        #expect(duplicate == nil)
        let result = request.take(first)
        #expect(result == 1)
        let secondToken = request.reserve(3)
        let second = try #require(secondToken)
        let stale = request.take(first)
        #expect(stale == nil && request.id == second)
        let latest = request.take(second)
        let repeated = request.take(second)
        #expect(latest == 3 && repeated == nil && request.id == nil)
    }

    @Test func explicitScreenIsNeverReplacedByPointerScreen() {
        let left = CaptureScreenChoice(id: 21, frame: CGRect(x: -1600, y: 120, width: 1600, height: 900))
        let main = CaptureScreenChoice(id: 22, frame: CGRect(x: 0, y: 0, width: 1728, height: 1117))
        let pointer = CGPoint(x: -1, y: 600)
        #expect(CaptureScreenChoice.select([left, main], requested: 22, pointer: pointer) == 22)
        #expect(CaptureScreenChoice.select([left], requested: 22, pointer: pointer) == nil)
        #expect(CaptureScreenChoice.select([left, main], requested: nil, pointer: pointer) == 21)
        #expect(CaptureScreenChoice.select([left, main], requested: nil, pointer: CGPoint(x: 0, y: 600)) == 22)
        #expect(CaptureScreenChoice.select([main], requested: nil, pointer: pointer) == nil)
        #expect(CaptureScreenChoice.select([main], requested: nil, pointer: nil) == nil)
    }

    @Test func captureRequiresEveryLiveSessionPredicate() {
        for mask in 0..<128 {
            let state = CaptureSessionState(onConsole: mask & 1 != 0, loggedIn: mask & 2 != 0,
                                            foreground: mask & 4 == 0 ? nil : (mask & 8 == 0 ? 77 : 42),
                                            protectedUI: mask & 16 == 0)
            let permitted = state.permits(initiator: 42, access: mask & 32 != 0, displayActive: mask & 64 != 0)
            #expect(permitted == (mask == 127))
        }
    }

    @Test func visibilityRespectsOwnerGeometryAndOcclusion() {
        let display = CGRect(x: -1800, y: -280, width: 1800, height: 960)
        let local = CGRect(x: 60, y: 40, width: 800, height: 600)
        let frame = CaptureGeometry.quartzWindow(local, on: display)
        #expect(frame == CGRect(x: -1740, y: 40, width: 800, height: 600))
        let region = CGRect(x: -1500, y: 140, width: 400, height: 260)
        let target = CaptureWindow(id: 17, owner: 42, frame: frame)
        let row = ScrollWindowRecord(window: target)
        func allowed(_ rows: [ScrollWindowRecord], pid: pid_t? = 42) -> Bool {
            ScrollWindowRecord.visibleTarget(target, region: region, in: rows, foreground: pid, ownPID: 900)
        }
        #expect(allowed([row]))
        #expect(!allowed([row], pid: nil))
        #expect(!allowed([row], pid: 24))
        #expect(!allowed([.init(window: .init(id: 17, owner: 89, frame: frame))]))
        #expect(!allowed([.init(window: .init(id: 19, owner: 42, frame: frame))]))
        #expect(!allowed([.init(window: .init(id: 17, owner: 42, frame: frame.offsetBy(dx: 1, dy: 0)))]))
        #expect(!allowed([.init(window: target, opacity: 0.6)]))
        let sameApp = ScrollWindowRecord(window: .init(id: 22, owner: 42, frame: CGRect(x: 10, y: 0, width: 40, height: 20)))
        #expect(allowed([sameApp, row]))
        let corner = CGRect(x: -1101, y: 398, width: 30, height: 30)
        let menu = ScrollWindowRecord(window: .init(id: 77, owner: 99, frame: corner), layer: 22)
        #expect(!allowed([menu, row]))
        #expect(allowed([row, menu]))
        let controls = ScrollWindowRecord(window: .init(id: 81, owner: 900, frame: region), layer: 3)
        #expect(allowed([controls, row]))
    }
}
