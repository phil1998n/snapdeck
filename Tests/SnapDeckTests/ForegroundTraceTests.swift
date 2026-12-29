import AppKit
import Testing
@testable import SnapDeck

@MainActor struct ForegroundTraceTests {
    let crop = CGRect(x: 0,y: 0,width: 640,height: 768)
    let w1 = CaptureWindow(id: 1,owner: 61,frame: CGRect(x: -120,y: -160,width: 1920,height: 1080))
    let w2 = CaptureWindow(id: 2,owner: 62,frame: CGRect(x: -120,y: -132,width: 1920,height: 960))
    let w3 = CaptureWindow(id: 3,owner: 63,frame: CGRect(x: -80,y: -64,width: 800,height: 480))
    var rows: [ScrollWindowRecord] { [.init(window: w1,layer: 20),.init(window: w2),.init(window: w3)] }

    @Test func traceAtSelection() throws {
        let trace = ScrollTrace(region: crop,ownPID: 20,target: nil,front: 40)
        trace.record(.selection,rows,front: 40,shareable: [w2,w3])
        #expect(trace.failure(.foreign).report == """
        SnapDeck 0.3.0 b10 | foreign | stage=selection | crop=640.0x768.0 pt | target=-
        selection front=same
        W1 other layer=20 xywh=-120.0,-160.0,1920.0,1080.0 alpha1000=1000 sc=absent
        W2 other layer=0 xywh=-120.0,-132.0,1920.0,960.0 alpha1000=1000 sc=exact
        W3 other layer=0 xywh=-80.0,-64.0,800.0,480.0 alpha1000=1000 sc=exact
        """)
        let stopped = trace.failure(.foreign)
        let names = [40:"ExampleStart",61:"ExampleOverlay",62:"ExampleTarget",63:"ExampleOther"]
        let revealed = stopped.appLabels { names[Int($0)] }
        #expect(revealed == "Start · ExampleStart\nW1 · ExampleOverlay\nW2 · ExampleTarget\nW3 · ExampleOther")
        let copied = try #require(stopped.pasteboardItem()?.string(forType: .string))
        #expect(!copied.contains("Example") && copied == stopped.report)
        #expect(w2.frame.contains(crop) && w3.frame.maxY == 416 && !w3.frame.contains(crop))
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try ScrollWindowPlan(region: crop,records: rows,windows: [w2,w3],foreground: 40,ownPID: 20)
        }
        for trigger in [CaptureTrigger.menu,.shortcut] {
            let capture = ScrollTrace(region: crop,ownPID: 20,target: w2,front: 40,trigger: trigger)
            capture.record(.selection,rows,front: 40,shareable: [w2,w3])
            let report = capture.failure(.inactive).report
            #expect(report.contains(trigger == .menu ? "trigger=menu" : "trigger=shortcut"))
            #expect(report.contains("selection front=other"))
        }
    }

    private func image(_ covered: Bool = false) throws -> CGImage {
        let c = try #require(CGContext(data: nil,width: 640,height: 768,bitsPerComponent: 8,bytesPerRow: 640*4,
            space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(red: 0.2,green: 0.4,blue: 0.7,alpha: 1)
        c.fill(crop)
        if covered { c.clear(CGRect(x: 0,y: 0,width: 1,height: 1)) }
        return try #require(c.makeImage())
    }

    @Test func handoffThenCompareAndDeliver() async throws {
        let (plan,focus) = try ScrollWindowPlan.nominate(region: crop,records: rows,windows: [w2,w3],initiator: 40,ownPID: 20)
        #expect(plan.target.quartz == w2 && plan.requiresComparison)
        #expect(focus.permits(40) && focus.permits(20) && focus.permits(62) && !focus.permits(63))
        #expect(!focus.ready(40,active: true) && !focus.ready(62,active: false) && focus.ready(62,active: true))
        #expect(throws: ScrollSelectionError.inactive) {
            _ = try plan.refreshed(records: rows,windows: [w2,w3],front: 40,ownPID: 20)
        }
        let trace = ScrollTrace(region: crop,ownPID: 20,target: w2,front: 40)
        let gate = ManualScrollGate(plan: plan,trace: trace)
        let target = try image(), visible = try image()
        var steps = [String]()
        let accepted = try await gate.frame(first: true,frozen: visible,sample: { _ in
            try plan.refreshed(records: rows,windows: [w2,w3],front: 62,ownPID: 20)
        },authorize: { steps.append("approved"); return true },
        isolated: { steps.append("isolated"); return target },visible: { steps.append("visible"); return visible })
        #expect(accepted === target && steps == ["approved","isolated","visible"])
        #expect(!ScrollWindowRecord.visibleTarget(w2,region: crop,in: rows,foreground: 62,ownPID: 20))
        let owner = Coordinator()
        await owner.capture.syntheticDelivery(accepted) { result in
            guard let shot = try? result.get() else { Issue.record("No delivery"); return }
            owner.scroll = ScrollSession(owner: owner,initial: shot.image)
        }
        let session = try #require(owner.scroll)
        defer { session.stop() }
        try #require(session.count == 1 && session.problem == nil)
        print("FOREGROUND_HANDOFF approved equal pixels delivered=1")
    }

    @Test func rejectOneForeignPixelAndReordering() async throws {
        let (plan,_) = try ScrollWindowPlan.nominate(region: crop,records: rows,windows: [w2,w3],initiator: 40,ownPID: 20)
        let trace = ScrollTrace(region: crop,ownPID: 20,target: w2,front: 40)
        let gate = ManualScrollGate(plan: plan,trace: trace)
        let target = try image(), covered = try image(true)
        var reads = 0
        do {
            _ = try await gate.frame(first: true,frozen: target,sample: { _ in
                try plan.refreshed(records: rows,windows: [w2,w3],front: 62,ownPID: 20)
            },authorize: { true },isolated: { target },visible: { reads += 1; return covered })
            Issue.record("Foreign pixel accepted")
        } catch let reason as ScrollSelectionError { #expect(reason == .layerPixels) }
        #expect(reads == 2)
        let reordered = [rows[0],rows[2],rows[1]]
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try ScrollWindowPlan.nominate(region: crop,records: reordered,windows: [w2,w3],initiator: 40,ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try plan.refreshed(records: reordered,windows: [w2,w3],front: 62,ownPID: 20)
        }
        let replacement = CaptureWindow(id: w2.id,owner: 66,frame: w2.frame)
        #expect(throws: ScrollSelectionError.changed) {
            _ = try plan.refreshed(records: rows,windows: [replacement,w3],front: 62,ownPID: 20)
        }
    }

    @Test func privacyRoutingAndRefreshWithoutSystemAccess() {
        var state = PermissionSnapshot(screen: false)
        let status = PrivacyStatus(read: { state })
        #expect(status.snapshot == nil)
        status.refresh()
        #expect(status.snapshot == state)
        state = .init(screen: true)
        status.refresh()
        #expect(status.snapshot == state)
        #expect(PrivacyDestination.screen.url.query == "Privacy_ScreenCapture")
        #expect(PrivacyDestination.allCases == [.screen,.privacy])
        #expect(PrivacyDestination.privacy.url.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
        #expect(AboutSettings.links.map(\.absoluteString) == ["https://pniebler.de","https://github.com/phil1998n/snapdeck","https://github.com/phil1998n/snapdeck/blob/main/PRIVACY.md"])
        for page in PrivacyDestination.allCases {
            var urls = [URL]()
            #expect(page.url.scheme == "x-apple.systempreferences")
            let launched = page.open { urls.append($0); return true }
            #expect(launched && urls == [page.url])
            urls = []
            let failed = page.open { urls.append($0); return false }
            #expect(!failed)
            #expect(urls == (page == .privacy ? [page.url] : [page.url,PrivacyDestination.privacy.url]))
            #expect(page.open { $0 == PrivacyDestination.privacy.url })
        }
    }
}
