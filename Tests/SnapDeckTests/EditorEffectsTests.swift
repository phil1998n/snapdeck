import CoreGraphics
import Foundation
import Testing
@testable import SnapDeck

private func effectsFixture(_ pixels: [UInt8], width: Int) throws -> CGImage {
    let source = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let color = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let format = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    return try #require(CGImage(width: width, height: pixels.count / (4 * width), bitsPerComponent: 8,
                               bitsPerPixel: 32, bytesPerRow: width * 4, space: color, bitmapInfo: format,
                               provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
}

private func effectsBytes(_ image: CGImage) throws -> [UInt8] {
    let data = try #require(image.dataProvider?.data)
    return Array(data as Data)
}

@MainActor @Test func editorAdjustmentsAreReversibleAndKeepAlpha() throws {
    let rgba: [UInt8] = [32, 96, 192, 255, 0, 0, 0, 0, 64, 64, 64, 128]
    let doc = CanvasDocument(image: try effectsFixture(rgba, width: 3))
    doc.setEffects(CanvasEffects())
    #expect(!doc.canUndo)
    doc.setEffects(CanvasEffects(brightness: 20))
    let brighter = try effectsBytes(doc.render())
    #expect(Array(brighter.prefix(8)) == [83, 147, 243, 255, 0, 0, 0, 0])
    #expect(brighter[11] == 128 && abs(Int(brighter[8]) - 90) <= 1)
    doc.setEffects(CanvasEffects(contrast: 200))
    let contrasted = try effectsBytes(doc.render())
    #expect(contrasted[0] == 0 && contrasted[2] == 255)
    #expect(abs(Int(contrasted[1]) - 65) <= 1)
    doc.undo()
    let previous = try effectsBytes(doc.render())
    #expect(previous == brighter)
    doc.undo()
    let original = try effectsBytes(doc.render())
    #expect(original == rgba)
    doc.redo()
    let redone = try effectsBytes(doc.preview(maxDimension: 64))
    #expect(redone == brighter)
}

@MainActor @Test func editorGrayscaleUsesSRGBPrimariesAndExcludesAnnotations() throws {
    let source = try effectsFixture([255,0,0,255, 0,255,0,255, 0,0,255,255], width: 3)
    let doc = CanvasDocument(image: source)
    doc.setEffects(CanvasEffects(grayscale: true))
    let mono = try effectsBytes(doc.render())
    #expect(mono == [54,54,54,255, 182,182,182,255, 18,18,18,255])
    let overlay = try effectsFixture([17, 45, 98, 255], width: 1)
    doc.append(CanvasLayer(tool: .select, a: .zero, b: CGPoint(x: 1, y: 1), overlay: overlay))
    let composite = try effectsBytes(doc.render())
    #expect(Array(composite.prefix(4)) == [17, 45, 98, 255])
    #expect(composite.dropFirst(4) == mono.dropFirst(4))
}

@MainActor @Test func editorAdjustedMasksNeverSpreadSecrets() throws {
    // All pixels are identical except for the masked square. Compare every
    // output byte across two high-contrast variants at multiple scales.
    func document(_ secret: UInt8) throws -> CanvasDocument {
        var bytes = [UInt8]()
        for y in 0..<24 {
            for x in 0..<32 {
                let value: UInt8 = (7..<19).contains(x) && (4..<16).contains(y) ? secret : 75
                bytes += [value, value, value, 255]
            }
        }
        let doc = CanvasDocument(image: try effectsFixture(bytes, width: 32))
        doc.setEffects(CanvasEffects(brightness: 10, contrast: 125, grayscale: true))
        doc.redact(CGRect(x: 7, y: 4, width: 12, height: 12))
        doc.crop(CGRect(x: 2, y: 1, width: 29, height: 22))
        doc.setLayout(CanvasLayout(scale: 0.75, turns: 1))
        return doc
    }
    let light = try document(255), dark = try document(0)
    let a = try effectsBytes(light.render()), b = try effectsBytes(dark.render())
    #expect(a == b)
    for limit in [9, 15, 64] {
        let c = try effectsBytes(light.preview(maxDimension: limit))
        let d = try effectsBytes(dark.preview(maxDimension: limit))
        #expect(c == d)
        if limit == 64 { #expect(c == a) }
    }
    let mask = try CanvasSample.read(from: light.render(), at: CGPoint(x: 9, y: 8))
    #expect(mask == CanvasSample(red: 0, green: 0, blue: 0, alpha: 255))
}
