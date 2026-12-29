import CoreGraphics
import Foundation
import Testing
@testable import SnapDeck

@MainActor
@Suite(.serialized)
struct CanvasSafetyTests {
    private func fixture(_ w: Int = 40, _ h: Int = 24) throws -> CGImage {
        let bytes = Data((0..<(w * h)).flatMap { _ in [UInt8(255), 0, 0, 255] })
        let source = try #require(CGDataProvider(data: bytes as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func rgba(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
        let data = try #require(image.dataProvider?.data) as Data
        let offset = image.bytesPerRow * y + x * 4
        return Array(data[offset..<(offset + 4)])
    }

    @Test func commitsExposeExactlyTheNewPixelsImmediately() throws {
        let doc = CanvasDocument(image: try fixture())
        var seen = [[UInt8]]()
        var revisions = [UInt64]()
        doc.onCommit = { [weak doc] in
            guard let doc else { return }
            revisions.append(doc.revision)
            if let bytes = try? rgba(doc.preview(maxDimension: 128), 3, 5) { seen.append(bytes) }
        }
        let gesture = NSObject()
        doc.pendingRegion = gesture
        withExtendedLifetime(gesture) {
            #expect(throws: CanvasError.pendingRegion) { try doc.preview(maxDimension: 128) }
            doc.redact(CGRect(x: 3.8, y: 5.2, width: 0.1, height: 0.7))
        }
        #expect(doc.pendingRegion == nil)
        #expect(seen == [[0, 0, 0, 255]])
        doc.undo()
        doc.undo()
        doc.redo()
        doc.redo()
        #expect(revisions == [1, 2, 3])
        #expect(seen == [[0, 0, 0, 255], [255, 0, 0, 255], [0, 0, 0, 255]])
    }

    @Test func sharedOverlayBudgetSurvivesHistoryAndDropsDiscardedRedo() throws {
        let base = try fixture()
        let doc = CanvasDocument(image: base)
        let a = try fixture(10, 10), b = try fixture(6, 8)
        #expect(doc.addOverlay(a, budget: 400))
        #expect(doc.overlayBytes == 400)
        doc.duplicate()
        #expect(doc.overlayBytes == 400)
        doc.undo()
        doc.undo()
        #expect(doc.canRedo && doc.overlayBytes == 400)
        #expect(!doc.addOverlay(b, budget: 191))
        #expect(doc.canRedo && doc.overlayBytes == 400)
        #expect(doc.addOverlay(b, budget: 192))
        #expect(!doc.canRedo && doc.overlayBytes == 192)
        doc.removeSelection()
        #expect(doc.overlayBytes == 192)
        for i in 0..<100 { doc.setLayout(CanvasLayout(padding: i.isMultiple(of: 2) ? 1 : 0)) }
        #expect(doc.overlayBytes == 0)
        #expect(doc.addOverlay(base, budget: 0))
        #expect(doc.overlayBytes == 0)
        doc.setEffects(CanvasEffects(contrast: 125))
        #expect(doc.effectBytes == 40 * 24 * 4)
        doc.undo()
        #expect(doc.effectBytes == 0)
    }

    @Test func exactMaskHitConstrainedMotionAndRotatedArrowKeys() throws {
        let doc = CanvasDocument(image: try fixture())
        let box = CGRect(x: 10, y: 5, width: 4, height: 5)
        doc.redact(box)
        let maskID = try #require(doc.scene.layers.first?.id)
        var fill = doc.makeLayer(.rectangle, at: .zero, to: CGPoint(x: 40, y: 24))
        fill.filled = true
        doc.append(fill)
        #expect(doc.hit(CGPoint(x: 11, y: 6), tolerance: 9)?.id == maskID)
        #expect(doc.hit(CGPoint(x: 9.75, y: 6), tolerance: 9)?.id == fill.id)
        doc.cycleSelection(backwards: false)
        #expect(doc.selectedID == fill.id)
        doc.cycleSelection(backwards: false)
        #expect(doc.selectedID == maskID)
        doc.setLayout(CanvasLayout(turns: 1))
        doc.nudge(dx: 1, dy: 0)
        #expect(doc.selected?.bounds == box.offsetBy(dx: 0, dy: -1))
        doc.nudge(dx: 99, dy: 0)
        #expect(doc.selected?.bounds == box.offsetBy(dx: 0, dy: -5))
        let revision = doc.revision
        doc.nudge(dx: 1, dy: 0)
        #expect(doc.revision == revision)
        let result = try doc.render()
        for row in 10..<14 {
            for x in 19..<24 {
                #expect(try rgba(result, x, row) == [0, 0, 0, 255])
            }
        }
    }

