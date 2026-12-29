import SwiftUI
import CoreText
import Testing
@testable import SnapDeck

// No NSApplication.run(), windows, display reads, input events or system clipboard.
@MainActor @Test func offscreenDeckLayout() throws {
    let defaults = UserDefaults.standard
    let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    func language(_ code: String?) {
        var override = original
        if let code { override["language"] = code }
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(override,forName: UserDefaults.argumentDomain)
    }
    defer { language(nil) }
    language("de")
    #expect(CaptureMode.region.command == "Bereich aufnehmen")
    #expect(CanvasTool.redact.label.name == "Sicher schwärzen")
    let owner = Coordinator()
    let context = try #require(CGContext(data: nil, width: 720, height: 480, bitsPerComponent: 8, bytesPerRow: 2880,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    for (i,color) in [CanvasInk.green,.blue,.red].enumerated() {
        context.setFillColor(CanvasInk.white.color)
        context.fill(CGRect(x: 0,y: 0,width: 720,height: 480))
        context.setFillColor(color.color)
        context.fill(CGRect(x: 0,y: 380,width: 720,height: 100))
        let attr = NSAttributedString(string: "SnapDeck   0\(i + 1)",attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 60, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CanvasInk.black.color])
        context.textPosition = .init(x: 52,y: 250)
        CTLineDraw(CTLineCreateWithAttributedString(attr),context)
        for y in [55,105,155] {
            context.fill(CGRect(x: 52,y: y,width: 40,height: 25))
            context.setFillColor(CGColor(gray: 0.84,alpha: 1))
            context.fill(CGRect(x: 110,y: y,width: y+280,height: 25))
            context.setFillColor(color.color)
        }
        let picture = try #require(context.makeImage())
        owner.active = try owner.store.insert(.init(image: picture,mode: [.region,.display,.window][i]))
    }
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build")
    func inspect<V: View>(_ view: V, _ name: String, _ w: Int, _ h: Int, _ scheme: ColorScheme) throws {
        let v = view.frame(width: CGFloat(w),height: CGFloat(h)).environment(\.colorScheme,scheme)
        let renderer = ImageRenderer(content: v)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == w && image.height == h)
        let data = try ImageIOService.png(image)
        #expect(data.count > 2500)
        try data.write(to: root.appendingPathComponent("offscreen-" + name + ".png"),options: .atomic)
    }
    try inspect(DeckView(app: owner,store: owner.store,wide: false,interactive: false), "pile",312,328,.light)
    try inspect(DeckView(app: owner,store: owner.store,wide: true,interactive: false), "fan",312,638,.dark)
    let shot = try #require(owner.active)
    try inspect(EditorHeader(app: owner,item: shot,doc: shot.doc).frame(height: 54).background(Color.sdDark),"header",1080,54,.dark)
    let bridge = CanvasBridge(document: shot.doc,viewport: .constant(CanvasViewport()),editing: .constant(nil))
    let surface = CanvasSurface(bridge)
    #expect(surface.window == nil)
    surface.frame = CGRect(x: 0,y: 0,width: 1024,height: 470)
    let bitmap = try #require(CGContext(data: nil,width: 1024,height: 470,bitsPerComponent: 8,bytesPerRow: 4096,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    bitmap.translateBy(x: 0,y: 470)
    bitmap.scaleBy(x: 1,y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap,flipped: true)
    surface.draw(surface.bounds)
    NSGraphicsContext.restoreGraphicsState()
    let canvas = try #require(bitmap.makeImage())
    #expect(CaptureGeometry.hex(at: CGPoint(x: 512,y: 64),in: canvas) == CaptureGeometry.hex(at: CGPoint(x: 360,y: 35),in: shot.doc.scene.source))
    owner.hotkeys.keys = Hotkeys.defaults.map { KeyChord(code: $0,mods: 2560) }
    for (code,scheme) in [("de",ColorScheme.light),("en",ColorScheme.dark)] {
        language(code)
        let de = code == "de"
        #expect(LibraryView.heading(Date()) == (de ? "Heute" : "Today"))
        #expect(LibraryView.heading(Calendar.current.date(byAdding: .day,value: -1,to: Date())!) == (de ? "Gestern" : "Yesterday"))
        let bg = de ? Color.sdLight : Color.sdDark
        let cards = HStack(spacing: 20) {
            ForEach(owner.store.deck) { item in
                LibraryCard(app: owner,store: owner.store,item: item,interactive: false)
            }
        }.padding(16).background(bg)
        try inspect(cards,"library-" + code,840,220,scheme)
        let area = VStack(spacing: 0) {
            EditorHeader(app: owner,item: shot,doc: shot.doc).frame(height: 54)
            Image(decorative: canvas,scale: 1)
            EditorToolStrip(document: shot.doc,interactive: false).frame(height: 90)
        }.background(de ? Color(red: 0.922,green: 0.918,blue: 0.933) : Color.sdInk)
        try inspect(area,"canvas-" + code,1024,614,scheme)
        shot.doc.choose(.crop)
        shot.doc.updateCrop(CGRect(x: 96,y: 64,width: 528,height: 352))
        surface.sync(bridge)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap,flipped: true)
        surface.draw(surface.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let cropBitmap = try #require(bitmap.makeImage())
        let cropView = VStack(spacing: 0) {
            Image(decorative: cropBitmap,scale: 1)
            CropControls(document: shot.doc).frame(height: 84)
        }.background(bg)
        try inspect(cropView,"crop-" + code,1024,554,scheme)
        shot.doc.cancelCrop()
        surface.sync(bridge)
        let session = ScrollSession(owner: owner, initial: shot.doc.scene.source)
        let controls = ScrollControls(session: session).background(bg)
        try inspect(controls,"scroll-" + code,532,164,scheme)
        let options = LoginOptions(state: .init(mode: .firstLogin,status: de ? .requiresApproval : .enabled),
                                   select: { _ in Issue.record("Unexpected login selection") },
                                   open: { Issue.record("Unexpected login pane") })
        try inspect(options.background(bg),"login-" + code,496,198,scheme)
        let guide = PermissionGuide(snapshot: .init(screen: !de),open: { _ in },refresh: {})
        try inspect(guide.background(bg),"permissions-" + code,496,222,scheme)
        let icon = ProcessInfo.processInfo.environment["SNAPDECK_TEST_ICON"].flatMap { NSImage(contentsOfFile: $0) }
        for theme in [ColorScheme.light, .dark] {
            let menu = StatusMenuView(keys: owner.hotkeys,store: owner.store,
                icon: icon.map { Image(nsImage: $0) } ?? Image(systemName: "app"), live: false,
                choose: { _ in Issue.record("Rendering invoked an action") }, dismiss: {})
            let size = StatusMenuView.size
            try inspect(menu,"menu-" + code + (theme == .dark ? "-dark" : "-light"),
                        Int(size.width),Int(size.height),theme)
        }
        for step in ScreenAccess.Step.allCases {
            let access = ScreenAccess(read: { step == .ready }, request: {}, open: { false })
            access.refresh()
            if step == .settings || step == .manual { access.requestIfNeeded() }
            if step == .manual { access.openSettings() }
            #expect(access.step == step)
            let setup = OnboardingView(access: access,icon: icon.map { Image(nsImage: $0) } ?? Image(systemName: "app"),close: {})
            let size = OnboardingView.size
            try inspect(setup,"onboarding-\(step)-" + code,Int(size.width),Int(size.height),scheme)
        }
        let about = VStack {
            SettingsNavigation(tab: .constant(5)) {}
            AboutSettings(icon: icon.map { Image(nsImage: $0) } ?? Image(systemName: "app"),
                          release: AppRelease(info: ["CFBundleShortVersionString":"1.0.1","CFBundleVersion":"14"])).padding(26)
            Spacer()
        }.background(bg)
        try inspect(about,"about-" + code,580,790,scheme)
        let focus = ScrollFocusPrompt(name: { Issue.record("Unexpected name lookup"); return nil },cancel: {})
        try inspect(focus.background(bg),"focus-" + code,532,164,scheme)
        let prompt = ScrollComparisonPrompt(approve: {},cancel: {})
        try inspect(prompt.background(bg),"comparison-" + code,532,164,scheme)
        session.diagnostic = ScrollDiagnostic(reason: .covered,report: "synthetic")
        session.problem = ScrollSelectionError.covered.localizedDescription
        session.stopped = true
        try inspect(controls,"diagnostic-" + code,532,164,scheme)
        let settings = PreferencesView(app: owner,keys: owner.hotkeys)
        let rows = VStack(alignment: .leading,spacing: 20) {
            SettingsNavigation(tab: .constant(3)) {}.frame(maxWidth: .infinity)
            settings.shortcuts.padding(.horizontal,24)
        }.frame(maxHeight: .infinity).background(bg)
        try inspect(rows,"keys-" + code,580,806,scheme)
    }
    language("en")
    #expect(CaptureMode.region.command == "Capture Area")
    #expect(CanvasTool.redact.label.name == "Redact securely")
    try inspect(DeckView(app: owner,store: owner.store,wide: false,interactive: false), "pile-en",312,328,.dark)
    try inspect(EditorHeader(app: owner,item: shot,doc: shot.doc).frame(height: 54).background(Color.sdLight),"header-en",820,54,.light)
    owner.store.clearAll()
}
