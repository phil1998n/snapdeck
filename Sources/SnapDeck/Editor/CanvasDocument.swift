import AppKit
import Combine

@MainActor
final class CanvasDocument: ObservableObject {
    private(set) var scene: CanvasScene
    private var past: [CanvasScene] = []
    private var future: [CanvasScene] = []
    @Published private(set) var revision: UInt64 = 0
    var onCommit: (() -> Void)?

    // Keep undo and redo together within one budget. Count layer arrays, point
    // buffers and UTF-8 bytes conservatively, even when shared between snapshots.
    private static let historyBudget = 32 * 1024 * 1024
    private static let overlayLimit = 192 * 1024 * 1024
    private var retainedVectorBytes = 0
    private(set) var overlayBytes = 0
    var effectBytes: Int {
        scene.effects == CanvasEffects() ? 0 : scene.source.width * scene.source.height * 4
    }
    static let maxTrailCount = 32_768
    static let maxTextBytes = 16_384

    @Published private(set) var tool: CanvasTool = .arrow
    @Published private(set) var cropFrame: CropFrame?
    @Published var selectedID: UUID?
    @Published var ink: CanvasInk = .red
    @Published var weight: CGFloat = 8
    @Published var filled = false
    @Published var samplingRadius = 0
    @Published var measureSource = false { didSet { refreshMeasurement() } }
    @Published var snapToPixels = true { didSet { refreshMeasurement() } }
    private var measuredPoints: (CGPoint, CGPoint)?
    private(set) var measurement: CanvasMeasurement?
    @Published var message: String? {
        didSet {
            if message == nil {
                sampledHex = nil
                measuredPoints = nil
                measurement = nil
            }
        }
    }
    var sampledHex: String?

    private let bakedRedactions: Bool
    init(image: CGImage, bakedRedactions: Bool = false) {
        self.bakedRedactions = bakedRedactions
        scene = CanvasScene(image)
    }

    var outputSize: CGSize { scene.outputSize }
    var hasRedactions: Bool { bakedRedactions || scene.hasMasks }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var selected: CanvasLayer? { scene.layers.first { $0.id == selectedID } }
    var displayInk: CanvasInk { selected?.ink ?? (tool == .highlight ? markerInk : ink) }
    private var markerInk: CanvasInk = .yellow

    // A crop remains pending after mouse-up, including while editing exact
    // values or switching documents. Existing export gates cover both modes.
    private weak var regionGesture: AnyObject?
    private let cropToken = NSObject()
    var pendingRegion: AnyObject? {
        get { cropFrame == nil ? regionGesture : cropToken }
        set { regionGesture = newValue }
    }

    func render() throws -> CGImage {
        guard pendingRegion == nil else { throw CanvasError.pendingRegion }
        return try scene.render()
    }
    func preview(maxDimension: Int) throws -> CGImage {
        guard pendingRegion == nil else { throw CanvasError.pendingRegion }
        return try scene.render(maxDimension: maxDimension)
    }

    func measure(from start: CGPoint, to end: CGPoint) {
        measuredPoints = (start, end)
        refreshMeasurement()
    }

    private func refreshMeasurement() {
        guard let (start, end) = measuredPoints else { return }
        let transform: CGAffineTransform = measureSource ? .identity : scene.transform
        let result = CanvasMeasurement(from: start, to: end, transform: transform, snap: snapToPixels)
        measurement = result
        message = result.summary
    }

    func selectTool(_ key: String) {
        let aliases: [String: CanvasTool] = ["measure": .measure, "color": .color, "redact": .redact]
        let letter = key.lowercased()
        if let next = CanvasTool(rawValue: letter) ?? aliases[letter] { choose(next) }
    }

    func choose(_ next: CanvasTool) {
        if next == .crop && cropFrame != nil { return }
        selectedID = nil
        message = nil
        cropFrame = next == .crop ? CropFrame(scene: scene) : nil
        tool = next
    }

