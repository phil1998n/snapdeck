import CoreGraphics
import Foundation
import Testing
@testable import SnapDeck

/// Fixtures have explicit RGBA bytes, independent of the canvas renderer.
private func editorFixture(_ w: Int, _ h: Int, _ pixel: (Int, Int) -> [UInt8]) throws -> CGImage {
    var bytes: [UInt8] = []
    for y in 0..<h { for x in 0..<w { bytes += pixel(x, y) } }
    let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    return try #require(CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                               space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
}

private func editorBytes(_ image: CGImage) throws -> [UInt8] {
    let data = try #require(image.dataProvider?.data)
    return Array(data as Data)
}

@MainActor @Test func editorCropFollowsTopLeftAndRotation() throws {
    let source = try editorFixture(8, 6) { x, y in [UInt8(x), UInt8(y), 255, 255] }
    let doc = CanvasDocument(image: source)
    doc.crop(CGRect(x: 2.8, y: 1.25, width: 9, height: 2.8))
    #expect(doc.outputSize == CGSize(width: 6, height: 4))
    let cropped = try editorBytes(doc.render())
    #expect(Array(cropped.prefix(4)) == [2, 1, 255, 255])
    #expect(Array(cropped.suffix(4)) == [7, 4, 255, 255])
    doc.setLayout(CanvasLayout(turns: 1))
    #expect(doc.outputSize == CGSize(width: 4, height: 6))
    let rotated = try editorBytes(doc.render())
    #expect(Array(rotated.prefix(4)) == [2, 4, 255, 255])
    #expect(Array(rotated.suffix(4)) == [7, 1, 255, 255])
    doc.undo()
    doc.undo()
    let original = try editorBytes(doc.render())
    let expected = try editorBytes(source)
    #expect(original == expected)
}

@MainActor @Test func editorRedactionCoversLaterLayersAndFractionalEdges() throws {
    let source = try editorFixture(18, 12) { x, y in [UInt8(x), UInt8(y), 40, 100] }
    let doc = CanvasDocument(image: source)
    doc.redact(CGRect(x: 1.8, y: 2.2, width: 11.6, height: 7))
    let overlay = try editorFixture(6, 6) { _, _ in [255, 255, 255, 255] }
    doc.addOverlay(overlay)
    var marker = doc.makeLayer(.highlight, at: CGPoint(x: 2, y: 2), to: CGPoint(x: 13, y: 9))
    marker.opacity = 0.1
    doc.append(marker)
    let out = try editorBytes(doc.render())
    for y in 0..<12 {
        for x in 0..<18 {
            let index = 4 * (y * 18 + x)
            let covered = (1..<14).contains(x) && (2..<10).contains(y)
            let expected: [UInt8] = covered ? [0, 0, 0, 255] : [UInt8(x), UInt8(y), 40, 100]
            #expect(Array(out[index..<(index + 4)]) == expected)
        }
    }
}

@MainActor @Test func editorMaskedValueNeverAffectsResampledPixels() throws {
    // Change only the secret. All destination bytes, even just outside the
    // redaction, must stay identical after resize, rotation, padding and shadow.
    func document(_ secret: UInt8) throws -> CanvasDocument {
        let source = try editorFixture(47, 31) { x, y in
            let value: UInt8 = (2..<10).contains(x) && (4..<11).contains(y) ? secret : 127
            return [value, 90, 50, 255]
        }
        let doc = CanvasDocument(image: source)
        doc.redact(CGRect(x: 2, y: 4, width: 8, height: 7))
        doc.setLayout(CanvasLayout(padding: 8, background: .green, shadow: true, scale: 0.75, turns: 3))
        return doc
    }
    let a = try document(255), b = try document(0)
    let first = try editorBytes(a.render()), second = try editorBytes(b.render())
    #expect(first == second)
    let smallA = try editorBytes(a.preview(maxDimension: 15))
    let smallB = try editorBytes(b.preview(maxDimension: 15))
    #expect(smallA == smallB)
    #expect(first.contains(0))
}