    @Test func measurementUsesOutputAxesWithSourceOption() throws {
        let doc = CanvasDocument(image: try fixture())
        doc.setLayout(CanvasLayout(padding: 3, scale: 2, turns: 1))
        doc.measure(from: CGPoint(x: 2, y: 1), to: CGPoint(x: 5, y: 5))
        let output = try #require(doc.measurement)
        #expect(output.dx == -8 && output.dy == 6 && output.distance == 10)
        #expect(abs(output.degrees - 143.130102) < 0.0001)
        doc.measureSource = true
        let source = try #require(doc.measurement)
        #expect(source.dx == 3 && source.dy == 4 && source.distance == 5)
        doc.measure(from: .zero, to: CGPoint(x: 3.25, y: 0.25))
        #expect(doc.measurement?.distance == 3)
        doc.snapToPixels = false
        #expect(doc.measurement?.dx == 3.25 && doc.measurement?.dy == 0.25)
        let sampled = try CanvasSample.region(in: CGSize(width: 7, height: 4), at: CGPoint(x: 6.99, y: 0.2), radius: 2)
        #expect(sampled == CGRect(x: 4, y: 0, width: 3, height: 3))
        #expect(throws: CanvasError.size) {
            try CanvasSample.region(in: CGSize(width: 7, height: 4), at: CGPoint(x: 7, y: 0), radius: 2)
        }
    }

    @Test func gradientPreservesMaskAcrossUndoAndInvalidDimensions() throws {
        let doc = CanvasDocument(image: try fixture())
        doc.redact(CGRect(x: 0, y: 0, width: 40, height: 24))
        doc.setLayout(CanvasLayout(padding: 12, gradient: .dawn))
        let first = try doc.render()
        #expect(first.width == 64 && first.height == 48)
        let top = try rgba(first, 0, 0), bottom = try rgba(first, 63, 47)
        #expect(top[1] > 220 && bottom[1] < 100 && top[3] == 255 && bottom[3] == 255)
        #expect(try rgba(first, 12, 12) == [0, 0, 0, 255])
        #expect(try rgba(first, 51, 35) == [0, 0, 0, 255])
        doc.undo()
        #expect(doc.outputSize == CGSize(width: 40, height: 24))
        doc.setLayout(CanvasLayout(scale: .nan))
        doc.setLayout(CanvasLayout(padding: -1))
        #expect(doc.canRedo)
        doc.redo()
        #expect(try rgba(doc.render(), 63, 47) == bottom)
    }

    @Test func historyAndPathBounds() throws {
        let doc = CanvasDocument(image: try fixture())
        var path = doc.makeLayer(.pencil, at: .zero, to: CGPoint(x: 2, y: 2))
        path.trail = Array(repeating: .zero, count: 32_769)
        #expect(!doc.append(path))
        var label = doc.makeLayer(.text, at: .zero, to: .zero)
        label.text = "A" + String(repeating: "\u{0301}", count: 9_000)
        #expect(!doc.append(label))
        #expect(!doc.canUndo && doc.revision == 0)
        for i in 0..<120 { doc.setEffects(CanvasEffects(contrast: 50 + i)) }
        for _ in 0..<101 { doc.undo() }
        #expect(!doc.canUndo && doc.scene.effects.contrast == 69)
        for _ in 0..<101 { doc.redo() }
        #expect(!doc.canRedo && doc.scene.effects.contrast == 169)
    }

    @Test func zoomInvalidValuesAndTinyFitRemainAnchored() {
        var viewport = CanvasViewport()
        let size = CGSize(width: 32_000, height: 40)
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 200)
        let anchor = CGPoint(x: 150, y: 100)
        let source = anchor.applying(viewport.matrix(for: size, in: bounds).inverted())
        for multiplier: CGFloat in [2, 2, 0.25, .nan, 0, .infinity, -1] {
            viewport.magnify(by: multiplier, around: anchor, size: size, bounds: bounds)
            let mapped = source.applying(viewport.matrix(for: size, in: bounds))
            #expect(abs(mapped.x - anchor.x) < 0.001 && abs(mapped.y - anchor.y) < 0.001)
        }
        #expect(viewport.zoom == 0.01)
    }
}
