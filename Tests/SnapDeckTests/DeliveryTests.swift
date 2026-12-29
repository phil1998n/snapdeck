import AppKit
import Testing
@testable import SnapDeck

@MainActor @Test func successfulDeliveryShouldInitializeSession() async throws {
    let owner = Coordinator()
    let context = try #require(CGContext(data: nil,width: 240,height: 180,bitsPerComponent: 8,bytesPerRow: 960,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let image = try #require(context.makeImage())
    var called = false
    await owner.capture.syntheticDelivery(image) { result in
        called = true
        guard let shot = try? result.get() else { Issue.record("No image"); return }
        let s = ScrollSession(owner: owner,initial: shot.image)
        print("SCROLL_DELIVERY cancelled=\(Task.isCancelled) count=\(s.count) error=\(s.problem ?? "none")")
        #expect(!Task.isCancelled)
        #expect(s.count == 1 && s.problem == nil)
    }
    #expect(called)
}

@MainActor struct ScrollApprovalTests {
    private let id = UUID()
    private let now = ContinuousClock.now

    @Test func staleClicksAndDenialDoNotGrantAccess() throws {
        var ticket = ScrollApproval(request: id,target: 40,own: 20,now: now)
        let token = ticket.token
        ticket.respond(true,token: UUID(),request: id,now: now)
        ticket.respond(true,token: token,request: UUID(),now: now)
        try #require(ticket.poll(request: id,front: 40,active: true,now: now) == .waiting)
        let card = ScrollComparisonPrompt(approve: { Issue.record("Unexpected approval") },cancel: {
            ticket.respond(false,token: token,request: id,now: now)
        })
        card.cancel()
        ticket.respond(true,token: token,request: id,now: now)
        #expect(throws: ScrollSelectionError.declined) {
            _ = try ticket.poll(request: id,front: 40,active: true,now: now)
        }
    }

    @Test func lostFocusStaleRequestAndTimeoutAreDistinct() throws {
        var ticket = ScrollApproval(request: id,target: 40,own: 20,now: now)
        #expect(throws: ScrollSelectionError.staleRequest) {
            _ = try ticket.poll(request: UUID(),front: 40,active: true,now: now)
        }
        #expect(throws: ScrollSelectionError.inactive) {
            _ = try ticket.poll(request: id,front: 77,active: true,now: now)
        }
        ticket.respond(true,token: ticket.token,request: id,now: now + .seconds(30))
        #expect(throws: ScrollSelectionError.approvalTimeout) {
            _ = try ticket.poll(request: id,front: 40,active: true,now: now + .seconds(31))
        }
        var approved = ScrollApproval(request: id,target: 40,own: 20,now: now)
        approved.respond(true,token: approved.token,request: id,now: now)
        try #require(approved.poll(request: id,front: 20,active: false,now: now) == .dismiss)
        try #require(approved.poll(request: id,front: 40,active: false,now: now + .seconds(1)) == .restoring)
        #expect(throws: ScrollSelectionError.focusTimeout) {
            _ = try approved.poll(request: id,front: 20,active: false,now: now + .seconds(15))
        }
    }

    @Test func genuineCancellationHasSafeDiagnosticAndNoPartialMutation() async throws {
        let owner = Coordinator()
        let driver = try LocalScroller()
        let image = try driver.frame()
        let aborted = await Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return ScrollSession(owner: owner,initial: image,driver: driver)
        }.value
        #expect(aborted.count == 0 && aborted.diagnostic?.reason == .interrupted)
        #expect(aborted.problem?.contains("CancellationError") == false)
        #expect(aborted.diagnostic?.report.contains("stage=firstFrame") == true)
        let session = ScrollSession(owner: owner,initial: image,driver: driver)
        owner.scroll = session
        defer { session.stop() }
        driver.manualCheck = { _ in throw CancellationError() }
        session.next()
        for _ in 0..<100 where session.busy { try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.count == 1 && session.stopped)
        #expect(session.diagnostic?.report.contains("stage=delivery") == true)
        #expect(session.problem?.contains("CancellationError") == false)
    }

    @Test func persistentMismatchAfterApprovalFailsClosed() async throws {
        let driver = try LocalScroller()
        let initial = try driver.frame()
        driver.view.contentView.scroll(to: .init(x: 0,y: 72))
        let changed = try driver.frame()
        let frame = CGRect(x: 0,y: 0,width: 240,height: 180)
        let browser = CaptureWindow(id: 1,owner: 40,frame: frame)
        let layer = ScrollWindowRecord(window: .init(id: 5,owner: 91,frame: frame),layer: 25)
        let plan = try ScrollWindowPlan(region: frame,records: [layer,.init(window: browser)],
                                         windows: [browser],foreground: 40,ownPID: 20)
        let trace = ScrollTrace(region: frame,ownPID: 20,target: browser,front: 40)
        let gate = ManualScrollGate(plan: plan,trace: trace)
        var isolated = 0, visible = 0
        do {
            _ = try await gate.frame(first: true,frozen: initial,sample: { _ in plan },authorize: { true },
                isolated: { isolated += 1; return initial },visible: { visible += 1; return changed })
            Issue.record("Nonmatching comparison passed")
        } catch let reason as ScrollSelectionError {
            #expect(reason == .layerPixels)
            #expect(trace.failure(reason).report.contains("stage=liveComparison"))
        }
        #expect(isolated == 2 && visible == 2)
    }
}