@MainActor @Test func editorThirtyStepsAndRedoInvalidation() throws {
    let source = try editorFixture(128, 96) { _, _ in [255, 255, 255, 255] }
    let doc = CanvasDocument(image: source)
    let types: [CanvasTool] = [.arrow, .rectangle, .ellipse, .pencil, .line, .number, .text, .highlight]
    for i in 0..<30 {
        let start = CGPoint(x: i + 2, y: 2 * i + 1)
        var layer = doc.makeLayer(types[i % types.count], at: start, to: CGPoint(x: 92, y: 60))
        if layer.tool == .text { layer.text = "Grüße\nSnapDeck" }
        if layer.tool == .arrow { layer.bend = CGPoint(x: 44, y: 75) }
        if layer.tool == .pencil { layer.trail = [CGPoint(x: 55, y: 5), CGPoint(x: 40, y: 90)] }
        doc.append(layer)
    }
    let expectedIDs = doc.scene.layers.map(\.id)
    let annotated = try editorBytes(doc.render())
    let original = try editorBytes(source)
    #expect(annotated != original)
    for count in (0..<30).reversed() {
        doc.undo()
        #expect(doc.scene.layers.count == count)
    }
    #expect(!doc.canUndo && doc.canRedo)
    let restored = try editorBytes(doc.render())
    #expect(restored == original)
    for _ in 0..<30 { doc.redo() }
    #expect(doc.scene.layers.map(\.id) == expectedIDs)
    let redone = try editorBytes(doc.render())
    #expect(redone == annotated)
    doc.undo()
    doc.redact(CGRect(x: 5, y: 15, width: 7, height: 12))
    #expect(!doc.canRedo && doc.hasRedactions)
    doc.undo()
    #expect(!doc.hasRedactions)
}

@Test func editorZoomAnchorAndShapeHitTests() {
    var viewport = CanvasViewport(zoom: 0.75, pan: CGPoint(x: -70, y: 30))
    let size = CGSize(width: 1234, height: 740)
    let bounds = CGRect(x: 0, y: 0, width: 800, height: 500)
    let anchor = CGPoint(x: 355, y: 147)
    let source = anchor.applying(viewport.matrix(for: size, in: bounds).inverted())
    viewport.magnify(by: 3, around: anchor, size: size, bounds: bounds)
    let final = source.applying(viewport.matrix(for: size, in: bounds))
    #expect(hypot(final.x - anchor.x, final.y - anchor.y) < 0.00001)
    let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 50, y: 50)
    #expect(a.canvasDistance(to: b) == 50)
    var layer = CanvasLayer(tool: .ellipse, a: a, b: b, weight: 2)
    #expect(layer.contains(CGPoint(x: 10, y: 35), tolerance: 1))
    #expect(!layer.contains(CGPoint(x: 30, y: 35), tolerance: 1))
    layer.filled = true
    #expect(layer.contains(CGPoint(x: 30, y: 35), tolerance: 1))
}

@Test func editorColorSampleAndMeanUseVisibleAlpha() throws {
    let source = try editorFixture(3, 1) { x, _ in
        switch x {
        case 0: [255, 0, 0, 255]
        case 1: [0, 0, 0, 0]
        default: [0, 0, 255, 255]
        }
    }
    let red = try CanvasSample.read(from: source, at: CGPoint(x: 0.99, y: 0))
    let mean = try CanvasSample.read(from: source, at: CGPoint(x: 1.5, y: 0), radius: 1)
    #expect(red.hex == "#FF0000")
    #expect(mean.hex == "#800080")
    #expect(mean.alpha == 170)
}

