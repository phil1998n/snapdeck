import AppKit
import Combine

extension CaptureMode {
    var label: String {
        switch self {
        case .region: return tr("Bereich", "Area")
        case .display: return tr("Bildschirm", "Screen")
        case .window: return tr("Fenster", "Window")
        case .scroll: return tr("Scrollen", "Scroll")
        case .text: return tr("Text", "Text")
        case .measure: return tr("Abstand", "Distance")
        case .color: return tr("Farbe", "Color")
        }
    }

    var command: String {
        switch self {
        case .region: return tr("Bereich aufnehmen", "Capture Area")
        case .display: return tr("Ganzen Bildschirm aufnehmen", "Capture Full Screen")
        case .window: return tr("Fenster aufnehmen", "Capture Window")
        case .scroll: return tr("Scrollend aufnehmen", "Scrolling Capture")
        case .text: return tr("Text erkennen", "Recognize Text")
        case .measure: return tr("Abstand messen", "Measure Distance")
        case .color: return tr("Farbe aufnehmen", "Pick Color")
        }
    }

    var symbol: String {
        switch self {
        case .region: return "viewfinder"
        case .window: return "macwindow"
        case .display: return "display"
        case .scroll: return "scroll"
        case .text: return "text.viewfinder"
        case .measure: return "ruler"
        case .color: return "eyedropper"
        }
    }
}

struct DeckIndex {
    struct Entry {
        let id: UUID
        let date: Date
        let cost: Int
        let created: ContinuousClock.Instant
        var deadline: ContinuousClock.Instant?
        var shown = true
    }
    private(set) var entries: [Entry] = []
    var visible: [UUID] { entries.filter(\.shown).map(\.id) }
    var nextExpiry: ContinuousClock.Instant? { entries.compactMap(\.deadline).min() }
    static let maxBytes = 320 * 1024 * 1024
    static let lifetime: Duration = .seconds(3600)

    @discardableResult mutating func add(_ id: UUID, cost: Int, cache: Bool, limit: Int, date: Date = Date(),
                      now: ContinuousClock.Instant = .now, protecting: Set<UUID> = []) -> Bool {
        purge(now: now)
        guard (1...Self.maxBytes).contains(cost), !entries.contains(where: { $0.id == id }) else { return false }
        let previous = entries
        entries.insert(Entry(id: id, date: date, cost: cost,
                             created: now, deadline: cache ? now + Self.lifetime : nil), at: 0)
        guard trim(limit, protecting: protecting.union([id])) else {
            entries = previous
            return false
        }
        return true
    }

    @discardableResult mutating func trim(_ limit: Int, protecting: Set<UUID> = []) -> Bool {
        var candidate = self
        guard candidate.trimInPlace(limit, protecting: protecting) else { return false }
        self = candidate
        return true
    }

    private mutating func trimInPlace(_ limit: Int, protecting: Set<UUID>) -> Bool {
        let n = min(max(1, limit), 20)
        while visible.count > n {
            guard let victim = visible.last(where: { !protecting.contains($0) }) else { return false }
            dismiss(victim)
        }
        while entries.count > 30 || entries.reduce(0, { $0 + $1.cost }) > Self.maxBytes {
            guard let victim = entries.lastIndex(where: { !protecting.contains($0.id) }) else { return false }
            entries.remove(at: victim)
        }
        return true
    }

    mutating func dismiss(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        if entries[i].deadline == nil { entries.remove(at: i) }
        else { entries[i].shown = false }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
    mutating func purge(now: ContinuousClock.Instant = .now) {
        entries.removeAll { $0.deadline.map { $0 <= now } ?? false }
    }
    mutating func enableCache(now: ContinuousClock.Instant = .now) {
        for i in entries.indices { entries[i].deadline = entries[i].created + Self.lifetime }
        purge(now: now)
    }
    func contains(_ id: UUID, now: ContinuousClock.Instant = .now) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }) else { return false }
        return entry.deadline.map { $0 > now } ?? true
    }

    mutating func disableCache(now: ContinuousClock.Instant = .now) {
        purge(now: now)
        entries = entries.filter(\.shown).map { Entry(id: $0.id, date: $0.date, cost: $0.cost, created: $0.created, deadline: nil) }
    }
}

@MainActor final class Shot: ObservableObject, Identifiable {
    let id = UUID()
    let date: Date
    let mode: CaptureMode
    let doc: CanvasDocument
    @Published private(set) var thumb: CGImage?
    let sourceBytes: Int
    var onEdit: (() -> Void)?
    var time: String { date.formatted(date: .omitted, time: .shortened) }
    var title: String { mode.label + " · " + time }

    init(_ result: CaptureResult) {
        mode = result.mode
        date = result.date
        sourceBytes = result.image.bytesPerRow * result.image.height
        doc = CanvasDocument(image: result.image, bakedRedactions: result.containsRedactions)
        refresh()
        doc.onCommit = { [weak self] in self?.refresh() }
    }

    private var rendered: UInt64?
    private func refresh() {
        guard rendered != doc.revision else { return }
        rendered = doc.revision
        thumb = try? doc.preview(maxDimension: 640)
        onEdit?()
    }
}

