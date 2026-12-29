import AppKit
import Testing
import ImageIO
@testable import SnapDeck

@Test func cacheStartsAtCaptureEvenAfterToggling() {
    var index = DeckIndex()
    let now = ContinuousClock.now
    index.add(UUID(),cost: 1,cache: false,limit: 5,now: now)
    index.enableCache(now: now + .seconds(3000))
    #expect(index.nextExpiry == now + .seconds(3600))
    index.disableCache()
    index.enableCache(now: now + .seconds(3601))
    #expect(index.entries.isEmpty)
}

@MainActor @Test func sanitizedFilePromiseAndClipboard() throws {
    let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/drag-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("action.png")
    let canvas = try #require(CGContext(data: nil,width: 80,height: 48,bitsPerComponent: 8,bytesPerRow: 320,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    canvas.setFillColor(red: 1,green: 0,blue: 0,alpha: 1)
    canvas.fill(.init(x: 0,y: 0,width: 80,height: 48))
    let source = try #require(canvas.makeImage())
    let store = DeckStore()
    let item = try store.insert(.init(image: source, mode: .window))
    item.doc.redact(.init(x: 10.1,y: 5.2,width: 53.8,height: 36.3))
    item.doc.addOverlay(source)
    let rendered = try item.doc.render()
    let promise = ShotPromise(image: rendered)
    let clipboard = try ImageIOService.pasteboardItem(rendered)
    let bytes = try #require(clipboard.data(forType: .png))
    let preview = try item.doc.preview(maxDimension: 640)
    store.clearAll()
    item.doc.undo()
    item.doc.undo()
    #expect(!item.doc.hasRedactions)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    var refused = false
    promise.filePromiseProvider(promise, writePromiseTo: dir.appendingPathComponent("wrong.jpg")) { error in
        refused = (error as? DeckFailure) == .wrongType
    }
    #expect(refused)
    var completed = false
    promise.filePromiseProvider(promise, writePromiseTo: file) { error in
        #expect(error == nil)
        completed = true
    }
    #expect(completed)
    let exported = try ImageIOService.read(file)
    let src = try #require(CGImageSourceCreateWithData(bytes as CFData,nil))
    let copied = try #require(CGImageSourceCreateImageAtIndex(src,0,nil))
    for image in [copied,exported,preview] {
        canvas.draw(image,in: .init(x: 0,y: 0,width: 80,height: 48))
        let p = try #require(canvas.data?.assumingMemoryBound(to: UInt8.self))
        for y in 0..<48 {
            for x in 0..<80 {
                let i = (y*80+x)*4
                let masked = (10..<64).contains(x) && (5..<42).contains(y)
                guard p[i] == (masked ? 0 : 255), p[i+1] == 0, p[i+2] == 0, p[i+3] == 255 else {
                    Issue.record("Unexpected pixel at \(x), \(y)")
                    return
                }
            }
        }
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["action.png"])
}

@Test func folderGuard() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/guard-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for part in ["CloudStorage","Nextcloud","Mobile Documents","Dropbox","Nextcloud - Test","OneDrive-Personal","Dropbox_team"] {
        let folder = root.appendingPathComponent(part)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(throws: DeckFailure.folder) { try Destination.check(folder) }
    }
    try Destination.check(root)
}
