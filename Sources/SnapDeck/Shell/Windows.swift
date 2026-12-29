import SwiftUI

@MainActor final class CloseWindow: NSWindow {
    var onClose: (() -> Void)?
    override func close() { super.close(); onClose?() }
}

private final class PanelHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct Countdown: View {
    let seconds: Int
    let escape: Bool
    let cancel: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
            Text(tr("Aufnahme in ", "Capture in ") + "\(seconds) s").monospacedDigit().bold()
            ActionChip(symbol: "xmark",title: escape ? "Esc" : tr("Abbrechen","Cancel"),text: true,yellow: true,action: cancel)
        }.padding(12).background(.regularMaterial,in: Capsule())
    }
}

extension Coordinator {
    @discardableResult
    func window<V: View>(_ title: String, size: CGSize, custom: Bool = false, view: V) -> CloseWindow {
        let w = CloseWindow(contentRect: .init(origin: .zero, size: size),
                            styleMask: [.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                            backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.title = title
        w.titleVisibility = custom ? .hidden : .visible
        w.titlebarAppearsTransparent = custom
        w.toolbarStyle = .unifiedCompact
        w.isMovableByWindowBackground = true
        w.contentView = NSHostingView(rootView: view.ignoresSafeArea().tint(Color.sdYellow))
        w.setContentSize(size)
        w.center()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        return w
    }

    func float<V: View>(_ view: V, size: CGSize) -> NSPanel {
        let panel = NSPanel(contentRect: .init(origin: .zero, size: size),
                            styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.contentView = PanelHost(rootView: view)
        panel.setContentSize(size)
        return panel
    }

    func deckChanged(animated: Bool = false) {
        guard !suspended, !capturing, scroll == nil, !store.deck.isEmpty else {
            deckPanel?.close()
            deckPanel = nil
            return
        }
        let destination = NSScreen.screens.first { screen in
            guard let target = presentationTarget else { return false }
            return (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == target.id
        }
        let prior = deckPanel?.screen
        let underPointer = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        guard let screen = destination ?? prior ?? underPointer ?? NSScreen.main else { return }
        if store.deck.count < 2 { expanded = false }
        let rect = DeckLayout.frame(visible: screen.visibleFrame,count: store.deck.count,left: left,expanded: expanded)
        let panel: DeckPanel
        if let existing = deckPanel as? DeckPanel {
            panel = existing
        } else {
            panel = DeckPanel(contentRect: rect,styleMask: [.borderless,.nonactivatingPanel],backing: .buffered,defer: true)
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            deckPanel = panel
        }
        panel.display(owner: self,frame: rect,expanded: expanded,animated: animated)
    }

    func showDeck(_ wide: Bool) {
        if store.deck.isEmpty { showLibrary(); return }
        expanded = wide
        deckChanged(animated: true)
    }

    func edit(_ item: Shot) {
        guard store.isLive(item), !suspended else { return }
        active = item
        deckPanel?.orderOut(nil)
        if let editor { NSApp.activate(); editor.makeKeyAndOrderFront(nil); return }
        let frame = NSScreen.main?.visibleFrame.size ?? .init(width: 1280, height: 800)
        let w = window("SnapDeck", size: CGSize(width: min(1280,frame.width), height: min(800,frame.height)),
                       custom: true, view: EditorShell(app: self, store: store))
        w.contentMinSize = CGSize(width: 820, height: 500)
        w.onClose = { [weak self] in self?.active = nil; self?.editor = nil; self?.deckChanged() }
        editor = w
    }

    func showSettings() {
        if let settings { NSApp.activate(); settings.makeKeyAndOrderFront(nil); return }
        let w = window(tr("Einstellungen","Settings"), size: .init(width: 620, height: 680), custom: true,
                       view: PreferencesView(app: self, keys: hotkeys))
        w.contentMinSize = .init(width: 580, height: 520)
        w.onClose = { [weak self] in self?.settings = nil }
        settings = w
    }

    func showLibrary() {
        if let library { NSApp.activate(); library.makeKeyAndOrderFront(nil); return }
        let w = window(tr("Bibliothek","Library"), size: .init(width: 1080,height: 690),
                       custom: true, view: LibraryView(app: self, store: store))
        w.contentMinSize = .init(width: 680,height: 420)
        w.onClose = { [weak self] in self?.library = nil }
        library = w
    }

    func pin(_ item: Shot) {
        guard store.isLive(item), !suspended else { return }
        if let panel = pins.removeValue(forKey: item.id) { panel.close(); objectWillChange.send(); return }
        let size = item.doc.outputSize
        let width = min(460, max(220, size.width))
        let height = min(520, max(120, width * size.height / size.width))
        let view = PinView(app: self, item: item)
        let panel = float(view, size: .init(width: width, height: height))
        panel.styleMask.insert(.resizable)
        panel.minSize = .init(width: 150,height: 90)
        panel.isMovableByWindowBackground = true
        panel.center()
        panel.orderFrontRegardless()
        pins[item.id] = panel
        objectWillChange.send()
    }
}

extension Color {
    static let sdYellow = Color(red: 1,green: 203/255,blue: 31/255)
    static let sdInk = Color(red: 21/255,green: 23/255,blue: 28/255)
    static let sdDark = Color(red: 27/255,green: 30/255,blue: 37/255)
    static let sdLight = Color(red: 247/255,green: 248/255,blue: 250/255)
}

struct ActionChip: View {
    var symbol: String
    var title: String
    var text = false
    var yellow = false
    var action: () -> Void
    @LocalState private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).frame(width: 16)
                if text { Text(title).lineLimit(1) }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, text ? 11 : 6).frame(height: 32)
            .foregroundStyle(yellow ? Color.sdInk : Color.primary)
            .background(yellow ? Color.sdYellow : Color.primary.opacity(hovering ? 0.13 : (text ? 0.065 : 0)), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }.help(title).accessibilityLabel(title)
    }
}

struct Thumbnail: View {
    @ObservedObject var item: Shot
    var body: some View {
        ZStack {
            Color.primary.opacity(0.045)
            if let thumb = item.thumb {
                Image(decorative: thumb, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else { Image(systemName: "photo.badge.exclamationmark") }
        }.clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct PinView: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var item: Shot
    @LocalState private var hover = false
    var body: some View {
        Thumbnail(item: item).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if hover {
                    HStack(spacing: 2) {
                        ActionChip(symbol: "doc.on.doc", title: tr("Kopieren","Copy")) { app.copy(item) }
                        ActionChip(symbol: "xmark", title: tr("Lösen","Unpin")) { app.pin(item) }
                    }.background(.regularMaterial, in: Capsule()).padding(6)
                }
            }.onHover { hover = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(item.title)
            .accessibilityAction(named: Text(tr("Lösen","Unpin"))) { app.pin(item) }
            .accessibilityAction(named: Text(tr("Kopieren","Copy"))) { app.copy(item) }
    }
}

@MainActor final class Readout: ObservableObject {
    var canCopy: () -> Bool = { false }
    @Published var result: String?
    @Published var problem: String?
}

struct ReadoutView: View {
    @ObservedObject var state: Readout
    @LocalState private var copied = false
    var body: some View {
        VStack {
            if let issue = state.problem { Text(issue) }
            else if let result = state.result {
                ScrollView {
                    Text(result.isEmpty ? tr("Kein Text oder Code erkannt.", "No text or code found.") : result)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                }.background(.background, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Text(tr("Lokal erkannt · bitte prüfen", "Recognized locally · please verify")).foregroundStyle(.secondary)
                    Spacer()
                    ActionChip(symbol: "doc.on.doc", title: copied ? tr("Kopiert","Copied") : tr("Kopieren","Copy"), text: true, yellow: true) {
                        guard state.canCopy() else { return }
                        let pb = NSPasteboard.general
                        pb.prepareForNewContents(with: .currentHostOnly)
                        copied = pb.setString(result, forType: .string)
                    }.disabled(result.isEmpty)
                }
            } else { ProgressView(tr("Erkennung läuft …","Recognizing…")) }
        }.padding(20).padding(.top, 24).frame(maxWidth: .infinity,maxHeight: .infinity)
    }
}

// Use the property wrapper on SDKs that also declare the newer State macro.
typealias LocalState<Value> = SwiftUI.State<Value>