    /// The public editing API uses uncropped source coordinates, as do
    /// annotations. The inspector and gesture model show upright pixels.
    func updateCrop(_ source: CGRect) {
        guard let frame = cropFrame, source.isValidRegion, !source.isInfinite else { return }
        setCropPixels(source.applying(frame.sourceToUpright))
    }

    func setCropPixels(_ pixels: CGRect) {
        guard var frame = cropFrame else { return }
        frame.setPixels(pixels)
        if frame != cropFrame { cropFrame = frame }
    }

    func moveCrop(x: CGFloat, y: CGFloat) {
        guard var frame = cropFrame else { return }
        frame.move(x: x, y: y)
        if frame != cropFrame { cropFrame = frame }
    }

    var proposedCropSize: CGSize {
        guard let frame = cropFrame else { return outputSize }
        var preview = scene
        preview.crop = frame.sourceRect
        return preview.outputSize
    }

    func applyCrop() {
        guard let rect = cropFrame?.sourceRect else { return }
        if rect == scene.crop { cancelCrop(); return }
        crop(rect)
    }

    func cancelCrop() {
        if cropFrame != nil { choose(.select) }
    }

    // Snapshots share CGImages and copy-on-write vertex buffers. Previews and
    // mouse moves never touch either stack. One completed gesture = one edit.
    private func commit(_ update: (inout CanvasScene) -> Void) {
        // Undo removes a state from past but keeps its storage live in future.
        // A divergent edit releases the entire redo branch before accounting.
        retainedVectorBytes -= future.reduce(0) { $0 + $1.vectorBytes }
        future.removeAll()
        past.append(scene)
        update(&scene)
        retainedVectorBytes += scene.vectorBytes
        while !past.isEmpty && (past.count > 100 || retainedVectorBytes > Self.historyBudget) {
            retainedVectorBytes -= past.removeFirst().vectorBytes
        }
        if overlayBytes > 0 || scene.layers.contains(where: { $0.overlay != nil }) {
            overlayBytes = retainedOverlays()
        }
        publish()
    }

    private func publish() {
        // Any committed scene change supersedes the gesture's geometry.
        // Refresh observers only after the new pixels can be rendered.
        pendingRegion = nil
        cancelCrop()
        message = nil
        revision &+= 1
        onCommit?()
    }

    func undo() {
        if cropFrame != nil { cancelCrop(); return }
        guard let old = past.popLast() else { return }
        future.append(scene)
        scene = old
        selectedID = nil
        publish()
    }

    func redo() {
        if cropFrame != nil { cancelCrop(); return }
        guard let next = future.popLast() else { return }
        past.append(scene)
        scene = next
        selectedID = nil
        publish()
    }

    func crop(_ rect: CGRect) {
        guard rect.isValidRegion else { return }
        let clipped = rect.standardized.integral.intersection(scene.crop)
        guard !clipped.isEmpty, clipped != scene.crop else { return }
        commit { $0.crop = clipped }
        choose(.select)
    }

    func redact(_ rect: CGRect) {
        guard rect.isValidRegion else { return }
        let clipped = rect.standardized.integral.intersection(scene.crop)
        guard !clipped.isEmpty else { return }
        append(CanvasLayer(tool: .redact, a: clipped.origin, b: clipped.lowerRight, ink: .black))
    }

    func makeLayer(_ tool: CanvasTool, at point: CGPoint, to end: CGPoint) -> CanvasLayer {
        var layer = CanvasLayer(tool: tool, a: point, b: end, ink: tool == .highlight ? markerInk : ink, weight: weight)
        layer.filled = filled
        if tool == .number {
            let last = scene.layers.filter { $0.tool == .number }.compactMap { Int($0.text) }.max() ?? 0
            layer.text = String(last + 1)
        }
        return layer
    }

