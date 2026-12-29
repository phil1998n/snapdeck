import AppKit
import Testing
@testable import SnapDeck

@MainActor @Suite(.serialized) struct ReleaseGateTests {
    @Test func scrollFullRetryAndEscape() async throws {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var override = original
        override["limit"] = 3
        override["cache"] = false
        override["autoEdit"] = false
        defaults.setVolatileDomain(override,forName: UserDefaults.argumentDomain)
        defer {
            defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            defaults.setVolatileDomain(original,forName: UserDefaults.argumentDomain)
        }
        let driver = try LocalScroller(), owner = Coordinator()
        let initial = try driver.frame()
        owner.scroll = ScrollSession(owner: owner,initial: initial,driver: driver)
        owner.performCommand(99)
        #expect(owner.scroll == nil)
        owner.capturing = true // No windows or display queries on deck refresh.
        for _ in 0..<3 {
            let item = try owner.store.insert(.init(image: initial,mode: .region))
            item.doc.redact(.init(x: 0,y: 0,width: 12,height: 12))
        }
        let session = ScrollSession(owner: owner,initial: initial,driver: driver)
        owner.scroll = session
        driver.view.contentView.scroll(to: CGPoint(x: 0,y: 54))
        session.next()
        for _ in 0..<150 where session.busy { try await Task.sleep(for: .milliseconds(10)) }
        try #require(session.count == 2)
        session.finish()
        #expect(owner.scroll === session && session.stopped && session.problem != nil)
        #expect(owner.store.deck.count == 3)
        owner.performCommand(99)
        #expect(owner.scroll === session)
        owner.store.delete(try #require(owner.store.deck.last))
        session.finish()
        #expect(owner.scroll == nil && owner.store.deck.first?.mode == .scroll)
        #expect(owner.store.deck.first?.doc.scene.source.height == 234)
        let limited = ScrollSession(owner: owner,initial: initial,driver: driver)
        owner.scroll = limited
        limited.count = Stitcher.maxFrames
        let requests = driver.requests
        limited.next()
        #expect(limited.stopped && driver.requests == requests)
        limited.stop()
    }

    @Test func targetAndDragStayBound() throws {
        let a = CaptureWindow(id: 1,owner: 77,frame: CGRect(x: 0,y: 0,width: 60,height: 60))
        let b = CaptureWindow(id: 2,owner: a.owner,frame: a.frame)
        #expect(a.isFront(at: .zero,in: [a,b]))
        #expect(!a.isFront(at: .zero,in: [b,a]))
        #expect(!a.isFront(at: .zero,in: []))
        #expect(!a.isFront(at: .zero,in: [CaptureWindow(id: a.id,owner: a.owner,frame: a.frame.offsetBy(dx: 2,dy: 0))]))
        let surface = DragHandle.Surface(frame: .zero)
        let id = UUID()
        func handle(_ key: UUID) -> DragHandle {
            DragHandle(itemID: key,source: { throw DeckFailure.unavailable },click: {},failure: { _ in })
        }
        surface.control = handle(id)
        surface.start = .zero
        surface.control = handle(id)
        #expect(surface.start != nil)
        surface.control = handle(UUID())
        #expect(surface.start == nil)
    }

    @Test func derivedShotsAndStaleBatches() throws {
        let frame = try LocalScroller().frame()
        let store = DeckStore()
        let first = try store.insert(.init(image: frame,mode: .region))
        let second = try store.insert(.init(image: frame,mode: .region))
        let original = DeckBatch(store)
        first.doc.redact(.init(x: 1,y: 2,width: 20,height: 24))
        #expect(!original.current(in: store))
        let active = DeckBatch(store)
        let merged = try Shot(active.combined(in: store))
        #expect(merged.doc.hasRedactions)
        #expect(Destination.format("jpg",masked: merged.doc.hasRedactions) == "png")
        second.doc.choose(.crop)
        second.doc.updateCrop(.init(x: 1,y: 1,width: 28,height: 40))
        #expect(!active.current(in: store))
        #expect(throws: CanvasError.pendingRegion) { try store.overlay(frame,on: second) }
        second.doc.cancelCrop()
        #expect(active.current(in: store))
        store.delete(second)
        #expect(!active.current(in: store))
    }

    @Test func cachePreviewAndExpiry() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false,forKey: "cache")
        defaults.set(10,forKey: "limit")
        var now = ContinuousClock.now
        let store = DeckStore(preferences: defaults,now: { now })
        let frame = try LocalScroller().frame()
        let first = try store.insert(.init(image: frame,mode: .region,capturedAt: now))
        try #require(!store.cache)
        let second = try store.insert(.init(image: frame,mode: .region,capturedAt: now + .seconds(2)))
        now += .seconds(3601)
        var asked = [Int]()
        let confirmed = store.changeCache(true) { count in
            asked.append(count)
            now += .seconds(2)
            return count == 1
        }
        #expect(!confirmed && asked == [1,2])
        #expect(store.isLive(first) && store.isLive(second))
        store.changeCache(true) { $0 == 2 }
        #expect(!store.isLive(first))
        let next = try store.insert(.init(image: frame,mode: .region,capturedAt: now))
        store.dismiss(next)
        let cancelled = store.changeCache(false) { count in
            #expect(count == 1)
            return false
        }
        #expect(!cancelled && store.isLive(next))
        try store.insert(.init(image: frame,mode: .region,capturedAt: now))
        let batch = DeckBatch(store)
        now += .seconds(3600)
        #expect(!batch.current(in: store))
        store.clearAll()
    }

    @Test func commitChecksTargetAndSnapshot() throws {
        let fm = FileManager.default
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/rc-" + UUID().uuidString)
        let dir = root.appendingPathComponent("chosen")
        try fm.createDirectory(at: dir,withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let image = try LocalScroller().frame()
        let movie = try DeckGIF.export([image,image],seconds: 0.2)
        let other = Data("replacement".utf8)
        for ext in ["png","gif"] {
            let file = dir.appendingPathComponent("out." + ext)
            func approve(_ replace: Bool) throws -> ImageIOService.ApprovedOutput {
                try .init(file,allowReplacement: replace)
            }
            func prepare(_ target: ImageIOService.ApprovedOutput) throws -> ImageIOService.PreparedOutput {
                if ext == "gif" { return try ImageIOService.prepare(movie,for: target) }
                return try ImageIOService.prepare(image,for: target)
            }
            let absent = try approve(false)
            try other.write(to: file)
            #expect(throws: (any Error).self) { try prepare(absent) }
            let changed = try approve(true)
            try Data([0]).write(to: file,options: .atomic)
            #expect(throws: (any Error).self) { try prepare(changed) }
            do {
                let staged = try prepare(approve(true))
                try other.write(to: file,options: .atomic)
                #expect(throws: (any Error).self) { try staged.commit() }
            }
            #expect(throws: DeckFailure.expired) { try prepare(approve(true)).commit { false } }
            var checks = 0
            #expect(throws: DeckFailure.expired) {
                try prepare(approve(true)).commit { checks += 1; return checks == 1 }
            }
            #expect(checks == 2)
            #expect(try Data(contentsOf: file) == other)
            try prepare(approve(true)).commit()
            #expect(try ImageIOService.read(file).width == image.width)
        }
        let original = try Destination.identity(dir)
        let ticket = try ImageIOService.ApprovedOutput(dir.appendingPathComponent("new.png"),allowReplacement: false)
        let moved = root.appendingPathComponent("moved")
        try fm.moveItem(at: dir,to: moved)
        try fm.createDirectory(at: dir,withIntermediateDirectories: false)
        #expect(try Destination.identity(dir) != original)
        #expect(throws: (any Error).self) { try ImageIOService.prepare(image,for: ticket) }
        #expect(try fm.contentsOfDirectory(atPath: dir.path).isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: moved.path).sorted() == ["out.gif","out.png"])
    }
}
