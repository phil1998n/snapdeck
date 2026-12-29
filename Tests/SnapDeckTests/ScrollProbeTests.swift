import AppKit
import Testing
@testable import SnapDeck

@MainActor struct ScrollProbeTests {
    private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private let screen = CGRect(x: -1600,y: -220,width: 960,height: 720)
    private let browser = CaptureWindow(id: 7,owner: 40,frame: CGRect(x: -1520,y: -178,width: 800,height: 630))
    private let local = CGRect(x: 160,y: 90,width: 640,height: 512)
    private var region: CGRect { CaptureGeometry.quartzWindow(local,on: screen) }
    private var layer: ScrollWindowRecord { .init(window: .init(id: 12,owner: 59,frame: screen),layer: 25) }
    private var helper: ScrollWindowRecord {
        .init(window: .init(id: 13,owner: 40,frame: .init(x: -1300,y: 111,width: 100,height: 16)))
    }

    private func context(_ width: Int,_ height: Int) throws -> CGContext {
        try #require(CGContext(data: nil,width: width,height: height,bitsPerComponent: 8,bytesPerRow: width*4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    // Render the actual numbered list, labels and bar lengths from the local
    // fixture in AppKit. No browser process, networking or HTML importer.
    private func document() throws -> CGImage {
        let html = try String(contentsOf: root.appendingPathComponent("docs/Scrollprobe.html"),encoding: .utf8)
        let items = html.matches(of: try Regex(#"<li style="--n:([0-9]+)%"><b>([0-9]+)</b><span>([^<]+)</span>"#))
        try #require(items.count == 24 && html.contains("height: 128px"))
        let c = try context(640,3072)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c,flipped: false)
        for (i,item) in items.enumerated() {
            let percent = try #require(Int(String(item.output[1].substring!)))
            let number = String(item.output[2].substring!)
            let name = String(item.output[3].substring!)
            try #require(Int(number) == i+1)
            let y = CGFloat(23-i)*128
            let even = i.isMultiple(of: 2)
            let start = even ? NSColor(srgbRed: 0.85,green: 0.91,blue: 0.89,alpha: 1) : NSColor(srgbRed: 1,green: 0.9,blue: 0.65,alpha: 1)
            let colors = [start.cgColor, NSColor.white.cgColor] as CFArray
            let gradient = try #require(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),colors: colors,locations: nil))
            c.saveGState()
            c.clip(to: CGRect(x: 0,y: y,width: 640,height: 128))
            c.drawLinearGradient(gradient,start: .init(x: 0,y: y),end: .init(x: CGFloat(percent)*6.4,y: y+80),
                                 options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
            c.restoreGState()
            c.setFillColor((even ? NSColor.systemTeal : NSColor.systemOrange).cgColor)
            c.fill(CGRect(x: 0,y: y,width: CGFloat(percent)*6.4,height: 5))
            (number + "     " + name as NSString).draw(at: .init(x: 34,y: y+48),
                withAttributes: [.font: NSFont.boldSystemFont(ofSize: 24),.foregroundColor: NSColor.black])
        }
        return try #require(c.makeImage())
    }

    private func mouse(_ type: NSEvent.EventType,_ x: CGFloat,_ y: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type,location: CGPoint(x: x,y: y),modifierFlags: [],
            timestamp: 0,windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
    }

    // A results-like header replaces the top 64 rows of each viewport.
    // The title and rules are sticky, the small status indicator animates.
    private func withHeader(_ source: CGImage, step: Int) throws -> CGImage {
        let c = try context(source.width,source.height)
        let h = CGFloat(source.height)
        c.draw(source,in: CGRect(x: 0,y: 0,width: source.width,height: source.height))
        for y in 0..<64 {
            c.setFillColor(red: 0.06,green: 0.13+CGFloat(y)/500,blue: 0.23,alpha: 1)
            c.fill(CGRect(x: 0,y: h-CGFloat(y+1),width: 640,height: 1))
        }
        c.setFillColor(red: 1,green: 0.8,blue: 0.1,alpha: 1)
        c.fillEllipse(in: CGRect(x: 550+step%6*5,y: Int(h)-35,width: 12,height: 12))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c,flipped: false)
        ("Küstenorte    ·    24 Treffer" as NSString).draw(at: CGPoint(x: 30,y: h-43),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 20),.foregroundColor: NSColor.white])
        return try #require(c.makeImage())
    }

