import AppKit
import SwiftUI
import Testing
@testable import SnapDeck

@MainActor
@Suite("Editor • pending crop frame")
struct CropFrameTests {
    private func image(secret: UInt8 = 100) throws -> CGImage {
        var bytes = [UInt8]()
        for y in 0..<180 {
            for x in 0..<240 {
                let hidden = (38..<50).contains(x) && (32..<45).contains(y)
                let outside = !(30..<100).contains(x) || !(25..<80).contains(y)
                bytes.append(contentsOf: [hidden || outside ? secret : 55, 75, 120, 255])
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGImage(width: 240, height: 180, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: 960, space: space,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func croppedFrame() throws -> CropFrame {
        var frame = CropFrame(scene: CanvasScene(try image()))
        frame.setPixels(CGRect(x: 40, y: 40, width: 120, height: 90))
        return frame
    }

    @Test func allEightHandlesAndInterior() throws {
        let frame = try croppedFrame()
        let fixtures: [(CropFrame.Part, CGPoint, CGRect)] = [
            (.topLeft, CGPoint(x: 40, y: 40), CGRect(x: 47, y: 51, width: 113, height: 79)),
            (.top, CGPoint(x: 100, y: 40), CGRect(x: 40, y: 51, width: 120, height: 79)),
            (.topRight, CGPoint(x: 160, y: 40), CGRect(x: 40, y: 51, width: 127, height: 79)),
            (.right, CGPoint(x: 160, y: 85), CGRect(x: 40, y: 40, width: 127, height: 90)),
            (.bottomRight, CGPoint(x: 160, y: 130), CGRect(x: 40, y: 40, width: 127, height: 101)),
            (.bottom, CGPoint(x: 100, y: 130), CGRect(x: 40, y: 40, width: 120, height: 101)),
            (.bottomLeft, CGPoint(x: 40, y: 130), CGRect(x: 47, y: 40, width: 113, height: 101)),
            (.left, CGPoint(x: 40, y: 85), CGRect(x: 47, y: 40, width: 113, height: 90)),
            (.move, CGPoint(x: 100, y: 85), CGRect(x: 47, y: 51, width: 120, height: 90))
        ]
        for (part, origin, expected) in fixtures {
            let drag = try #require(CropFrame.Drag(frame: frame, point: origin, matrix: .identity))
            #expect(drag.part == part)
            let result = drag.updated(to: CGPoint(x: origin.x + 7, y: origin.y + 11))
            #expect(result.sourceRect == expected)
        }
    }

    @Test func clampMinimumAndNoAccumulatedRounding() throws {
        let frame = try croppedFrame()
        let corner = try #require(CropFrame.Drag(frame: frame, point: CGPoint(x: 40, y: 40), matrix: .identity))
        let tiny = corner.updated(to: CGPoint(x: 500, y: 800))
        #expect(tiny.pixels == CGRect(x: 159, y: 129, width: 1, height: 1))
        let upper = corner.updated(to: CGPoint(x: -10, y: -50))
        #expect(upper.pixels == CGRect(x: 0, y: 0, width: 160, height: 130))
        let move = try #require(CropFrame.Drag(frame: frame, point: CGPoint(x: 100, y: 80), matrix: .identity))
        #expect(move.updated(to: CGPoint(x: 900, y: 900)).pixels == CGRect(x: 120, y: 90, width: 120, height: 90))
        #expect(move.updated(to: CGPoint(x: -20, y: -50)).pixels == CGRect(x: 0, y: 0, width: 120, height: 90))
        #expect(move.updated(to: CGPoint(x: 100.2, y: 79.8)).pixels == frame.pixels)
        let ratio = corner.updated(to: CGPoint(x: 80, y: 55), constrained: true)
        #expect(ratio.pixels == CGRect(x: 80, y: 70, width: 80, height: 60))
    }

    @Test func preciseFieldsRejectInvalidBounds() throws {
        let frame = try croppedFrame()
        let pixel = frame.preciseRect(x: "239", y: "179", width: "1", height: "1")
        #expect(pixel == CGRect(x: 239, y: 179, width: 1, height: 1))
        for bad in ["-1", "0", "181", "4.5", "x", "", String(Int.max), "999999999999999999999999"] {
            #expect(frame.preciseRect(x: "0", y: "0", width: "1", height: bad) == nil)
        }
        #expect(frame.preciseRect(x: "-1", y: "0", width: "5", height: "5") == nil)
        #expect(frame.preciseRect(x: "239", y: "0", width: "2", height: "5") == nil)
    }

    @Test func unaffectedByZoomRotationAndPadding() throws {
        let doc = CanvasDocument(image: try image())
        doc.crop(CGRect(x: 10, y: 20, width: 180, height: 120))
        doc.setLayout(CanvasLayout(padding: 7, background: .white, shadow: true, scale: 0.63, turns: 1))
        doc.choose(.crop)
        doc.setCropPixels(CGRect(x: 20, y: 30, width: 50, height: 80))
        let frame = try #require(doc.cropFrame)
        #expect(frame.sourceRect == CGRect(x: 40, y: 70, width: 80, height: 50))
        for zoom: CGFloat in [0.5, 1, 2, 8, 24] {
            let view = CanvasViewport(zoom: zoom, pan: CGPoint(x: 10.25, y: -55.5))
            let viewport = view.matrix(for: doc.outputSize, in: CGRect(x: 0, y: 0, width: 710, height: 455))
            let transform = doc.scene.transform.concatenating(viewport)
            let box = frame.sourceRect.applying(transform)
            let drag = try #require(CropFrame.Drag(frame: frame, point: box.origin, matrix: transform))
            #expect(drag.part == .topLeft)
            let end = CGPoint(x: box.minX + 5 * zoom * 76 / 120, y: box.minY + 9 * zoom * 113 / 180)
            let result = drag.updated(to: end)
            #expect(result.pixels == CGRect(x: 25, y: 39, width: 45, height: 71))
            #expect(result.sourceRect == CGRect(x: 49, y: 70, width: 71, height: 45))
        }
    }

    @Test func draftGuardsAllExportsAndCancelPreservesRedo() throws {
        let doc = CanvasDocument(image: try image())
        doc.redact(CGRect(x: 40, y: 40, width: 30, height: 20))
        doc.undo()
        let revision = doc.revision
        doc.choose(.crop)
        #expect(doc.cropFrame?.sourceRect == doc.scene.crop)
        doc.updateCrop(CGRect(x: 10.9, y: 8.5, width: 108.3, height: 13.3))
        #expect(doc.cropFrame?.sourceRect == CGRect(x: 10, y: 8, width: 110, height: 14))
        #expect(doc.pendingRegion != nil)
        #expect(throws: CanvasError.pendingRegion) { try doc.render() }
        #expect(throws: CanvasError.pendingRegion) { try doc.preview(maxDimension: 64) }
        doc.cancelCrop()
        #expect(doc.pendingRegion == nil && doc.cropFrame == nil)
        #expect(doc.revision == revision && doc.canRedo && !doc.canUndo)
        doc.choose(.crop)
        doc.applyCrop()
        #expect(doc.revision == revision && doc.canRedo)
        doc.redo()
        #expect(doc.hasRedactions)
    }

    @Test func cropKeepsMaskedLayersAndOutputLayout() throws {
        func prepared(_ value: UInt8) throws -> CanvasDocument {
            let doc = CanvasDocument(image: try image(secret: value))
            doc.redact(CGRect(x: 38, y: 32, width: 12, height: 13))
            var rect = doc.makeLayer(.rectangle, at: CGPoint(x: 70, y: 50), to: CGPoint(x: 90, y: 70))
            rect.filled = true
            doc.append(rect)
            doc.setLayout(CanvasLayout(padding: 6, background: .white, scale: 0.5, turns: 1))
            doc.choose(.crop)
            doc.updateCrop(CGRect(x: 30, y: 25, width: 70, height: 55))
            #expect(doc.proposedCropSize == CGSize(width: 40, height: 47))
            doc.applyCrop()
            return doc
        }
        let a = try prepared(0), b = try prepared(255)
        let output = try a.render()
        #expect(output.width == 40 && output.height == 47)
        let bytes = try #require(output.dataProvider?.data)
        let other = try b.render()
        let comparison = try #require(other.dataProvider?.data)
        #expect((bytes as Data) == (comparison as Data))
        let hidden = try CanvasSample.read(from: output, at: CGPoint(x: 27, y: 13))
        let shape = try CanvasSample.read(from: output, at: CGPoint(x: 16, y: 31))
        let border = try CanvasSample.read(from: output, at: CGPoint(x: 3, y: 3))
        #expect(hidden.hex == "#000000" && hidden.alpha == 255)
        #expect(shape.hex == "#F74227")
        #expect(border.hex == "#FFFFFF")
        a.undo()
        #expect(a.scene.crop == CGRect(x: 0, y: 0, width: 240, height: 180))
        #expect(a.hasRedactions && a.scene.layers.count == 2)
        a.redo()
        let again = try a.render()
        let redone = try #require(again.dataProvider?.data)
        #expect((bytes as Data) == (redone as Data))
    }

    @Test func detachedSurfaceConfirmsOnlyOnReturn() throws {
        let doc = CanvasDocument(image: try image())
        doc.choose(.crop)
        let bridge = CanvasBridge(document: doc, viewport: .constant(CanvasViewport(zoom: 1)), editing: .constant(nil))
        let surface = CanvasSurface(bridge)
        surface.frame = CGRect(x: 0, y: 0, width: 240, height: 180)
        #expect(surface.window == nil)
        func mouse(_ type: NSEvent.EventType, _ x: Int, _ y: Int) throws -> NSEvent {
            // Input points are measured in the flipped editor. NSEvent expects
            // window coordinates with the origin at the lower left.
            let windowPoint = surface.convert(CGPoint(x: x, y: y), to: nil)
            return try #require(NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: [],
                                            timestamp: 0, windowNumber: 0, context: nil,
                                            eventNumber: 1, clickCount: 1, pressure: 1))
        }
        func key(_ code: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                          isARepeat: false, keyCode: code))
        }
        surface.mouseDown(with: try mouse(.leftMouseDown, 25, 30))
        surface.mouseUp(with: try mouse(.leftMouseUp, 145, 130))
        #expect(doc.cropFrame?.pixels == CGRect(x: 25, y: 30, width: 120, height: 100))
        surface.mouseDown(with: try mouse(.leftMouseDown, 145, 80))
        for i in 1...40 { surface.mouseDragged(with: try mouse(.leftMouseDragged, 145 + i, 80)) }
        surface.mouseUp(with: try mouse(.leftMouseUp, 185, 80))
        surface.keyDown(with: try key(124))
        #expect(doc.cropFrame?.pixels == CGRect(x: 26, y: 30, width: 160, height: 100))
        #expect(!doc.canUndo && doc.revision == 0 && doc.pendingRegion != nil)
        surface.keyDown(with: try key(36))
        #expect(doc.revision == 1 && doc.cropFrame == nil && doc.pendingRegion == nil)
        #expect(doc.scene.crop == CGRect(x: 26, y: 30, width: 160, height: 100))
        doc.choose(.crop)
        surface.sync(bridge)
        surface.mouseDown(with: try mouse(.leftMouseDown, 40, 40))
        surface.mouseDragged(with: try mouse(.leftMouseDragged, 105, 90))
        surface.keyDown(with: try key(53))
        surface.mouseUp(with: try mouse(.leftMouseUp, 105, 90))
        #expect(doc.cropFrame == nil && doc.revision == 1)
        doc.undo()
        #expect(!doc.canUndo && doc.canRedo && doc.outputSize == CGSize(width: 240, height: 180))
        doc.redo()
        #expect(doc.outputSize == CGSize(width: 160, height: 100))
    }
}
