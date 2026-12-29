import Foundation
import Testing
@testable import SnapDeck

@Test func cacheClockAndDismissal() {
    var index = DeckIndex()
    let a = UUID(), b = UUID(), c = UUID()
    let t = ContinuousClock.now
    index.add(a, cost: 1, cache: true, limit: 3, now: t)
    index.add(b, cost: 2, cache: true, limit: 3, now: t + .seconds(30))
    index.add(c, cost: 3, cache: false, limit: 3, now: t + .seconds(42))
    #expect(index.visible == [c,b,a])
    index.dismiss(c)
    index.dismiss(a)
    #expect(index.visible == [b])
    index.purge(now: t + .seconds(3599))
    #expect(index.entries.map(\.id) == [b,a])
    index.purge(now: t + .seconds(3600))
    #expect(index.entries.map(\.id) == [b])
    index.purge(now: t + .seconds(3630))
    #expect(index.entries.isEmpty)
    #expect(index.nextExpiry == nil)
}

@Test func boundedDeck() {
    var index = DeckIndex()
    for _ in 0..<100 { index.add(UUID(), cost: 1, cache: true, limit: 5) }
    #expect(index.entries.count == 30)
    #expect(index.visible.count == 5)
    index.disableCache()
    #expect(index.entries.count == 5)
    #expect(index.nextExpiry == nil)
    index.add(UUID(), cost: DeckIndex.maxBytes, cache: true, limit: 20)
    #expect(index.entries.count == 1)
    #expect(DeckIndex().entries.isEmpty)
}

@Test func deckDoesNotSilentlyEvictEditsOrPins() {
    var index = DeckIndex()
    let edit = UUID(), plain = UUID(), pin = UUID()
    index.add(edit, cost: 1, cache: false, limit: 2)
    index.add(plain, cost: 1, cache: false, limit: 2)
    let pinned = index.add(pin, cost: 1, cache: false, limit: 2, protecting: [edit])
    #expect(pinned)
    #expect(index.visible == [pin, edit])
    let accepted = index.add(UUID(), cost: 1, cache: false, limit: 2, protecting: [pin, edit])
    #expect(!accepted)
    #expect(index.visible == [pin, edit])
    index.dismiss(edit)
    #expect(index.visible == [pin])
}