@MainActor final class DeckStore: ObservableObject {
    @Published private(set) var all: [Shot] = []
    @Published private(set) var deck: [Shot] = []
    private var index = DeckIndex()
    private var timer: Task<Void, Never>?
    var onRemoved: ((Set<UUID>) -> Void)?
    var onChange: (() -> Void)?
    var onEdit: ((UUID) -> Void)?
    @Published private(set) var searchGeneration = 0
    private let preferences: UserDefaults
    private let now: () -> ContinuousClock.Instant
    static let overlayLimit = 256 * 1024 * 1024

    init(preferences: UserDefaults = .standard, now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.preferences = preferences
        self.now = now
    }

    var cache: Bool { preferences.bool(forKey: "cache") }
    var limit: Int { preferences.object(forKey: "limit") as? Int ?? 10 }

    var residentRasterBytes: Int {
        all.reduce(0) { total,item in
            let thumb = item.thumb.map { $0.bytesPerRow * $0.height } ?? 0
            return total + item.sourceBytes + item.doc.overlayBytes + item.doc.effectBytes + thumb
        }
    }

    func minutesLeft(_ item: Shot) -> Int? {
        guard let deadline = index.entries.first(where: { $0.id == item.id })?.deadline else { return nil }
        let remaining = now().duration(to: deadline)
        return remaining <= .zero ? 0 : Int(ceil(remaining / Duration.seconds(60)))
    }

    func isLive(_ item: Shot) -> Bool { index.contains(item.id,now: now()) }

    func render(_ item: Shot) throws -> CGImage {
        guard isLive(item) else { throw DeckFailure.expired }
        let frame = try item.doc.render()
        guard isLive(item) else { throw DeckFailure.expired }
        return frame
    }

    @discardableResult func overlay(_ image: CGImage, on item: Shot) throws -> Bool {
        guard isLive(item) else { throw DeckFailure.expired }
        guard item.doc.pendingRegion == nil else { throw CanvasError.pendingRegion }
        let others = all.reduce(0) { $0 + ($1 === item ? 0 : $1.doc.overlayBytes) }
        return item.doc.addOverlay(image,budget: min(192 * 1024 * 1024, max(0, Self.overlayLimit - others)))
    }

    var protectedIDs: () -> Set<UUID> = { [] }
    private var protected: Set<UUID> {
        protectedIDs().union(all.filter { $0.doc.canUndo || $0.doc.canRedo || $0.doc.pendingRegion != nil }.map(\.id))
    }

    @discardableResult func insert(_ result: CaptureResult) throws -> Shot {
        let time = now()
        index.purge(now: time)
        guard !cache || result.capturedAt + DeckIndex.lifetime > time else { sync(); throw DeckFailure.expired }
        let (cost, overflow) = result.image.bytesPerRow.multipliedReportingOverflow(by: result.image.height)
        guard !overflow, (1...DeckIndex.maxBytes).contains(cost) else { sync(); throw DeckFailure.tooLarge }
        let item = Shot(result)
        let id = item.id
        item.onEdit = { [weak self] in
            self?.searchGeneration &+= 1
            self?.onEdit?(id)
        }
        guard index.add(item.id, cost: cost, cache: cache, limit: limit,
                        date: result.date, now: result.capturedAt, protecting: protected) else { sync(); throw DeckFailure.full }
        all.insert(item, at: 0)
        sync()
        return item
    }

    func dismiss(_ item: Shot) { index.dismiss(item.id); sync() }
    private func cachePreview(_ enabled: Bool) -> (DeckIndex,Set<UUID>) {
        var preview = index
        let instant = now()
        if enabled { preview.enableCache(now: instant) } else { preview.disableCache(now: instant) }
        return (preview, Set(index.entries.map(\.id)).subtracting(preview.entries.map(\.id)))
    }

    @discardableResult func changeCache(_ enabled: Bool,confirm: (Int) -> Bool) -> Bool {
        var (candidate,lost) = cachePreview(enabled)
        while !lost.isEmpty {
            guard confirm(lost.count) else { return false }
            let (fresh,actual) = cachePreview(enabled)
            candidate = fresh
            if lost == actual { break }
            lost = actual
        }
        index = candidate
        preferences.set(enabled,forKey: "cache")
        sync()
        return true
    }

    func clearDeck() { for id in index.visible { index.dismiss(id) }; sync() }
    func delete(_ item: Shot) { index.remove(item.id); sync() }
    func clearAll() { index = DeckIndex(); sync() }
    func purge() { index.purge(now: now()); sync() }
    @discardableResult func settingsChanged() -> Bool {
        if cache { index.enableCache(now: now()) } else { index.disableCache(now: now()) }
        let trimmed = index.trim(limit, protecting: protected)
        sync()
        return trimmed
    }

    private func sync() {
        index.purge(now: now())
        let keep = Set(index.entries.map(\.id))
        let removed = Set(all.map(\.id)).subtracting(keep)
        if !removed.isEmpty {
            all.removeAll { removed.contains($0.id) }
        }
        let visible = Set(index.visible)
        deck = all.filter { visible.contains($0.id) }
        if !removed.isEmpty { onRemoved?(removed) }
        timer?.cancel()
        if let deadline = index.nextExpiry {
            timer = Task { [weak self] in
                do { try await ContinuousClock().sleep(until: deadline) } catch { return }
                self?.purge()
            }
        }
        onChange?()
    }
}