@MainActor @Test func editorExportRefusesUnfinishedRegionEdits() throws {
    let source = try editorFixture(8, 8) { _, _ in [255, 0, 0, 255] }
    let doc = CanvasDocument(image: source)
    let gesture = NSObject()
    defer { withExtendedLifetime(gesture) {} }
    doc.pendingRegion = gesture
    #expect(throws: CanvasError.pendingRegion) { try doc.render() }
    doc.redact(CGRect(x: 0, y: 0, width: 8, height: 8))
    doc.pendingRegion = nil
    let bytes = try editorBytes(doc.render())
    #expect(Array(bytes.prefix(4)) == [0, 0, 0, 255])
}

@MainActor @Test func editorEachToolLeavesIndependentRasterEvidence() throws {
    let source = try editorFixture(160, 112) { _, _ in [255, 255, 255, 255] }
    let baseline = try editorBytes(source)
    let tools: [CanvasTool] = [.arrow, .line, .rectangle, .ellipse, .pencil, .text, .highlight, .number]
    for tool in tools {
        let doc = CanvasDocument(image: source)
        var layer = doc.makeLayer(tool, at: CGPoint(x: 32, y: 30), to: CGPoint(x: 126, y: 90))
        if tool == .text { layer.text = "Abc" }
        if tool == .pencil { layer.trail = [CGPoint(x: 45, y: 80), CGPoint(x: 70, y: 20)] }
        doc.append(layer)
        let rendered = try editorBytes(doc.render())
        #expect(rendered != baseline, "Missing pixels for \(tool.rawValue)")
        #expect(rendered.prefix(4) == baseline.prefix(4))
        doc.undo()
        let reverted = try editorBytes(doc.render())
        #expect(reverted == baseline)
    }
}

@MainActor @Test func editorLayerChangesRespectSelectionAndMaskPriority() throws {
    let source = try editorFixture(100, 100) { _, _ in [50, 40, 30, 255] }
    let doc = CanvasDocument(image: source)
    doc.redact(CGRect(x: 30, y: 30, width: 40, height: 40))
    let white = try editorFixture(80, 80) { _, _ in [255, 255, 255, 255] }
    doc.addOverlay(white)
    #expect(doc.hit(CGPoint(x: 50, y: 50), tolerance: 2)?.tool == .redact)
    let overlay = try #require(doc.selected)
    #expect(overlay.bounds == CGRect(x: 20, y: 20, width: 60, height: 60))
    doc.replace(overlay.offset(dx: 4, dy: 8))
    #expect(doc.selected?.bounds.origin == CGPoint(x: 24, y: 28))
    doc.undo()
    #expect(doc.scene.layers.last?.bounds == overlay.bounds)
    let preview = try doc.preview(maxDimension: 50)
    #expect(preview.width == 50 && preview.height == 50)
    let sample = try CanvasSample.read(from: preview, at: CGPoint(x: 25, y: 25))
    #expect(sample == CanvasSample(red: 0, green: 0, blue: 0, alpha: 255))
}

@MainActor @Test func exactSizeIncludesPaddingAndRotation() throws {
    let source = try editorFixture(120,80) { _,_ in [100,120,255,255] }
    let doc = CanvasDocument(image: source)
    doc.setLayout(CanvasLayout(padding: 10,turns: 1))
    let selected = try doc.fitting(140, byWidth: true)
    doc.setLayout(selected)
    #expect(doc.outputSize == CGSize(width: 140,height: 200))
    let resized = try doc.render()
    #expect(resized.width == 140 && resized.height == 200)
    doc.undo()
    #expect(doc.outputSize == CGSize(width: 100,height: 140))
    doc.setLayout(try doc.fitting(80,byWidth: false))
    #expect(doc.outputSize == CGSize(width: 60,height: 80))
    #expect(throws: CanvasError.size) { try doc.fitting(20,byWidth: true) }
    #expect(throws: CanvasError.size) { try doc.fitting(32768,byWidth: false) }
    #expect(throws: CanvasError.size) { try doc.fitting(Int.max,byWidth: true) }
}
