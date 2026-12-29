import SwiftUI
import AppKit
import ImageIO
import Testing
@testable import SnapDeck

// Opt-in extension of the detached render harness; not a screenshot of a
// desktop or a window. No capture service, hotkey registration, clipboard,
// app launch, native window creation, permission checks or posted events.
@MainActor @Test func offscreenRetinaMedia() throws {
    guard let path = ProcessInfo.processInfo.environment["SNAPDECK_MEDIA_ROOT"], !path.isEmpty else { return }
    // Volatile defaults are still process-wide. Only run in a dedicated,
    // single-filter Swift Testing invocation, never during a parallel suite.
    let arguments = CommandLine.arguments
    let filters = arguments.indices.filter { arguments[$0] == "--filter" || arguments[$0].hasPrefix("--filter=") }
    guard filters.count == 1, let i = filters.first,
          arguments[i] == "--filter", i+1 < arguments.count,
          arguments[i+1] == "offscreenRetinaMedia" else {
        print("Retina media skipped. Use --filter offscreenRetinaMedia in a separate process.")
        return
    }
    try #require(path.hasPrefix("/"))
    let root = URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL.resolvingSymlinksInPath()
    let fs = FileManager.default
    let folders = ["DE-hell", "EN-dunkel", "DE-dunkel", "EN-hell"]
    let screenshots = root.appendingPathComponent("Screenshots")
    try #require(screenshots.resolvingSymlinksInPath().path == screenshots.path)
    let names = try fs.contentsOfDirectory(atPath: screenshots.path)
    try #require(Set(names) == Set(folders))
    for folder in folders {
        let dir = screenshots.appendingPathComponent(folder)
        try #require(dir.resolvingSymlinksInPath().path == dir.path)
        let contents = try fs.contentsOfDirectory(atPath: dir.path)
        try #require(contents.isEmpty, "Use a fresh output directory for each run.")
    }
    var written = Set<String>()
    let defaults = UserDefaults.standard
    let previous = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    func language(_ code: String?) {
        var values = previous
        if let code { values["language"] = code; values["cache"] = false; values["limit"] = 10 }
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
    }
    defer {
        language(nil)
        let restored = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        #expect(NSDictionary(dictionary: previous).isEqual(to: restored))
    }
    let date = Date(timeIntervalSince1970: 1798550400)
    let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    func context(_ width: Int, _ height: Int) throws -> CGContext {
        try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: width * 4, space: sRGB,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }
    for (code, scheme, folder, full) in [("de", ColorScheme.light, "DE-hell", true),
                                        ("en", ColorScheme.dark, "EN-dunkel", true),
                                        ("de", ColorScheme.dark, "DE-dunkel", false),
                                        ("en", ColorScheme.light, "EN-hell", false)] {
        language(code)
        let german = code == "de"
        let dark = scheme == .dark
        let input = root.appendingPathComponent("Motive/" + code.uppercased())
        let output = root.appendingPathComponent("Screenshots/" + folder)
        let suffix = german ? [1:"Radtour",2:"Code",3:"Chat",4:"Karte",6:"Buchung",8:"Schreibtisch"] : [1:"Ride",2:"Code",3:"Chat",4:"Map",6:"Booking",8:"Desktop"]
        func motive(_ i: Int) throws -> CGImage {
            let name = try #require(suffix[i])
            let file = input.appendingPathComponent("\(i)-\(name).png")
            try #require(file.resolvingSymlinksInPath().path == file.path)
            return try ImageIOService.read(file)
        }
        let background = dark ? Color.sdDark : Color.sdLight
        let workspace = dark ? Color(red: 0.067,green: 0.075,blue: 0.094) : Color(red: 0.922,green: 0.918,blue: 0.933)
        let appearance = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
        func write(_ image: CGImage, _ name: String, _ w: Int, _ h: Int, transparent: Bool = false) throws {
            try #require(image.width == w && image.height == h)
            let data = try ImageIOService.png(image)
            try #require(data.count > 2500)
            let source = try #require(CGImageSourceCreateWithData(data as CFData,nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source,0,nil))
            try #require(decoded.width == w && decoded.height == h)
            try #require(decoded.colorSpace?.name == CGColorSpace.sRGB)
            if transparent {
                let pixels = try context(w,h)
                pixels.draw(decoded,in: CGRect(x: 0,y: 0,width: w,height: h))
                let p = try #require(pixels.data?.assumingMemoryBound(to: UInt8.self))
                // Require both visible content and a genuinely transparent pixel.
                try #require((0..<(w*h)).contains { p[$0*4+3] == 0 })
                try #require((0..<(w*h)).contains { p[$0*4+3] > 0 })
            }
            try data.write(to: output.appendingPathComponent(name + ".png"), options: .withoutOverwriting)
            written.insert(folder + "/" + name + ".png")
            print("RETINA_MEDIA \(folder)/\(name).png \(w)x\(h) \(data.count) bytes")
        }
        func inspect<V: View>(_ view: V, _ name: String, _ w: Int, _ h: Int, transparent: Bool = false) throws {
            let v = view.frame(width: CGFloat(w),height: CGFloat(h)).environment(\.colorScheme,scheme)
                .environment(\.locale,Locale(identifier: german ? "de_DE" : "en_US"))
            let renderer = ImageRenderer(content: v)
            renderer.scale = 2
            renderer.isOpaque = false
            let image = try #require(renderer.cgImage)
            try write(image,name,w*2,h*2,transparent: transparent)
        }
        func canvas(_ document: CanvasDocument, _ w: Int, _ h: Int) throws -> CGImage {
            let bridge = CanvasBridge(document: document,viewport: .constant(CanvasViewport()),editing: .constant(nil))
            let surface = CanvasSurface(bridge)
            try #require(surface.window == nil)
            surface.frame = CGRect(x: 0,y: 0,width: w,height: h)
            surface.appearance = appearance
            let bitmap = try context(w*2,h*2)
            bitmap.translateBy(x: 0,y: CGFloat(h*2))
            bitmap.scaleBy(x: 2,y: -2)
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap,flipped: true)
            appearance.performAsCurrentDrawingAppearance { surface.draw(surface.bounds) }
            return try #require(bitmap.makeImage())
        }
        let owner = Coordinator()
        let modes: [CaptureMode] = [.region,.display,.window]
        defer { owner.store.clearAll() }
        // Deck order is newest first, expanded deck reverses that order.
        for (i, number) in [4,3,1].enumerated() {
            owner.active = try owner.store.insert(.init(image: motive(number),mode: modes[i],date: date))
        }
        try #require(owner.store.deck.count == 3)
        try inspect(DeckView(app: owner,store: owner.store,wide: false,interactive: false),"03-Deck-Stapel",312,328,transparent: true)
        if full {
            try inspect(DeckView(app: owner,store: owner.store,wide: true,interactive: false),"04-Deck-aufgefaechert",312,638,transparent: true)
            owner.store.clearAll()
            for (i, number) in [3,2,1].enumerated() {
                _ = try owner.store.insert(.init(image: motive(number),mode: modes[i],date: date))
            }
            let cards = HStack(spacing: 20) {
                ForEach(owner.store.deck) { item in
                    LibraryCard(app: owner,store: owner.store,item: item,interactive: false)
                }
            }.padding(12).background(background).padding(4)
            try inspect(cards,"05-Bibliothek",840,220,transparent: true)
        }
        owner.store.clearAll()
        let booking = try owner.store.insert(.init(image: motive(6),mode: .window,date: date))
        owner.active = booking
        let doc = booking.doc
        doc.choose(.highlight)
        doc.changeInk(.yellow)
        let titleRight: CGFloat = german ? 1115 : 1075
        let marker = doc.makeLayer(.highlight,at: CGPoint(x: 108,y: 164),to: CGPoint(x: titleRight,y: 253))
        try #require(doc.append(marker))
        doc.choose(.arrow)
        doc.changeInk(.red)
        doc.changeWeight(17)
        try #require(doc.append(doc.makeLayer(.arrow,at: CGPoint(x: 440,y: 1120),to: CGPoint(x: 186,y: 1002))))
        doc.choose(.text)
        doc.changeWeight(18)
        var caption = doc.makeLayer(.text,at: CGPoint(x: 470,y: 1060),to: CGPoint(x: 470,y: 1060))
        caption.text = german ? "Bitte beachten" : "Please note"
        try #require(doc.append(caption))
        let phone = CGRect(x: 565,y: 688,width: german ? 315 : 355,height: 78)
        let door = CGRect(x: 565,y: 810,width: 165,height: 78)
        doc.choose(.redact)
        doc.redact(phone)
        doc.redact(door)
        try #require(doc.scene.layers.count == 5 && doc.hasRedactions)
        let redacted = try doc.render()
        // Check full coverage of both masks, not just representative pixels.
        for mask in [phone,door] {
            let clip = try #require(redacted.cropping(to: mask))
            let c = try context(clip.width, clip.height)
            c.draw(clip,in: CGRect(x: 0,y: 0,width: clip.width,height: clip.height))
            let bytes = try #require(c.data?.assumingMemoryBound(to: UInt8.self))
            try #require((0..<(clip.width*clip.height)).allSatisfy {
                let p = $0 * 4
                return bytes[p] == 0 && bytes[p+1] == 0 && bytes[p+2] == 0 && bytes[p+3] == 255
            })
        }
        doc.choose(.arrow)
        let picture = try canvas(doc,1024,470)
        let editor = VStack(spacing: 0) {
            EditorHeader(app: owner,item: booking,doc: doc).frame(height: 54)
            Image(decorative: picture,scale: 2)
            EditorToolStrip(document: doc,interactive: false).frame(height: 90)
        }.background(workspace)
        try inspect(editor,"01-Editor",1024,614)
        if full {
            let ride = try owner.store.insert(.init(image: motive(1),mode: .region,date: date))
            ride.doc.choose(.crop)
            let rightColumn = CGRect(x: 880,y: 88,width: 1120,height: 1112)
            ride.doc.updateCrop(rightColumn)
            try #require(ride.doc.cropFrame?.sourceRect == rightColumn)
            let cropped = try canvas(ride.doc,1024,470)
            let preview = VStack(spacing: 0) {
                Image(decorative: cropped,scale: 2)
                CropControls(document: ride.doc).frame(height: 84)
            }.background(background)
            try inspect(preview,"02-Zuschneiden",1024,554)
            ride.doc.cancelCrop()
            // Prepare only the two user-supplied synthetic raster motifs as the
            // frozen input to the genuine CaptureSelection view. No window.
            let composite = try context(1920,1200)
            composite.interpolationQuality = .high
            composite.draw(try motive(8),in: CGRect(x: 0,y: 0,width: 1920,height: 1200))
            let frame = CGRect(x: 180,y: 162,width: 1440,height: 864)
            composite.draw(try motive(1),in: frame)
            let frozen = try #require(composite.makeImage())
            let selection = CaptureSelection(size: CGSize(width: 960,height: 600),image: frozen,mode: .region,
                                             windows: [],trigger: .shortcut) { _ in Issue.record("Detached selection resolved unexpectedly") }
            try #require(selection.window == nil)
            selection.appearance = appearance
            // The input fixture's right information column starts at x=880,
            // y=88 in the top-left-oriented 2000x1200 source. The direct,
            // synthetic events are passed only to this unattached view.
            let left = (frame.minX + 880*0.72)/2
            let bottom = frame.minY/2
            let right = frame.maxX/2
            let top = (frame.maxY - 88*0.72)/2
            func event(_ type: NSEvent.EventType,_ location: CGPoint) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type,location: location,modifierFlags: [],timestamp: 0,
                                               windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
            }
            selection.mouseDown(with: try event(.leftMouseDown,CGPoint(x:left,y:bottom)))
            selection.mouseDragged(with: try event(.leftMouseDragged,CGPoint(x:right,y:top)))
            let c = try context(1920,1200)
            c.scaleBy(x: 2,y: 2)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c,flipped: false)
            appearance.performAsCurrentDrawingAppearance { selection.draw(selection.bounds) }
            NSGraphicsContext.restoreGraphicsState()
            let image = try #require(c.makeImage())
            // The selection's open interior is unchanged, outside dimmed.
            let inside = CGPoint(x: 1000,y: 550)
            try #require(CaptureGeometry.hex(at: inside,in: image) == CaptureGeometry.hex(at: inside,in: frozen))
            try #require(CaptureGeometry.hex(at: CGPoint(x: 50,y: 50),in: image) != CaptureGeometry.hex(at: CGPoint(x: 50,y: 50),in: frozen))
            try write(image,"06-Bereichsauswahl",1920,1200)
            owner.hotkeys.keys = Hotkeys.defaults.map { KeyChord(code: $0,mods: 2560) }
            let preferences = PreferencesView(app: owner,keys: owner.hotkeys)
            let rows = VStack(alignment: .leading,spacing: 20) {
                SettingsNavigation(tab: .constant(3)) {}.frame(maxWidth: .infinity)
                preferences.shortcuts.padding(.horizontal,24)
            }.frame(maxHeight: .infinity).background(background)
            try inspect(rows,"08-Kurzbefehle",580,806)
        }
    }
    try #require(written.count == 18)
}
