import AppKit
import Testing
@testable import SnapDeck

/// A detached AppKit scroll view replaces cross-process AX and screen capture.
@MainActor final class LocalScroller: ScrollDriver {
    private final class Page: NSView {
        override var isFlipped: Bool { true }
        // Detached browser-like document handles pixel wheel input itself.
        // No system event post, AX scrollbar, NSWindow or WebKit process.
        override func scrollWheel(with event: NSEvent) {
            guard event.type == .scrollWheel, let scroll = enclosingScrollView else { return }
            let clip = scroll.contentView
            let y = min(bounds.height - clip.bounds.height, max(0,clip.bounds.minY - event.scrollingDeltaY))
            clip.scroll(to: CGPoint(x: 0,y: y))
            scroll.reflectScrolledClipView(clip)
        }
    }
    let view: NSScrollView
    let source: CGImage
    var scrollSessionPermitted = true
    var scrollTargetVisible = true
    var requests = 0
    var positions = [Int]()
    var hold = false
    var deferred: (() -> Void)?
    var manualCheck: ((CGImage) async throws -> CGImage)?

    convenience init() throws {
        let context = try #require(CGContext(data: nil,width: 240,height: 465,bitsPerComponent: 8,bytesPerRow: 960,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        for y in 0..<465 {
            for x in 0..<240 {
                let i = (240*y + x) * 4
                pixels[i] = UInt8(truncatingIfNeeded: y)
                pixels[i+1] = UInt8(y >> 8)
                pixels[i+2] = UInt8(x)
                pixels[i+3] = 255
            }
        }
        try self.init(source: #require(context.makeImage()), height: 180)
    }

    init(source: CGImage,height: Int) {
        self.source = source
        view = NSScrollView(frame: CGRect(x: 0,y: 0,width: source.width,height: height))
        view.hasVerticalScroller = true
        view.scrollerStyle = .overlay
        view.documentView = Page(frame: CGRect(x: 0,y: 0,width: source.width,height: source.height))
        view.verticalScrollElasticity = .none
        view.tile()
        view.layoutSubtreeIfNeeded()
        view.contentView.scroll(to: .zero)
        #expect(view.window == nil)
    }

    func frame() throws -> CGImage {
        let visible = view.documentVisibleRect
        positions.append(Int(visible.minY))
        return try #require(CaptureGeometry.copyPixels(visible,from: source))
    }

    func cancelFrame() {}

    func requestFrame(completion: @escaping CaptureController.Completion) {
        requests += 1
        let action = { [self] in
            do {
                let sample = try frame()
                if let manualCheck {
                    Task { @MainActor in
                        do {
                            let proved = try await manualCheck(sample)
                            completion(.success(CaptureResult(image: proved,mode: .scroll)))
                        } catch { completion(.failure(error)) }
                    }
                } else { completion(.success(CaptureResult(image: sample,mode: .scroll))) }
            } catch { completion(.failure(error)) }
        }
        if hold { deferred = action } else { action() }
    }
}

