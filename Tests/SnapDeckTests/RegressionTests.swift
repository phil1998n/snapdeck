import AppKit
import Carbon.HIToolbox
import Testing
@testable import SnapDeck

@MainActor private func solidShot() throws -> CaptureResult {
    let c = try #require(CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 480,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    c.setFillColor(red: 1,green: 0,blue: 0,alpha: 1)
    c.fill(CGRect(x: 0,y: 0,width: 120,height: 80))
    return try CaptureResult(image: #require(c.makeImage()),mode: .region)
}

@MainActor @Test func foregroundThumbnailIsNeverOneEditBehind() throws {
    let item = try Shot(solidShot())
    func center() throws -> String? {
        CaptureGeometry.hex(at: CGPoint(x: 60,y: 40),in: try #require(item.thumb))
    }
    #expect(try center() == "#FF0000")
    item.doc.redact(.init(x: 40,y: 20,width: 40,height: 40))
    #expect(try center() == "#000000")
    item.doc.undo()
    #expect(try center() == "#FF0000")
    item.doc.redo()
    #expect(try center() == "#000000")
}

@Test func cannotDisableCacheToResurrectExpiredShots() {
    var index = DeckIndex()
    let expired = UUID(), valid = UUID()
    let now = ContinuousClock.now
    index.add(expired,cost: 1,cache: true,limit: 5,now: now - .seconds(3601))
    index.add(valid,cost: 1,cache: true,limit: 5,now: now - .seconds(1800))
    index.disableCache()
    #expect(index.visible == [valid])
    #expect(index.nextExpiry == nil)
}

@Test func rejectImpossibleCostsWithoutEviction() {
    var index = DeckIndex()
    let kept = UUID()
    index.add(kept,cost: 1,cache: false,limit: 3)
    let tooLarge = index.add(UUID(),cost: Int.max,cache: false,limit: 3)
    let negative = index.add(UUID(),cost: -1,cache: false,limit: 3)
    #expect(!tooLarge)
    #expect(!negative)
    #expect(index.visible == [kept])
}

@Test func reducingLimitIsAtomic() {
    var index = DeckIndex()
    let a = UUID(), b = UUID(), c = UUID()
    for id in [a,b,c] { index.add(id,cost: 1,cache: false,limit: 3) }
    let changed = index.trim(1,protecting: [a,c])
    #expect(!changed)
    #expect(index.visible == [c,b,a])
}

@Test func sessionSuspendsUntilAllReasonsClear() {
    typealias Reason = SessionBarrier.Reason
    let events: [Reason] = [.sleep,.displays,.inactive]
    for first in events {
        for second in events where second != first {
            var barrier = SessionBarrier()
            for reason in events { barrier.suspend(reason); barrier.suspend(reason) }
            barrier.resume(first)
            barrier.resume(first)
            barrier.resume(second)
            #expect(barrier.suspended)
            for reason in events { barrier.resume(reason) }
            #expect(!barrier.suspended)
            barrier.suspend(.termination)
            for reason in events + [.termination] { barrier.resume(reason) }
            #expect(barrier.suspended)
        }
    }
}

@Test func displayIdentityCannotSilentlyChange() {
    func display(_ id: UInt32 = 41,_ x: CGFloat = -1280,_ scale: CGFloat = 2,_ rotation: Double = 0) -> DisplayTarget {
        DisplayTarget(id: id,frame: CGRect(x: x,y: 10,width: 1280,height: 800),scale: scale,name: "Fixture",rotation: rotation)
    }
    let chosen = display()
    #expect(chosen.title.contains("2560 × 1600"))
    #expect(chosen.valid(in: [display(42,0),chosen]))
    for other in [display(1),display(41,0),display(41,-1280,1),display(41,-1280,2,90)] {
        #expect(!chosen.valid(in: [other]))
    }
    #expect(!display(0).valid(in: [display(0)]))
}

@MainActor @Test func lateTimerAndExactCacheBoundary() throws {
    let prefs = try #require(UserDefaults(suiteName: UUID().uuidString))
    let saved = prefs.volatileDomain(forName: UserDefaults.argumentDomain)
    defer {
        prefs.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        prefs.setVolatileDomain(saved,forName: UserDefaults.argumentDomain)
    }
    prefs.setVolatileDomain(["cache":true,"limit":5],forName: UserDefaults.argumentDomain)
    let start = ContinuousClock.now
    var clock = start
    let store = DeckStore(preferences: prefs, now: { clock })
    let image = try solidShot().image
    let first = try store.insert(.init(image: image,mode: .text,capturedAt: start))
    clock = start + .seconds(3599)
    let second = try store.insert(.init(image: image,mode: .window,capturedAt: clock))
    #expect(store.minutesLeft(first) == 1)
    #expect(store.minutesLeft(second) == 60)
    _ = try store.render(first)
    var evicted = Set<UUID>()
    store.onRemoved = { evicted.formUnion($0) }
    store.protectedIDs = { [first.id] }
    clock += .seconds(1)
    #expect(!store.isLive(first))
    #expect(throws: DeckFailure.expired) { _ = try store.render(first) }
    #expect(throws: DeckFailure.expired) { _ = try store.overlay(image,on: first) }
    #expect(throws: DeckFailure.expired) { _ = try store.insert(.init(image: image,mode: .scroll,capturedAt: start)) }
    #expect(evicted == [first.id])
    #expect(store.isLive(second))
    let baseline = store.residentRasterBytes
    try store.overlay(image,on: second)
    #expect(store.residentRasterBytes == baseline)
    let separate = try solidShot().image
    try store.overlay(separate,on: second)
    second.doc.undo()
    #expect(store.residentRasterBytes == baseline + image.height * image.bytesPerRow)
    store.dismiss(second)
    #expect(store.deck.isEmpty && store.all.count == 1)
    clock += .seconds(3599)
    store.purge()
    #expect(store.residentRasterBytes == 0)
    #expect(evicted == [first.id,second.id])
}

@Test func randomDeckStateTransitions() {
    var seed: UInt64 = 290_120_26
    func next(_ count: Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Int((seed >> 32) % UInt64(count))
    }
    var now = ContinuousClock.now
    var index = DeckIndex()
    var cache = true
    for _ in 0..<4000 {
        now += .seconds(next(48))
        index.purge(now: now)
        let before = index.entries.map(\.id)
        let live = index.visible
        let protected = Set(live.filter { _ in next(3) == 0 })
        let limit = next(22)
        switch next(12) {
        case 0:
            cache.toggle()
            if cache { index.enableCache(now: now) } else { index.disableCache(now: now) }
        case 1 where !before.isEmpty: index.dismiss(before[next(before.count)])
        case 2 where !before.isEmpty: index.remove(before[next(before.count)])
        default:
            let ok = index.add(UUID(),cost: next(50_000_000),cache: cache,limit: limit,now: now,protecting: protected)
            if !ok { #expect(index.entries.map(\.id) == before && index.visible == live) }
            else { #expect(index.visible.count <= max(1,min(20,limit))) }
            #expect(protected.isSubset(of: Set(index.visible)))
        }
        let entries = index.entries
        #expect(Set(entries.map(\.id)).count == entries.count && entries.count <= 30)
        #expect(entries.reduce(0) { $0 + $1.cost } <= DeckIndex.maxBytes)
        #expect(entries.allSatisfy { cache ? $0.deadline == $0.created + .seconds(3600) : ($0.deadline == nil && $0.shown) })
    }
}

@MainActor @Test func shortcutAndFormatValidation() {
    let modifiers = UInt32(shiftKey | optionKey)
    let a = KeyChord(code: 16,mods: modifiers,character: "Z")
    #expect(a.label.hasSuffix("Z"))
    let keys = [a,nil,KeyChord(code: 16,mods: modifiers),KeyChord(code: 53,mods: 0),
                KeyChord(code: 16,mods: .max),KeyChord(code: 21,mods: UInt32(shiftKey | cmdKey))]
    #expect(Hotkeys.rejected(keys) == [2,3,4,5])
    #expect(Hotkeys.defaults.allSatisfy { KeyChord(code: $0,mods: modifiers).valid })
    for name in ["png","jpg","tiff","heic"] {
        #expect(Destination.format(name) == name)
        #expect(Destination.format(name,masked: true) == "png")
    }
    for name in ["","../output.jpg","gif","pdf","png/../picture.jpg"] {
        #expect(Destination.format(name) == "png")
    }
}