    @Test(arguments: [false,true]) func numberedHTMLSelectionToLastWheelStep(dynamic: Bool) async throws {
        let driver = LocalScroller(source: try document(),height: 512)
        driver.view.hasVerticalScroller = false
        driver.view.setFrameOrigin(local.origin)
        let host = NSView(frame: CGRect(origin: .zero,size: screen.size))
        host.addSubview(driver.view)
        let initial = try driver.frame()
        let c = try context(960,720)
        c.setFillColor(gray: 0.42,alpha: 1)
        c.fill(host.bounds)
        c.draw(initial,in: local)
        let frozen = try #require(c.makeImage())
        let own = ScrollWindowRecord(window: .init(id: 90,owner: 20,frame: screen),layer: 102)
        let rows: [ScrollWindowRecord] = [own,layer,helper,.init(window: browser)]
        let guides = ScrollWindowPlan.guides(records: rows,windows: [browser],display: screen,ownPID: 20)
        let expected = CGRect(x: 80,y: 48,width: 800,height: 630)
        try #require(guides.map(\.frame) == [expected])
        var selection: CGRect?
        let picker = CaptureSelection(size: screen.size,image: frozen,mode: .scroll,windows: guides,
                                      trigger: .shortcut,scrollWindows: guides) {
            if case .area(let rect,.scroll) = $0 { selection = rect }
        }
        host.addSubview(picker)
        try #require(host.window == nil)
        picker.mouseDown(with: try mouse(.leftMouseDown,160,90))
        picker.mouseUp(with: try mouse(.leftMouseUp,881,602))
        picker.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown,location: .zero,modifierFlags: [],
            timestamp: 0,windowNumber: 0,context: nil,characters: "",charactersIgnoringModifiers: "",isARepeat: false,keyCode: 36)))
        try #require(selection == nil && picker.scrollGuide?.outside == true)
        try save(picker,"scroll-edge")
        picker.mouseDown(with: try mouse(.leftMouseDown,160,90))
        picker.mouseDragged(with: try mouse(.leftMouseDragged,800,602))
        try #require(picker.scrollGuide?.outside == false && picker.scrollGuide?.outline == expected)
        try save(picker,"scroll-interior")
        picker.mouseUp(with: try mouse(.leftMouseUp,800,602))
        let chosen = try #require(selection)
        try #require(chosen == local)
        let pixels = try #require(picker.geometry.pixelRect(for: chosen))
        let global = picker.geometry.sourceRect(pixels).offsetBy(dx: screen.minX,dy: screen.minY)
        try #require(global == region && browser.frame.contains(global))
        let plan = try ScrollWindowPlan(region: global,records: rows,windows: [browser],foreground: 40,ownPID: 20)
        try #require(plan.requiresComparison && plan.target.quartz == browser)
        let preview = CaptureGeometry.copyPixels(pixels,from: frozen)
        let trace = ScrollTrace(region: global,ownPID: 20,target: browser,front: 40)
        trace.record(.selection,rows,front: 40)
        trace.record(.orderOut,[own,layer,.init(window: browser)],front: 20)
        trace.record(.focus,[layer,.init(window: browser)],front: 40)
        let gate = ManualScrollGate(plan: plan,trace: trace)
        var approvals = 0, checks = 0
        let view = driver.view
        let source = driver.source
        func checked(_ sample: CGImage, first: Bool) async throws -> CGImage {
            // Different geometry at each user action, stable during the proof.
            let offset = view.documentVisibleRect.minY / 256 + 1
            let changed = ScrollWindowRecord(window: .init(id: 12,owner: 59,
                frame: screen.insetBy(dx: offset,dy: 1)),layer: 25)
            let live = [changed,helper,ScrollWindowRecord(window: browser)]
            return try await gate.frame(first: first,frozen: first ? preview : nil,sample: { stage in
                trace.record(stage,live,front: 40,shareable: [browser])
                return try plan.refreshed(records: live,windows: [browser],front: 40,ownPID: 20)
            },authorize: {
                approvals += 1
                let request = UUID(), start = ContinuousClock.now
                var ticket = ScrollApproval(request: request,target: 40,own: 20,now: start)
                let token = ticket.token
                let card = ScrollComparisonPrompt(approve: {
                    ticket.respond(true,token: token,request: request,now: start)
                },cancel: { Issue.record("Approval unexpectedly cancelled") })
                card.approve()
                try #require(ticket.poll(request: request,front: 20,active: false,now: start) == .dismiss)
                try #require(ticket.poll(request: request,front: 20,active: false,now: start + .milliseconds(130)) == .restoring)
                return try ticket.poll(request: request,front: 40,active: true,now: start + .milliseconds(250)) == .ready
            },isolated: {
                dynamic ? try withHeader(sample,step: Int(offset)) : sample
            },visible: {
                checks += 1
                let live = try #require(CaptureGeometry.copyPixels(view.documentVisibleRect,from: source))
                // Change one animation tick between the first two reads.
                return dynamic ? try withHeader(live,step: checks == 1 ? 2 : Int(offset)) : live
            })
        }
        let admitted = try await checked(initial,first: true)
        driver.manualCheck = { sample in try await checked(sample,first: false) }
        let owner = Coordinator()
        await owner.capture.syntheticDelivery(admitted) { result in
            guard let shot = try? result.get() else { Issue.record("No delivery"); return }
            owner.scroll = ScrollSession(owner: owner,initial: shot.image,driver: driver)
        }
        let session = try #require(owner.scroll)
        try #require(session.count == 1 && session.problem == nil)
        defer { session.stop() }
        for i in 1...10 {
            let hit = try #require(host.hitTest(CGPoint(x: 480,y: 340)))
            try #require(hit === driver.view.documentView && hit.window == nil)
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil,units: .pixel,wheelCount: 1,wheel1: -256,wheel2: 0,wheel3: 0))
            hit.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
            try #require(driver.view.documentVisibleRect.minY == CGFloat(i*256))
            try plan.verify(records: rows,windows: [browser],ownPID: 20)
            owner.performCommand(3,trigger: .shortcut)
            for _ in 0..<100 where session.busy { try await Task.sleep(for: .milliseconds(10)) }
            try #require(session.count == i+1 && session.problem == nil)
        }
        let result = try session.composite()
        let expectedPage = dynamic ? try withHeader(driver.source,step: 1) : driver.source
        let original = try #require(expectedPage.dataProvider?.data)
        let actual = try #require(result.dataProvider?.data)
        #expect(CFEqual(original,actual))
        #expect(result.height == 3072 && !session.busy)
        #expect(approvals == 1 && checks == (dynamic ? 12 : 11))
        print("SCROLLPROBE_24 dynamic=\(dynamic) approvals \(approvals) comparisons \(checks) offsets \(driver.positions) frames \(session.count) equal \(CFEqual(original,actual))")
        try ImageIOService.png(result).write(to: root.appendingPathComponent(dynamic ? ".build/offscreen-dynamic.png" : ".build/offscreen-scrollprobe.png"),options: .atomic)
    }

    private func save(_ picker: CaptureSelection,_ name: String) throws {
        let c = try context(960,720)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c,flipped: false)
        picker.draw(picker.bounds)
        let image = try #require(c.makeImage())
        try ImageIOService.png(image).write(to: root.appendingPathComponent(".build/offscreen-\(name).png"),options: .atomic)
    }

    @Test func overlayNeedsExactPixelsAndNeverAuthorizesInput() throws {
        let c = try context(640,512)
        c.setFillColor(gray: 1,alpha: 1)
        c.fill(CGRect(origin: .zero,size: local.size))
        let page = try #require(c.makeImage())
        c.setFillColor(gray: 0.99,alpha: 1)
        c.fill(CGRect(x: 140,y: 292,width: 1,height: 1))
        let covered = try #require(c.makeImage())
        for blocker in [layer,helper,ScrollWindowRecord(window: layer.window,layer: 25,opacity: 0.01)] {
            let rows = [blocker,ScrollWindowRecord(window: browser)]
            let plan = try ScrollWindowPlan(region: region,records: rows,windows: [browser],foreground: 40,ownPID: 20)
            #expect(plan.requiresComparison && plan.target.quartz == browser)
            try plan.confirm(first: page,preview: page)
            let failure: ScrollSelectionError = blocker.layer == 0 ? .helperPixels : .layerPixels
            #expect(throws: failure) { try plan.confirm(first: page,preview: covered) }
            #expect(throws: Stitcher.Failure.frameSize) { try plan.confirm(first: page,preview: nil) }
            #expect(!ScrollWindowRecord.visibleTarget(browser,region: region,in: rows,foreground: 40,ownPID: 20))
            #expect(ScrollWindowRecord.visibleTarget(browser,region: region,in: plan.manualRows(rows),foreground: 40,ownPID: 20))
            try plan.verify(records: [.init(window: browser)],windows: [browser],ownPID: 20)
            let changed = CaptureWindow(id: blocker.window.id,owner: blocker.window.owner,
                                        frame: blocker.window.frame.offsetBy(dx: 1,dy: 1))
            #expect(throws: ScrollSelectionError.covered) {
                try plan.verify(records: [.init(window: changed,layer: blocker.layer),.init(window: browser)],windows: [browser],ownPID: 20)
            }
        }
    }

    @Test func realEdgesForeignWindowsAndChangedOwnersAreRejected() throws {
        let row = ScrollWindowRecord(window: browser)
        let foreign = ScrollWindowRecord(window: .init(id: 456,owner: 80,frame: helper.window.frame))
        let edge = CGRect(x: browser.frame.maxX-50,y: region.minY,width: 50.5,height: 60)
        #expect(throws: ScrollSelectionError.edge) {
            _ = try ScrollWindowPlan(region: edge,records: [row],windows: [browser],foreground: 40,ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try ScrollWindowPlan(region: region,records: [foreign,row],windows: [browser],foreground: 40,ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.translucent) {
            _ = try ScrollWindowPlan(region: region,records: [.init(window: browser,opacity: 0.9)],
                                     windows: [browser],foreground: 40,ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try ScrollWindowPlan(region: region,records: [layer,row],windows: [browser],foreground: 80,ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.missing) {
            _ = try ScrollWindowPlan(region: region,records: [row],
                windows: [.init(id: browser.id,owner: 80,frame: browser.frame)],foreground: 40,ownPID: 20)
        }
        let clear = ScrollWindowRecord(window: layer.window,layer: 25,opacity: 0)
        let plan = try ScrollWindowPlan(region: region,records: [clear,row,foreign],windows: [browser],foreground: 40,ownPID: 20)
        #expect(!plan.requiresComparison && plan.target.quartz == browser)
        #expect(throws: ScrollSelectionError.covered) {
            try plan.verify(records: [foreign,row],windows: [browser],ownPID: 20)
        }
    }

    @Test func sameInteriorAsBuildFiveUsingQuartzDictionaries() throws {
        let frame = CGRect(x: -1450,y: -120,width: 1190,height: 800)
        let target = CaptureWindow(id: 7,owner: 40,frame: frame)
        let crop = CGRect(x: -1300,y: 60,width: 680,height: 512)
        let display = CGRect(x: -1600,y: -220,width: 1600,height: 980)
        let geometry = CaptureGeometry(frame: CGRect(origin: .zero,size: display.size),pixels: CGSize(width: 3200,height: 1960))
        let local = CaptureGeometry.localWindow(crop,on: display)
        let pixels = try #require(geometry.pixelRect(for: local))
        #expect(pixels == CGRect(x: 600,y: 560,width: 1360,height: 1024))
        let actual = geometry.sourceRect(pixels).offsetBy(dx: display.minX,dy: display.minY)
        try #require(actual == crop)
        func row(_ id: Int,_ owner: Int,_ rect: CGRect,_ layer: Int) -> [String:Any] {
            [kCGWindowNumber as String: NSNumber(value: id), kCGWindowOwnerPID as String: NSNumber(value: owner),
             kCGWindowLayer as String: NSNumber(value: layer),kCGWindowBounds as String: rect.dictionaryRepresentation,
             kCGWindowAlpha as String: NSNumber(value: 1.0)]
        }
        let c = try context(1360,1024)
        c.setFillColor(gray: 0.5,alpha: 1)
        c.fill(CGRect(origin: .zero,size: pixels.size))
        let image = try #require(c.makeImage())
        for test in [row(12,59,frame,25),row(13,40,CGRect(x: -1220,y: 111,width: 100,height: 16),0)] {
            let raw = [test,row(7,40,frame,0)]
            let records = try #require(ScrollWindowRecord.frontThroughTarget(7,in: raw))
            let plan = try ScrollWindowPlan(region: actual,records: records,windows: [target],foreground: 40,ownPID: 20)
            try plan.confirm(first: image,preview: image)
            try plan.verify(records: records,windows: [target],ownPID: 20)
            #expect(plan.target.quartz == target && plan.requiresComparison)
        }
    }
}
