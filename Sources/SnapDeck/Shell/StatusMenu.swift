import SwiftUI

/// The values are the same tags used by the AppKit menus and Carbon commands.
enum StatusChoice: Int, CaseIterable {
    case area = 0, window, screen, scroll, text, measure, color, deck, library
    case settings = 11, quit = 12, more = 23

    static let rows: [[Self]] = [
        [.more], [.area,.window], [.screen,.scroll], [.text], [.measure], [.color],
        [.deck], [.library], [.settings,.quit]
    ]

    var title: String {
        switch self {
        case .area, .window, .screen: CaptureMode.allCases[rawValue].label
        case .scroll: tr("Scrollaufnahme","Scroll Capture")
        case .text, .measure, .color: CaptureMode.allCases[rawValue].command
        case .deck: tr("Deck auffächern","Expand Deck")
        case .library: tr("Bibliothek öffnen","Open Library")
        case .settings: tr("Einstellungen","Settings")
        case .quit: tr("Beenden","Quit")
        case .more: tr("Mehr","More")
        }
    }

    var symbol: String {
        switch self {
        case .scroll: "arrow.up.and.down.text.horizontal"
        case .deck: "square.stack.3d.up"
        case .library: "square.grid.2x2"
        case .settings: "gearshape"
        case .quit: "power"
        case .more: "chevron.down"
        default: CaptureMode.allCases[rawValue].symbol
        }
    }

    @MainActor func shortcut(_ keys: Hotkeys) -> String? {
        guard rawValue <= 8, keys.keys.indices.contains(rawValue),
              !keys.conflicts.contains(rawValue), let key = keys.keys[rawValue], key.valid else { return nil }
        return key.label
    }

    @MainActor func invoke(close: () -> Void, allowed: () -> Bool, action: (Int) -> Void, extras: () -> Void) {
        close()
        guard allowed() else { return }
        if self == .more { extras() } else { action(rawValue) }
    }

    func moved(_ direction: MoveCommandDirection) -> Self {
        guard let y = Self.rows.firstIndex(where: { $0.contains(self) }),
              let x = Self.rows[y].firstIndex(of: self) else { return self }
        switch direction {
        case .left: return Self.rows[y].first ?? self
        case .right: return Self.rows[y].last ?? self
        case .up, .down:
            let row = Self.rows[(y + (direction == .down ? 1 : -1) + Self.rows.count) % Self.rows.count]
            return row[min(x, row.count - 1)]
        default: return self
        }
    }
}

enum StatusPresentation {
    case dismiss, systemMenu, popover
    static func route(shown: Bool, secondary: Bool, capturing: Bool, scrolling: Bool,
                      suspended: Bool, modal: Bool) -> Self {
        if suspended || modal { return .dismiss }
        if secondary { return .systemMenu }
        if shown { return .dismiss }
        return capturing || scrolling ? .systemMenu : .popover
    }
}

struct StatusMenuView: View {
    static let size = CGSize(width: 350,height: 502)
    @ObservedObject var keys: Hotkeys
    @ObservedObject var store: DeckStore
    let icon: Image
    var live = true
    let choose: (StatusChoice) -> Void
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var hovered: StatusChoice?
    @FocusState private var focused: StatusChoice?

    private var dark: Bool { scheme == .dark }
    private var strong: Bool { contrast == .increased }
    private var tint: Color { dark ? .white : .sdInk }

    private func key(_ choice: StatusChoice, selected: Bool = false) -> some View {
        Group {
            if let label = choice.shortcut(keys) {
                Text(label).font(.system(size: 12,weight: .medium,design: .rounded))
                    .foregroundStyle((selected ? Color.sdInk : tint).opacity(strong ? 1 : 0.84))
                    .padding(.horizontal,6).frame(height: 21)
                    .background((selected ? Color.sdInk : tint).opacity(0.085),in: RoundedRectangle(cornerRadius: 6))
                    .fixedSize()
            }
        }
    }

