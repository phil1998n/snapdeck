import SwiftUI
import Testing
@testable import SnapDeck

// Check the shell alone, independently of wallpaper, screenshots and system settings.
@MainActor @Test func deckGlassKeepsCornersClearAndRespectsTransparency() throws {
    func sample(_ scheme: ColorScheme, reduced: Bool = false, strong: Bool = false) throws -> NSColor {
        let surface = DeckGlass(radius: 20, live: false, reduceTransparency: reduced, strong: strong)
            .frame(width: 100, height: 80)
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: surface)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let pixels = NSBitmapImageRep(cgImage: image)
        let corner = try #require(pixels.colorAt(x: 0, y: 0))
        #expect(corner.alphaComponent == 0)
        return try #require(pixels.colorAt(x: 50, y: 40)?.usingColorSpace(.sRGB))
    }

    let light = try sample(.light)
    let dark = try sample(.dark)
    #expect(light.redComponent > 0.9)
    #expect(dark.redComponent < 0.3)
    #expect(dark.alphaComponent > 0 && dark.alphaComponent < 1)
    let stronger = try sample(.dark, strong: true)
    #expect(stronger.alphaComponent > dark.alphaComponent)
    for scheme in [ColorScheme.light, .dark] {
        let opaque = try sample(scheme, reduced: true)
        #expect(opaque.alphaComponent == 1)
    }
}
