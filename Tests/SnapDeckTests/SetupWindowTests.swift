import SwiftUI
import Testing
@testable import SnapDeck

@MainActor struct SetupWindowTests {
    // All screen rectangles are injected. The window is never ordered on screen.
    @Test func repeatedResizeZoomAndDisplayChanges() throws {
        _ = NSApplication.shared
        let areas = [
            CGRect(x: 0, y: 62, width: 1280, height: 720 - 86),
            CGRect(x: -1440, y: 30, width: 1440, height: 900 - 68),
            CGRect(x: 64, y: 0, width: 1024 - 64, height: 640 - 38),
            CGRect(x: 0, y: 72, width: 1024, height: 662 - 110),
            CGRect(x: 0, y: 0, width: 1470, height: 956 - 38),
            CGRect(x: -700, y: -290, width: 600, height: 360)
        ]
        var area = areas[0]
        var allowed = false
        let access = ScreenAccess(read: { allowed }, request: {}, open: { false })
        let setup = OnboardingView(access: access, icon: Image(systemName: "app"), close: {})
        let window = SetupWindow(view: setup, visible: { _ in area })
        defer { window.close() }
        let host = try #require(window.contentView)
        for (index, screen) in areas.enumerated() {
            area = screen
            if index == 1 { access.requestIfNeeded() }
            if index == 2 { access.openSettings() }
            if index == 3 { allowed = true; access.refresh() }
            if index == 5 { allowed = false; access.refresh() }
            NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
            let expected = SetupWindow.placement(in: area, previous: window.frame)
            for cycle in 0..<24 {
                if cycle.isMultiple(of: 3) {
                    var oversized = expected
                    oversized.origin.y = expected.maxY - 3765
                    oversized.size.height = 3765
                    window.setFrame(oversized, display: false)
                }
                window.zoom(nil)
                host.invalidateIntrinsicContentSize()
                window.layoutIfNeeded()
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
                #expect(!window.isVisible)
                #expect(area.contains(window.frame))
                #expect(window.frame == expected)
                #expect(host.bounds.size == expected.size)
                #expect(window.contentMinSize.height <= expected.height)
            }
        }
    }

    @Test func primaryActionStaysAtBottom() throws {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer {
            defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain)
        }
        for language in ["de", "en"] {
            var args = original
            args["language"] = language
            defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            defaults.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
            for step in ScreenAccess.Step.allCases {
                let access = ScreenAccess(read: { step == .ready }, request: {}, open: { false })
                access.refresh()
                if step == .settings || step == .manual { access.requestIfNeeded() }
                if step == .manual { access.openSettings() }
                #expect(access.step == step)
                for scheme in [ColorScheme.light, .dark] {
                    for height in [454, 336] {
                        let view = OnboardingView(access: access, icon: Image(systemName: "app"), close: {})
                            .environment(\.colorScheme, scheme)
                            .frame(width: 540, height: CGFloat(height))
                        let bitmap = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: view).cgImage))
                        // Sample the lower-right action, independent of its localized label.
                        let yellow = (350..<520).filter { x in
                            guard let c = bitmap.colorAt(x: x, y: height - 34)?.usingColorSpace(.sRGB) else { return false }
                            return c.redComponent > 0.9 && c.greenComponent > 0.65 && c.blueComponent < 0.3
                        }
                        #expect(yellow.count > 30)
                    }
                }
            }
        }
    }
}
