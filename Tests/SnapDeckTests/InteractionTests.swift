import AppKit
import SwiftUI
import Testing
@testable import SnapDeck

@MainActor @Test func isolatedCanvasGestures() throws {
    // Events go only to a detached view. No window is created and nothing is posted.
    let ctx = try #require(CGContext(data: nil,width: 240,height: 180,bitsPerComponent: 8,bytesPerRow: 960,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(red: 1,green: 1,blue: 1,alpha: 1)
    ctx.fill(.init(x: 0,y: 0,width: 240,height: 180))
    let source = try #require(ctx.makeImage())
    let doc = CanvasDocument(image: source)
    let bridge = CanvasBridge(document: doc, viewport: .constant(CanvasViewport(zoom: 1)), editing: .constant(nil))
    let surface = CanvasSurface(bridge)
    surface.frame = CGRect(x: 0,y: 0,width: 240,height: 180)
    #expect(surface.window == nil)
    func event(_ type: NSEvent.EventType,_ x: Int,_ y: Int) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type,location: CGPoint(x: x,y: y),modifierFlags: [],
                                       timestamp: 0,windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
    }
    doc.choose(.redact)
    surface.sync(bridge)
    surface.mouseDown(with: try event(.leftMouseDown,20,20))
    for i in 1...80 {
        surface.mouseDragged(with: try event(.leftMouseDragged,20+i,20+i))
    }
    #expect(!doc.canUndo)
    #expect(throws: CanvasError.pendingRegion) { try doc.render() }
    surface.mouseUp(with: try event(.leftMouseUp,100,100))
    #expect(doc.revision == 1)
    #expect(doc.scene.layers.count == 1)
    #expect(doc.hasRedactions)
    doc.undo()
    #expect(!doc.canUndo && !doc.hasRedactions)
    doc.redo()
    #expect(doc.hasRedactions)
    doc.choose(.crop)
    surface.sync(bridge)
    surface.mouseDown(with: try event(.leftMouseDown,15,12))
    surface.mouseUp(with: try event(.leftMouseUp,165,144))
    #expect(doc.outputSize == CGSize(width: 240,height: 180))
    #expect(doc.revision == 3)
    let apply = try #require(NSEvent.keyEvent(with: .keyDown,location: .zero,modifierFlags: [],timestamp: 0,
        windowNumber: 0,context: nil,characters: "\r",charactersIgnoringModifiers: "\r",isARepeat: false,keyCode: 36))
    surface.keyDown(with: apply)
    #expect(doc.outputSize == CGSize(width: 150,height: 132))
    #expect(doc.revision == 4)
    doc.undo()
    #expect(doc.outputSize == CGSize(width: 240,height: 180))
}

@MainActor @Test func localizedHotkeyValidation() throws {
    func chord(_ flags: NSEvent.ModifierFlags) throws -> KeyChord? {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: 0,context: nil,characters: "d",charactersIgnoringModifiers: "d",isARepeat: false,keyCode: 2))
        return KeyChord.parse(event)
    }
    #expect(try chord([]) == nil)
    #expect(try chord([.command]) == nil)
    #expect(try chord([.option,.shift])?.label == "⌥⇧ D")
    #expect(Set(Hotkeys.defaults).count == 9)
}

