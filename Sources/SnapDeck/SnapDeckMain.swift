import AppKit
import CoreText
import ImageIO
import LoginPolicy

@main enum SnapDeckMain {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().elementsEqual(["--self-test"]) {
            Task { @MainActor in
                do {
                    try await selfTest()
                    print("PASS arm64 · synthetic deck / edit / undo / crop / redact / thumbnail / PNG / expiry / tiles / scroll / release / deck anchor / browser target / coverage / handoff / approval / first frame / login decisions / links")
                    exit(0)
                } catch {
                    print("FAIL synthetic self-test", error.localizedDescription)
                    exit(1)
                }
            }
            // AppKit requires the physical main thread with current macOS SDKs.
            // Keep the run loop alive without launching NSApplication or a window.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 60))
            print("FAIL synthetic self-test timed out")
            exit(1)
        }
        let app = NSApplication.shared
        let coordinator = Coordinator()
        app.delegate = coordinator
        withExtendedLifetime(coordinator) { app.run() }
    }

    // Exercise the same editor action on a synthetic scroll image. Replace
    // only the window presentation, never open a capture or touch the pasteboard.
    @MainActor private static func checkReadout() async throws {
        guard let c = CGContext(data: nil, width: 1000, height: 10000, bitsPerComponent: 8, bytesPerRow: 4000,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw DeckFailure.unavailable }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x:0,y:0,width:1000,height:10000))
        let font = CTFontCreateWithName("HelveticaNeue" as CFString,24,nil)
        for (i,text) in ["München im Frühling","Summer Garden"].enumerated() {
            let line = NSAttributedString(string:text,attributes:[
                NSAttributedString.Key(kCTFontAttributeName as String):font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0,alpha:1)
            ])
            c.textPosition = CGPoint(x:38,y:9984-(i+1)*38)
            CTLineDraw(CTLineCreateWithAttributedString(line),c)
        }
        let app = Coordinator()
        app.presentReadout = { _,_ in }
        guard let image = c.makeImage() else { throw DeckFailure.unavailable }
        let item = try app.store.insert(CaptureResult(image:image,mode:.scroll))
        let start = ContinuousClock.now
        app.recognize(item)
        await app.recognition?.value
        guard app.readout?.phase == .found("München im Frühling\nSummer Garden") else { throw MediaIssue.recognition }
        print("PASS OCR · editor / 1000x10000 / DE+EN", start.duration(to:.now))
        app.stopReading()
    }

    // Exercise the packaged executable without creating an application, a window or a permission prompt.
    @MainActor static func selfTest() async throws {
        let c = CGContext(data: nil, width: 160, height: 90, bitsPerComponent: 8, bytesPerRow: 640,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red: 1,green: 0,blue: 0,alpha: 1)
        c.fill(.init(x: 0,y: 0,width: 160,height: 90))
        let deck = DeckStore()
        let shot = try deck.insert(.init(image: c.makeImage()!,mode: .region))
        let doc = shot.doc
        let cropBox = CGRect(x: 10,y: 12,width: 120,height: 70)
        doc.choose(.crop)
        doc.updateCrop(cropBox)
        doc.cancelCrop()
        guard !doc.canUndo, doc.outputSize == CGSize(width: 160,height: 90) else { throw DeckFailure.unavailable }
        doc.choose(.crop)
        doc.updateCrop(cropBox)
        guard doc.proposedCropSize == cropBox.size, doc.revision == 0 else { throw DeckFailure.unavailable }
        doc.applyCrop()
        guard doc.revision == 1, doc.scene.crop == cropBox else { throw DeckFailure.unavailable }
        doc.undo()
        doc.redo()
        guard doc.scene.crop == cropBox else { throw DeckFailure.unavailable }
        doc.redact(.init(x: 30,y: 22,width: 10,height: 20))
        doc.undo()
        guard doc.canRedo, !doc.hasRedactions else { throw DeckFailure.unavailable }
        doc.redo()
        guard let thumb = shot.thumb,
              CaptureGeometry.hex(at: CGPoint(x: 25,y: 20),in: thumb) == "#000000",
              CaptureGeometry.hex(at: CGPoint(x: 8,y: 20),in: thumb) == "#FF0000"
        else { throw DeckFailure.unavailable }
        let png = try ImageIOService.png(deck.render(shot))
        guard let source = CGImageSourceCreateWithData(png as CFData,nil),
              CGImageSourceGetCount(source) == 1, let decoded = CGImageSourceCreateImageAtIndex(source,0,nil),
              decoded.width == 120, decoded.height == 70 else { throw DeckFailure.unavailable }
        c.draw(decoded,in: .init(x: 0,y: 0,width: 120,height: 70))
        let p = c.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<70 {
            for x in 0..<120 {
                let offset = (y + 20) * 640 + x * 4
                let masked = (20..<30).contains(x) && (10..<30).contains(y)
                guard p[offset] == (masked ? 0 : 255), p[offset+1] == 0, p[offset+2] == 0, p[offset+3] == 255 else {
                    throw DeckFailure.unavailable
                }
            }
        }
        deck.clearAll()
        guard deck.all.isEmpty, deck.deck.isEmpty, !deck.isLive(shot) else { throw DeckFailure.unavailable }
        let start = ContinuousClock.now
        var index = DeckIndex()
        guard index.add(shot.id,cost: shot.sourceBytes,cache: true,limit: 3,now: start),
              index.contains(shot.id,now: start + .seconds(3599)),
              !index.contains(shot.id,now: start + .seconds(3600)) else { throw DeckFailure.unavailable }
        index.disableCache(now: start + .seconds(3600))
        guard index.entries.isEmpty else { throw DeckFailure.unavailable }
        let tile = SettingsNavigation.hitShape.path(in: CGRect(origin: .zero,size: SettingsNavigation.tile))
        guard tile.contains(CGPoint(x: 1,y: 1)), tile.contains(CGPoint(x: 97,y: 51)),
              !tile.contains(CGPoint(x: 99,y: 26)) else { throw DeckFailure.unavailable }
        guard SettingsNavigation.symbols.count == 6, PrivacyDestination.allCases.count == 2,
              AboutSettings.links.map(\.host) == ["pniebler.de","github.com","github.com"],
              LoginMode(stored: nil) == .off,
              LoginMode.firstLogin.shouldOpen(boot: 2,selected: 1,completed: 0),
              !LoginMode.firstLogin.shouldOpen(boot: 2,selected: 1,completed: 2) else { throw DeckFailure.unavailable }
        if Bundle.main.bundleURL.pathExtension == "app" {
            let helperURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/SnapDeckLogin.app")
            guard Bundle.main.bundleIdentifier == LoginMode.mainID,
                  Bundle(url: helperURL)?.bundleIdentifier == LoginMode.helperID,
                  LoginMode.parent(of: helperURL)?.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path
            else { print("FAIL host and embedded helper identity"); throw DeckFailure.unavailable }
            let release = AppRelease.current
            guard release.version != "–", release.build != "–" else { throw DeckFailure.unavailable }
            for doc in AboutDocument.allCases {
                for english in [false,true] {
                    guard let text = doc.read(from: Bundle.main.resourceURL,english: english),
                          text.count > 900 else { throw DeckFailure.unavailable }
                    if doc == .license && text.utf8.count != 35151 { throw DeckFailure.unavailable }
                }
            }
            print("PASS bundled notices · GPL v3 / privacy / credits · \(release.version) build \(release.build)")
        }
        try await checkReadout()
        let owner = Coordinator()
        let id = UUID(), startApproval = ContinuousClock.now
        var prompt = ScrollApproval(request: id,target: 40,own: 20,now: startApproval)
        prompt.respond(true,token: prompt.token,request: id,now: startApproval)
        guard try prompt.poll(request: id,front: 20,active: false,now: startApproval) == .dismiss,
              try prompt.poll(request: id,front: 40,active: true,now: startApproval + .milliseconds(150)) == .ready
        else { throw DeckFailure.unavailable }
        var delivered = false
        await owner.capture.syntheticDelivery(shot.doc.scene.source) { result in
            guard let frame = try? result.get(), !Task.isCancelled else { return }
            let session = ScrollSession(owner: owner,initial: frame.image)
            delivered = session.count == 1 && session.problem == nil
        }
        guard delivered else { throw DeckFailure.unavailable }
        try scrollTest()
        try releaseTest(shot.doc.scene.source)
        let visible = CGRect(x: -1600,y: 60,width: 1600,height: 800)
        let folded = DeckLayout.frame(visible: visible,count: 3,left: false,expanded: false)
        let expanded = DeckLayout.frame(visible: visible,count: 3,left: false,expanded: true)
        let change = DeckTransition(from: folded,to: expanded,expanding: true,animate: true)
        guard change.animated, change.startFrame == expanded, expanded.maxX == folded.maxX, expanded.minY == folded.minY,
              expanded.maxY > folded.maxY, visible.contains(expanded) else { throw DeckFailure.unavailable }
    }

    @MainActor private static func releaseTest(_ image: CGImage) throws {
        guard Thread.isMainThread else { throw DeckFailure.unavailable }
        for mode in [CaptureMode.region,.scroll] {
            var results = [CaptureChoice]()
            let view = CaptureSelection(size: CGSize(width: 160,height: 90),image: image,
                                        mode: mode,windows: [],trigger: .shortcut) { results.append($0) }
            func event(_ type: NSEvent.EventType,_ point: CGPoint) throws -> NSEvent {
                guard let e = NSEvent.mouseEvent(with: type,location: point,modifierFlags: [],timestamp: 0,
                    windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1) else { throw DeckFailure.unavailable }
                return e
            }
            guard view.window == nil else { throw DeckFailure.unavailable }
            view.mouseDown(with: try event(.leftMouseDown,.init(x: 10,y: 10)))
            view.mouseUp(with: try event(.leftMouseUp,.init(x: 110,y: 70)))
            guard view.hitTest(CGPoint(x: 55,y: 40)) == nil, results.count == 1, case .area(let rect,let selected) = results.first, mode == selected,
                  rect == CGRect(x: 10,y: 10,width: 100,height: 60) else { throw DeckFailure.unavailable }
            if mode == .scroll {
                let browser = CaptureWindow(id: 21,owner: 40,frame: view.bounds)
                let helper = CaptureWindow(id: 22,owner: 40,frame: CGRect(x: 30,y: 44,width: 5,height: 5))
                let other = CaptureWindow(id: 23,owner: 40,frame: CGRect(x: 135,y: 44,width: 5,height: 5))
                let rows = [ScrollWindowRecord(window: helper,opacity: 0),.init(window: other),.init(window: browser)]
                let region = CaptureGeometry.quartzWindow(rect,on: view.bounds)
                let target = try ScrollTarget.select(region: region,records: rows,windows: [helper,other,browser],ownPID: 20)
                try target.verify(records: rows,windows: [browser],ownPID: 20)
                let overlay = ScrollWindowRecord(window: .init(id: 24,owner: 92,frame: view.bounds),layer: 25)
                let handoff = try ScrollWindowPlan.nominate(region: region,records: [overlay] + rows,
                    windows: [browser],initiator: 71,ownPID: 20)
                guard handoff.plan.target.quartz == browser, handoff.plan.requiresComparison,
                      !handoff.focus.ready(71,active: true), handoff.focus.ready(40,active: true),
                      PrivacyDestination.screen.url.query == "Privacy_ScreenCapture" else { throw DeckFailure.unavailable }
                let plan = try ScrollWindowPlan(region: region,records: [overlay] + rows,
                    windows: [browser],foreground: 40,ownPID: 20)
                guard let crop = CaptureGeometry.copyPixels(region,from: image),
                      plan.requiresComparison, plan.target.quartz == browser,
                      DeckTransition.duration == 0.125 else { throw DeckFailure.unavailable }
                try plan.confirm(first: crop,preview: crop)
                try plan.verify(records: [overlay] + rows,windows: [browser],ownPID: 20)
                let shifted = ScrollWindowRecord(window: .init(id: 24,owner: 92,frame: view.bounds.insetBy(dx: 1,dy: 1)),layer: 25)
                let refreshed = try plan.refreshed(records: [shifted] + rows,windows: [browser],front: 40,ownPID: 20)
                guard !refreshed.sameStack(as: plan), refreshed.requiresComparison else { throw DeckFailure.unavailable }
                try refreshed.confirm(first: crop,preview: crop)
                guard target.quartz == browser, ScrollWindowRecord.visibleTarget(browser,region: region,in: rows,
                    foreground: 40,ownPID: 20) else { throw DeckFailure.unavailable }
            }
        }
    }

    private final class Page: NSView { override var isFlipped: Bool { true } }

    // Only the detached view receives this change. No AX process lookup or event posting.
    @MainActor private static func scrollTest() throws {
        let view = NSScrollView(frame: CGRect(x: 0,y: 0,width: 240,height: 180))
        let page = Page(frame: CGRect(x: 0,y: 0,width: 240,height: 465))
        view.hasVerticalScroller = true
        view.scrollerStyle = .overlay
        view.documentView = page
        view.tile()
        view.layoutSubtreeIfNeeded()
        view.contentView.scroll(to: .zero)
        guard view.window == nil, view.verticalScroller != nil else { throw DeckFailure.unavailable }
        for y in [CGFloat(81),162,243,285] {
            view.contentView.scroll(to: CGPoint(x: 0,y: y))
            guard abs(view.documentVisibleRect.minY - CGFloat(y)) < 0.5 else { throw DeckFailure.unavailable }
        }
    }
}