    private func control<V: View>(_ choice: StatusChoice, tile: Bool = false,
                                   @ViewBuilder label: () -> V) -> some View {
        let over = hovered == choice
        let yellow = choice == .area
        let shape = RoundedRectangle(cornerRadius: tile ? 14 : 10,style: .continuous)
        let background: Color = yellow ? .sdYellow : dark ? .white.opacity(0.095) : .white.opacity(0.78)
        let hint = choice.shortcut(keys)
        let name = choice.rawValue <= 8 ? keys.label(choice.rawValue) : choice.title
        return Button { choose(choice) } label: {
            label()
                .contentShape(Rectangle())
                .background {
                    shape.fill(tile ? background : Color.clear)
                    if over { shape.fill((yellow ? Color.sdInk : tint).opacity(0.10)) }
                    if tile || strong {
                        shape.strokeBorder(tint.opacity(strong ? 0.65 : 0.10),lineWidth: strong ? 1.5 : 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($focused,equals: choice)
        .onHover { inside in
            if inside { hovered = choice } else if hovered == choice { hovered = nil }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: over)
        .accessibilityLabel(name)
        .accessibilityValue(hint ?? "")
        .help(name)
    }

    private func tile(_ choice: StatusChoice) -> some View {
        let yellow = choice == .area
        return control(choice,tile: true) {
            VStack(alignment: .leading,spacing: 8) {
                HStack {
                    Image(systemName: choice.symbol).font(.system(size: 20,weight: .medium)).frame(width: 24,height: 23)
                    Spacer(minLength: 4)
                    key(choice,selected: yellow)
                }
                Text(choice.title).font(.system(size: 14,weight: .semibold)).lineLimit(1)
            }.padding(.horizontal,12).frame(maxWidth: .infinity).frame(height: 74)
                .foregroundStyle(yellow ? Color.sdInk : tint)
        }
    }

    private func row(_ choice: StatusChoice) -> some View {
        control(choice) {
            HStack(spacing: 10) {
                Image(systemName: choice.symbol).font(.system(size: 15,weight: .medium)).frame(width: 22)
                Text(choice.title).font(.system(size: 13,weight: .medium))
                if choice == .deck && !store.deck.isEmpty {
                    Text(String(store.deck.count)).font(.caption.bold()).foregroundStyle(Color.sdInk)
                        .padding(.horizontal,6).frame(minWidth: 19,minHeight: 19).background(Color.sdYellow,in: Capsule())
                }
                Spacer(minLength: 4)
                key(choice)
            }.padding(.horizontal,10).frame(height: 38)
        }
    }

    private func utility(_ choice: StatusChoice) -> some View {
        control(choice) {
            HStack(spacing: 7) {
                Image(systemName: choice.symbol).frame(width: 16)
                Text(choice.title)
            }.font(.system(size: 13,weight: .medium)).padding(.horizontal,10).frame(height: 36)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                icon.resizable().frame(width: 36,height: 36).accessibilityHidden(true)
                Text("SnapDeck").font(.system(size: 18,weight: .bold,design: .rounded))
                Spacer()
                utility(.more)
            }.padding(.bottom,10)
            HStack(spacing: 8) { tile(.area); tile(.window) }
            HStack(spacing: 8) { tile(.screen); tile(.scroll) }.padding(.top,8)
            VStack(spacing: 0) { row(.text); row(.measure); row(.color) }.padding(.top,8)
            Divider().padding(.vertical,6)
            row(.deck)
            row(.library)
            Divider().padding(.vertical,6)
            HStack { utility(.settings); Spacer(); utility(.quit) }
        }.foregroundStyle(tint)
            .padding(.horizontal,13)
            .frame(width: Self.size.width,height: Self.size.height)
            .background {
                DeckGlass(radius: 22,live: live,reduceTransparency: opaque,strong: strong)
                if !dark && !strong {
                    RoundedRectangle(cornerRadius: 22,style: .continuous)
                        .fill(Color(red: 0.60,green: 0.67,blue: 0.80).opacity(0.13))
                }
            }
            .defaultFocus($focused, .more)
            .onMoveCommand { direction in focused = (focused ?? .more).moved(direction) }
            .onKeyPress(keys: [.return], phases: .down) { press in
                guard press.modifiers.isEmpty, let focused else { return .ignored }
                choose(focused)
                return .handled
            }
            .onKeyPress(.escape) { dismiss(); return .handled }
    }
}

private final class StatusHost: NSHostingController<StatusMenuView> {
    override func cancelOperation(_ sender: Any?) { rootView.dismiss() }
}

extension Coordinator: NSPopoverDelegate {
    func closeStatusMenu() {
        guard let popover = statusPopover else { return }
        statusPopover = nil
        popover.animates = false
        popover.close()
    }

    func popoverDidClose(_ notification: Notification) {
        if notification.object as? NSPopover === statusPopover { statusPopover = nil }
    }

    @objc func toggleStatusMenu(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let secondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        let route = StatusPresentation.route(shown: statusPopover?.isShown == true,secondary: secondary,
            capturing: capturing,scrolling: scroll != nil,suspended: suspended,modal: NSApp.modalWindow != nil)
        closeStatusMenu()
        switch route {
        case .dismiss: return
        case .systemMenu: showSystemMenu(secondaryOnly: false)
        case .popover:
            let popover = NSPopover()
            let view = StatusMenuView(keys: hotkeys,store: store,icon: Image(nsImage: NSApp.applicationIconImage),
                choose: { [weak self,weak popover] choice in
                    guard let self, let popover, self.statusPopover === popover, popover.isShown else { return }
                    choice.invoke(close: self.closeStatusMenu,allowed: {
                        !self.suspended && NSApp.modalWindow == nil && !self.capturing && self.scroll == nil
                    }, action: { self.runMenuAction($0) }, extras: { self.showSystemMenu(secondaryOnly: true) })
                }, dismiss: { [weak self] in self?.closeStatusMenu() })
            popover.delegate = self
            popover.behavior = .transient
            popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            popover.contentViewController = StatusHost(rootView: view)
            popover.contentSize = StatusMenuView.size
            statusPopover = popover
            popover.show(relativeTo: sender.bounds,of: sender,preferredEdge: .minY)
        }
    }

    private func showSystemMenu(secondaryOnly: Bool) {
        guard let button = status.button else { return }
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "SnapDeck",action: nil,keyEquivalent: "")
        statusContext = menu
        showingExtras = secondaryOnly
        defer { statusContext = nil; showingExtras = false }
        let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        menu.popUp(positioning: nil,at: NSPoint(x: button.bounds.minX,y: bottom),in: button)
    }
}