@MainActor @Test func frozenSelectionFromDetachedView() throws {
    let c = try #require(CGContext(data: nil,width: 960,height: 600,bitsPerComponent: 8,bytesPerRow: 3840,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    c.setFillColor(red: 0.62,green: 0.79,blue: 0.84,alpha: 1)
    c.fill(CGRect(x: 0,y: 0,width: 960,height: 600))
    c.setFillColor(gray: 1,alpha: 1)
    c.fill(CGRect(x: 275,y: 140,width: 400,height: 340))
    let fixture = try #require(c.makeImage())
    var results = [CaptureChoice]()
    func make(_ mode: CaptureMode) -> CaptureSelection {
        CaptureSelection(size: CGSize(width: 960,height: 600),image: fixture,mode: mode,
                         windows: [CaptureWindow(id: 527,owner: 123,frame: .init(x: 80,y: 45,width: 800,height: 500))]) { results.append($0) }
    }
    func mouse(_ type: NSEvent.EventType,_ x: Int,_ y: Int) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type,location: CGPoint(x: x,y: y),modifierFlags: [],
            timestamp: 0,windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
    }
    func key(_ value: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],timestamp: 0,windowNumber: 0,
            context: nil,characters: "",charactersIgnoringModifiers: "",isARepeat: false,keyCode: value))
    }
    let area = make(.region)
    #expect(area.window == nil)
    area.mouseDown(with: try mouse(.leftMouseDown,275,140))
    area.mouseDragged(with: try mouse(.leftMouseDragged,675,480))
    area.mouseUp(with: try mouse(.leftMouseUp,675,480))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c,flipped: false)
    area.draw(area.bounds)
    NSGraphicsContext.restoreGraphicsState()
    let image = try #require(c.makeImage())
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    try ImageIOService.png(image).write(to: root.appendingPathComponent(".build/offscreen-selection.png"),options: .atomic)
    #expect(CaptureGeometry.hex(at: CGPoint(x: 310,y: 200),in: image) == "#FFFFFF")
    #expect(CaptureGeometry.hex(at: CGPoint(x: 15,y: 15),in: image) != CaptureGeometry.hex(at: CGPoint(x: 15,y: 15),in: fixture))
    area.keyDown(with: try key(124))
    area.keyDown(with: try key(36))
    area.cancelOperation(nil)
    #expect(results.count == 1)
    guard case .area(let rect, .region) = results.first else { Issue.record("Missing area"); return }
    #expect(rect == CGRect(x: 276,y: 140,width: 400,height: 340))
    let window = make(.window)
    window.mouseDown(with: try mouse(.leftMouseDown,200,170))
    guard case .window(let selected,_) = results.last else { Issue.record("Missing selected window"); return }
    #expect(selected.id == 527)
    let cancel = make(.text)
    cancel.keyDown(with: try key(53))
    cancel.keyDown(with: try key(53))
    #expect(results.count == 3)
    guard case .cancel = results.last else { Issue.record("Missing cancellation"); return }
}

@MainActor @Test func keyboardLayerNavigationAndZoom() throws {
    let context = try #require(CGContext(data: nil,width: 240,height: 180,bitsPerComponent: 8,bytesPerRow: 960,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let doc = try CanvasDocument(image: #require(context.makeImage()))
    var viewport = CanvasViewport()
    let bridge = CanvasBridge(document: doc,viewport: Binding(get: { viewport },set: { viewport = $0 }),editing: .constant(nil))
    let surface = CanvasSurface(bridge)
    surface.frame = CGRect(x: 0,y: 0,width: 460,height: 360)
    #expect(surface.window == nil)
    #expect(surface.isAccessibilityElement())
    #expect(surface.accessibilityLabel()?.isEmpty == false)
    func key(_ code: UInt16,_ value: String,_ flags: NSEvent.ModifierFlags = []) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,timestamp: 0,
            windowNumber: 0,context: nil,characters: value,charactersIgnoringModifiers: value,isARepeat: false,keyCode: code))
        surface.keyDown(with: event)
        surface.sync(bridge)
    }
    doc.redact(.init(x: 21,y: 24,width: 50,height: 32))
    surface.sync(bridge)
    try key(125,"",.option)
    #expect(doc.selected?.tool == .redact)
    try key(124,"",.shift)
    #expect(doc.selected?.bounds.minX == 31)
    try key(126,"")
    #expect(doc.selected?.bounds.minY == 23)
    try key(18,"1",.command)
    try key(24,"+",.command)
    #expect(viewport.zoom == 1.25)
    try key(29,"0",.command)
    #expect(viewport.zoom == nil)
    try key(53,"")
    #expect(doc.selected == nil && doc.hasRedactions)
    #expect(doc.revision == 3)
}
