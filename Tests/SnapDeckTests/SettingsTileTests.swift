import SwiftUI
import Testing
@testable import SnapDeck

@MainActor struct SettingsTileTests {
    // Test the same interaction shape and dimensions used by each button.
    // No window or global mouse events are needed.
    @Test func fullTileIncludesTransparentCornersAndLeavesGaps() {
        let size = SettingsNavigation.tile
        #expect(size == CGSize(width: 98,height: 52))
        #expect(SettingsNavigation.symbols.count == 6)
        let step = size.width + SettingsNavigation.spacing
        for index in 0..<6 {
            let frame = CGRect(x: CGFloat(index) * step,y: 0,width: 98,height: 52)
            let path = SettingsNavigation.hitShape.path(in: frame)
            for x in [frame.minX + 0.5,frame.midX,frame.maxX - 0.5] {
                for y in [0.5,26.0,51.5] {
                    #expect(path.contains(CGPoint(x: x,y: y)))
                }
            }
            #expect(!path.contains(CGPoint(x: frame.maxX + 1,y: 26)))
            #expect(!path.contains(CGPoint(x: frame.minX - 1,y: 26)))
        }
    }

    @Test func focusedTileKeysAndSelection() throws {
        var current = 0
        var calls = 0
        let header = SettingsNavigation(tab: Binding(get: { current },set: { current = $0 })) { calls += 1 }
        for i in 0..<6 {
            let next = try #require(SettingsNavigation.destination(from: i,key: .rightArrow,modifiers: []))
            #expect(next == (i + 1) % 6)
            #expect(SettingsNavigation.destination(from: next,key: .leftArrow,modifiers: []) == i)
            #expect(SettingsNavigation.destination(from: i,key: .return,modifiers: []) == i)
            #expect(SettingsNavigation.destination(from: i,key: .leftArrow,modifiers: [.control,.option]) == nil)
            #expect(SettingsNavigation.destination(from: i,key: .space,modifiers: []) == nil)
            header.select(next)
            #expect(current == next)
            #expect(calls == i + 1)
        }
        header.select(-1)
        header.select(6)
        #expect(current == 0 && calls == 6)
    }

    @Test func everySelectedTileRendersAtItsAssignedPosition() throws {
        for selected in 0..<6 {
            let header = SettingsNavigation(tab: .constant(selected)) {}
                .frame(width: 603,height: 100,alignment: .bottom)
                .background(Color.white)
                .environment(\.colorScheme,.light)
            let renderer = ImageRenderer(content: header)
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == 603 && image.height == 100)
            // Sample empty padding to the left of the icon at each position.
            for index in 0..<6 {
                let point = CGPoint(x: 101 * index + 7,y: 58)
                let hex = try #require(CaptureGeometry.hex(at: point,in: image))
                #expect((hex == "#FFCB1F") == (index == selected))
            }
        }
    }
}
