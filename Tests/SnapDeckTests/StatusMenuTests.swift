import SwiftUI
import Testing
@testable import SnapDeck

@MainActor struct StatusMenuTests {
    @Test func openingAndTogglingNeverSelectAnAction() {
        func route(_ shown: Bool = false, secondary: Bool = false, capturing: Bool = false,
                   scrolling: Bool = false, suspended: Bool = false, modal: Bool = false) -> StatusPresentation {
            StatusPresentation.route(shown: shown,secondary: secondary,capturing: capturing,
                                     scrolling: scrolling,suspended: suspended,modal: modal)
        }
        #expect(route() == .popover)
        #expect(route(true) == .dismiss)
        #expect(route(secondary: true) == .systemMenu)
        #expect(route(capturing: true) == .systemMenu)
        #expect(route(scrolling: true) == .systemMenu)
        #expect(route(true,secondary: true,suspended: true) == .dismiss)
        #expect(route(modal: true) == .dismiss)
    }

    @Test func selectionClosesFirstAndRoutesExactlyOnce() {
        let expected: [StatusChoice:Int] = [.area:0,.window:1,.screen:2,.scroll:3,.text:4,.measure:5,.color:6,
                                            .deck:7,.library:8,.settings:11,.quit:12]
        #expect(CaptureMode.allCases == [.region,.window,.display,.scroll,.text,.measure,.color])
        for choice in StatusChoice.allCases {
            for allowed in [true,false] {
                var events: [Int] = []
                choice.invoke(close: { events.append(-1) },allowed: { allowed },
                              action: { events.append($0) },extras: { events.append(-2) })
                #expect(events == (allowed ? [-1,expected[choice] ?? -2] : [-1]))
            }
            #expect(NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil) != nil)
        }
    }

    @Test func realShortcutChangesConflictsAndHeldKeys() {
        let keys = Hotkeys()
        #expect(StatusChoice.area.shortcut(keys) == nil)
        keys.keys = Hotkeys.defaults.map { KeyChord(code: $0,mods: 2560) }
        #expect(StatusChoice.area.shortcut(keys) == "⌥⇧ 1")
        keys.keys[0] = KeyChord(code: 6,mods: 4352,character: "Y")
        #expect(StatusChoice.area.shortcut(keys) == "⌃⌘ Y")
        keys.keys[1] = keys.keys[0]
        keys.conflicts = Hotkeys.rejected(keys.keys)
        #expect(StatusChoice.window.shortcut(keys) == nil)
        keys.keys[3] = nil
        #expect(StatusChoice.scroll.shortcut(keys) == nil)
        #expect(StatusChoice.settings.shortcut(keys) == nil)
        var calls: [Int] = []
        keys.onPress = { calls.append($0) }
        keys.receive(0,pressed: true)
        keys.receive(0,pressed: true)
        keys.receive(0,pressed: false)
        keys.receive(0,pressed: true)
        #expect(calls == [0,0])
    }

    @Test func arrowsReachEveryControlWithoutActivatingIt() {
        var seen = Set<StatusChoice>()
        var choice = StatusChoice.more
        for _ in StatusChoice.rows {
            seen.insert(choice)
            seen.insert(choice.moved(.right))
            choice = choice.moved(.down)
        }
        #expect(seen == Set(StatusChoice.allCases))
        #expect(StatusChoice.window.moved(.down) == .scroll)
        #expect(StatusChoice.scroll.moved(.up) == .window)
        #expect(StatusChoice.quit.moved(.left) == .settings)
    }

    @Test func secondaryMenuPreservesCommandsAndDisplayTargets() throws {
        let owner = Coordinator()
        let menu = NSMenu()
        let targets = [1,2].map { DisplayTarget(id: UInt32($0),frame: .zero,scale: 2,name: "Sample",rotation: 0) }
        owner.showingExtras = true
        owner.populateStatusMenu(menu,targets: targets)
        #expect(menu.items.map(\.tag).filter { $0 != 0 } == [101,13,10,19])
        let submenu = try #require(menu.item(withTag: 101)?.submenu)
        let choices = submenu.items.compactMap { $0.representedObject as? DisplayCommand }
        #expect(choices.count == 14)
        for target in targets {
            #expect(choices.filter { $0.target == target }.map(\.mode) == CaptureMode.allCases)
        }
        owner.showingExtras = false
        owner.capturing = true
        owner.populateStatusMenu(menu,targets: [])
        #expect(menu.items.first?.tag == 18)
        #expect(menu.items.filter { $0.action != nil }.map(\.tag) == [18,0,1,2,3,4,5,6,13,10,19,7,8,11,12])
        #expect(owner.store.deck.isEmpty && owner.delayed == nil)
    }
}