@MainActor struct ScrollWorkflowTests {
    @Test func browserSelectionReleasesWheelInput() async throws {
        let driver = try LocalScroller()
        driver.view.hasVerticalScroller = false
        let browser = NSView(frame: CGRect(x: 0,y: 0,width: 480,height: 360))
        driver.view.setFrameOrigin(CGPoint(x: 120,y: 90))
        browser.addSubview(driver.view)
        let owner = Coordinator()
        let window = CaptureWindow(id: 37,owner: 40,frame: browser.bounds)
        let first = try driver.frame()
        var area: CGRect?
        let picker = CaptureSelection(size: browser.bounds.size,image: first,mode: .scroll,windows: [window]) {
            if case .area(let rect,.scroll) = $0 { area = rect }
        }
        browser.addSubview(picker)
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat,_ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type,location: CGPoint(x: x,y: y),modifierFlags: [],
                timestamp: 0,windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
        }
        let point = CGPoint(x: 240,y: 180)
        #expect(browser.window == nil && browser.hitTest(point) === picker)
        picker.mouseDown(with: try mouse(.leftMouseDown,120,90))
        picker.mouseDragged(with: try mouse(.leftMouseDragged,360,270))
        #expect(area == nil && driver.view.documentVisibleRect.minY == 0)
        picker.mouseUp(with: try mouse(.leftMouseUp,360,270))
        let selected = try #require(area)
        #expect(selected == driver.view.frame)
        let target = try ScrollTarget.select(region: CaptureGeometry.quartzWindow(selected,on: browser.bounds),
            records: [.init(window: window)],windows: [window],ownPID: 20)
        try target.verify(records: [.init(window: window)],windows: [window],ownPID: 20)
        let session = ScrollSession(owner: owner,initial: first,driver: driver)
        owner.scroll = session
        defer { session.stop() }
        for y in [72,144,216,285] {
            let hit = try #require(browser.hitTest(point))
            try #require(hit === driver.view.documentView && hit.window == nil)
            let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil,units: .pixel,wheelCount: 1,
                                             wheel1: -72,wheel2: 0,wheel3: 0))
            hit.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
            try #require(driver.view.documentVisibleRect.minY == CGFloat(y))
            owner.performCommand(3, trigger: .shortcut)
            for _ in 0..<100 where session.busy { try await Task.sleep(for: .milliseconds(10)) }
        }
        print("OFFSCREEN_BROWSER wheel \(driver.positions) frames \(session.count)")
        #expect(!session.busy && session.count == 5)
        let result = try session.composite()
        let actual = try #require(result.dataProvider?.data)
        let expected = try #require(driver.source.dataProvider?.data)
        #expect((actual as Data) == (expected as Data))
    }

    @Test func manualScrollUsesOnlyUserMovedViewports() async throws {
        let driver = try LocalScroller()
        let owner = Coordinator()
        let session = ScrollSession(owner: owner,initial: try driver.frame(),driver: driver)
        owner.scroll = session
        for offset in [54,123,200,285] {
            // Simulate the user moving the native viewport independently of SnapDeck.
            driver.view.contentView.scroll(to: CGPoint(x: 0,y: offset))
            driver.view.reflectScrolledClipView(driver.view.contentView)
            session.next()
            for _ in 0..<100 where session.busy { try await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(driver.positions == [0,54,123,200,285])
        #expect(!session.busy && !session.stopped)
        #expect(session.count == 5 && session.problem == nil)
        let result = try session.composite()
        let actual = try #require(result.dataProvider?.data)
        let expected = try #require(driver.source.dataProvider?.data)
        #expect((actual as Data) == (expected as Data))
        session.stop()
        session.next()
        #expect(owner.scroll == nil && driver.requests == 4)
    }

    @Test func oldPanelCoveredTargetAndNewPlacementAvoidsIt() {
        let visible = CGRect(x: -1440,y: -100,width: 1440,height: 850)
        let center = CGPoint(x: -220,y: 10)
        let oldPanel = CGRect(x: visible.maxX - 532,y: visible.minY + 22,width: 510,height: 152)
        #expect(oldPanel.contains(center))
        let newPanel = ScrollPanelPlacement.place(in: visible,avoiding: center)
        #expect(visible.contains(newPanel) && !newPanel.contains(center))
    }

    @Test func invalidRecordsBehindTargetDoNotDisableScrolling() {
        let row: [String:Any] = [
            kCGWindowNumber as String: CGWindowID(41), kCGWindowOwnerPID as String: pid_t(12345),
            kCGWindowBounds as String: CGRect(x: 0,y: 0,width: 240,height: 180).dictionaryRepresentation,
            kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0
        ]
        let incomplete = [String:Any]()
        #expect(ScrollWindowRecord.frontThroughTarget(41,in: [row,incomplete])?.count == 1)
        #expect(ScrollWindowRecord.frontThroughTarget(41,in: [incomplete,row]) == nil)
        #expect(ScrollWindowRecord.frontThroughTarget(42,in: [row]) == nil)
    }


    @Test func cancelIgnoresLateManualFrame() async throws {
        let owner = Coordinator(), driver = try LocalScroller()
        let session = ScrollSession(owner: owner,initial: try driver.frame(),driver: driver)
        owner.scroll = session
        driver.hold = true
        session.next()
        session.next()
        #expect(session.busy && driver.requests == 1)
        let pending = try #require(driver.deferred)
        driver.deferred = nil
        session.stop()
        pending()
        await Task.yield()
        #expect(owner.scroll == nil && session.count == 1)
    }
}