    private func retainedOverlays(adding image: CGImage? = nil) -> Int {
        // A new edit discards redo. The cached total of a document with a redo
        // branch stays unchanged on undo/redo, as both stacks still retain it.
        var seen: Set<ObjectIdentifier> = [ObjectIdentifier(scene.source)]
        var bytes = 0
        func count(_ bitmap: CGImage) {
            guard seen.insert(ObjectIdentifier(bitmap)).inserted else { return }
            if bitmap.height > 0, bitmap.bytesPerRow <= (Int.max - bytes) / bitmap.height {
                bytes += bitmap.bytesPerRow * bitmap.height
            } else { bytes = Int.max }
        }
        if let image { count(image) }
        for state in past + [scene] {
            for layer in state.layers {
                if let bitmap = layer.overlay { count(bitmap) }
            }
        }
        return bytes
    }

    private func accepts(_ layer: CanvasLayer, budget: Int) -> Bool {
        guard layer.trail.count <= Self.maxTrailCount, layer.text.utf8.count <= Self.maxTextBytes,
              layer.text.count <= 2048 else {
            message = tr("Anmerkung zu groß. Bitte kürzen.", "Annotation too large. Please shorten it.")
            return false
        }
        if let image = layer.overlay, retainedOverlays(adding: image) > min(budget, Self.overlayLimit) {
            message = tr("Zu viele große Bildebenen. Bitte ein kleineres Bild wählen.", "Too many large layers. Choose a smaller image.")
            return false
        }
        return true
    }

    @discardableResult
    func append(_ layer: CanvasLayer, budget: Int = 192 * 1024 * 1024) -> Bool {
        guard scene.layers.count < 1500 else {
            message = tr("Maximal 1500 Ebenen.", "Maximum of 1,500 layers.")
            return false
        }
        guard !scene.layers.contains(where: { $0.id == layer.id }), accepts(layer, budget: budget) else { return false }
        let vertices = scene.layers.reduce(layer.trail.count) { $0 + $1.trail.count }
        guard vertices <= 262_144 else {
            message = tr("Zu viele Freihandpunkte im Bild.", "Too many freehand points in this image.")
            return false
        }
        selectedID = nil
        commit { $0.layers.append(layer) }
        return true
    }

    @discardableResult
    func addOverlay(_ image: CGImage, budget: Int = 192 * 1024 * 1024) -> Bool {
        let size = scene.crop
        let ratio = min(1, min(size.width / CGFloat(image.width), size.height / CGFloat(image.height)) * 0.6)
        let dx = max(0.5, CGFloat(image.width) * ratio / 2)
        let dy = max(0.5, CGFloat(image.height) * ratio / 2)
        let overlay = CanvasLayer(tool: .select, a: CGPoint(x: size.midX - dx, y: size.midY - dy),
                                  b: CGPoint(x: size.midX + dx, y: size.midY + dy), overlay: image)
        guard append(overlay, budget: budget) else { return false }
        choose(.select)
        selectedID = overlay.id
        return true
    }

    func replace(_ layer: CanvasLayer) {
        guard let index = scene.layers.firstIndex(where: { $0.id == layer.id }),
              scene.layers[index].tool == layer.tool, scene.layers[index].overlay === layer.overlay,
              accepts(layer, budget: Self.overlayLimit) else { return }
        if layer.tool == .redact, !layer.bounds.intersection(scene.crop).isValidRegion { return }
        commit { $0.layers[index] = layer }
    }

    func removeSelection() {
        guard let id = selectedID, let index = scene.layers.firstIndex(where: { $0.id == id }) else { return }
        commit { $0.layers.remove(at: index) }
        selectedID = nil
    }

    func front() {
        guard let id = selectedID, let index = scene.layers.firstIndex(where: { $0.id == id }),
              index != scene.layers.count - 1 else { return }
        commit { state in
            let layer = state.layers.remove(at: index)
            state.layers.append(layer)
        }
    }

    func duplicate() {
        guard let current = selected else { return }
        var copy = current.translated(dx: 12, dy: 12, in: scene.crop)
        if copy.bounds.intersection(scene.crop).isNull { copy = current }
        copy.id = UUID()
        if copy.tool == .number { copy.text = makeLayer(.number, at: copy.a, to: copy.b).text }
        if append(copy) { selectedID = copy.id }
    }

    func changeInk(_ next: CanvasInk) {
        if var layer = selected {
            guard layer.tool != .redact, layer.overlay == nil, layer.ink != next else { return }
            layer.ink = next
            replace(layer)
        } else if tool == .highlight {
            markerInk = next
        } else { ink = next }
    }

    func changeWeight(_ next: CGFloat) {
        if var layer = selected {
            guard layer.weight != next, layer.overlay == nil, layer.tool != .redact else { return }
            layer.weight = next
            replace(layer)
        } else { weight = next }
    }

    func setEffects(_ effects: CanvasEffects) {
        let next = effects.bounded
        guard next != scene.effects else { return }
        commit { $0.effects = next }
    }

    func fitting(_ pixels: Int, byWidth: Bool) throws -> CanvasLayout {
        var next = scene
        let imageWidth = next.layout.turns.isMultiple(of: 2) ? byWidth : !byWidth
        let original = imageWidth ? next.crop.width : next.crop.height
        let inside = CGFloat(pixels) - 2 * next.layout.padding
        guard (1...32768).contains(pixels), inside >= 1, original > 0 else { throw CanvasError.size }
        next.layout.scale = inside / original
        try CanvasScene.check(next.outputSize)
        return next.layout
    }

    func setLayout(_ proposed: CanvasLayout) {
        guard proposed.padding.isFinite, proposed.padding >= 0,
              proposed.scale.isFinite, proposed.scale > 0 else {
            message = CanvasError.size.localizedDescription
            return
        }
        var layout = proposed
        layout.turns = (layout.turns % 4 + 4) % 4
        layout.padding = layout.padding.rounded()
        guard layout != scene.layout else { return }
        var next = scene
        next.layout = layout
        do {
            try CanvasScene.check(next.outputSize)
            commit { $0.layout = layout }
        } catch { message = error.localizedDescription }
    }

    func hit(_ point: CGPoint, tolerance: CGFloat) -> CanvasLayer? {
        // Masks are always drawn on top, independent of layer order.
        let layers = scene.layers.reversed()
        let pixel = point.applying(scene.transform)
        return layers.first {
            guard $0.tool == .redact else { return false }
            let mask = $0.bounds.integral.intersection(scene.crop)
            return !mask.isEmpty && mask.applying(scene.transform).integral.contains(pixel)
        } ?? layers.first { $0.tool != .redact && $0.contains(point, tolerance: tolerance) }
    }

    func nudge(dx: CGFloat, dy: CGFloat) {
        guard let layer = selected else { return }
        let vector = CGSize(width: dx, height: dy)
            .applying(CGAffineTransform(rotationAngle: -CGFloat(scene.layout.turns) * .pi / 2))
        let next = layer.translated(dx: vector.width.rounded(), dy: vector.height.rounded(), in: scene.crop)
        guard next.a != layer.a || next.b != layer.b,
              !next.bounds.intersection(scene.crop).isNull else { return }
        replace(next)
    }

    func cycleSelection(backwards: Bool) {
        let visible = scene.layers.reversed().filter { !$0.bounds.intersection(scene.crop).isNull }
        guard !visible.isEmpty else { return }
        let next: Int
        if let current = visible.firstIndex(where: { $0.id == selectedID }) {
            next = (current + (backwards ? -1 : 1) + visible.count) % visible.count
        } else {
            next = backwards ? visible.count - 1 : 0
        }
        choose(.select)
        selectedID = visible[next].id
        message = nil
    }
}

private extension CanvasScene {
    var vectorBytes: Int {
        layers.reduce(layers.capacity * MemoryLayout<CanvasLayer>.stride) {
            $0 + $1.trail.capacity * MemoryLayout<CGPoint>.stride + $1.text.utf8.count
        }
    }
}
