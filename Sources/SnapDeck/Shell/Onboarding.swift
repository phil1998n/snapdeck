import SwiftUI
import Combine

/// One prompt budget per process, shared with the first user-initiated capture.
/// Never persist a permission decision. macOS remains the source of truth.
@MainActor final class ScreenAccess: ObservableObject {
    enum Step: CaseIterable { case welcome, settings, manual, ready }
    @Published private(set) var step: Step = .welcome
    private var requested = false
    private let read: @MainActor () -> Bool
    private let request: @MainActor () -> Void
    private let open: @MainActor () -> Bool

    init(read: @escaping @MainActor () -> Bool = { PermissionSnapshot.read().screen },
         request: @escaping @MainActor () -> Void = { _ = CGRequestScreenCaptureAccess() },
         open: @escaping @MainActor () -> Bool = { PrivacyDestination.screen.open { NSWorkspace.shared.open($0) } }) {
        self.read = read
        self.request = request
        self.open = open
    }

    func refresh() {
        let allowed = read()
        guard allowed != (step == .ready) else { return }
        step = allowed ? .ready : .settings
    }

    /// Only call from an explicit request or capture action.
    @discardableResult func requestIfNeeded() -> Bool {
        refresh()
        if step == .ready { return true }
        if !requested && step == .welcome {
            requested = true
            step = .settings
            request()
            refresh()
        }
        return step == .ready
    }

    func openSettings() {
        refresh()
        guard step != .ready else { return }
        step = open() ? .settings : .manual
        refresh()
    }
}

extension Coordinator {
    func firstLaunch(started: Bool, markStarted: () -> Void, present: () -> Void) {
        guard !started else { return }
        // Closing, choosing Later and quitting from the system pane all count as seen.
        markStarted()
        present()
    }

    func showOnboarding() {
        let access = capture.screenAccess
        access.refresh()
        if let onboarding {
            NSApp.activate()
            if onboarding.isMiniaturized { onboarding.deminiaturize(nil) }
            (onboarding as? SetupWindow)?.refit()
            onboarding.makeKeyAndOrderFront(nil)
            return
        }
        let view = OnboardingView(access: access, icon: Image(nsImage: NSApp.applicationIconImage)) { [weak self] in
            self?.onboarding?.close()
        }
        let w = SetupWindow(view: view, visible: { window in
            (window?.screen ?? NSScreen.main)?.visibleFrame
        })
        w.onClose = { [weak self] in self?.onboarding = nil }
        onboarding = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
}

/// Keep AppKit in charge of the outer frame. A minimum measured at a very
/// narrow SwiftUI proposal can be thousands of points tall for wrapped text.
@MainActor final class SetupWindow: NSWindow {
    var onClose: (() -> Void)?
    private let screenBounds: (NSWindow?) -> NSRect?
    private var fitting = false

    static func placement(in area: NSRect, previous: NSRect? = nil) -> NSRect {
        let inset = min(12, floor(min(area.width, area.height) / 10))
        let bounds = area.insetBy(dx: inset, dy: inset)
        let size = OnboardingView.size
        let width = min(size.width, bounds.width)
        let height = min(size.height, bounds.height)
        let x = previous?.minX ?? floor(bounds.midX - width / 2)
        let y = previous.map { $0.maxY - height } ?? floor(bounds.midY - height / 2)
        return NSRect(x: min(max(bounds.minX, x), bounds.maxX - width),
                      y: min(max(bounds.minY, y), bounds.maxY - height),
                      width: width, height: height)
    }

    init<V: View>(view: V, visible: @escaping (NSWindow?) -> NSRect?) {
        self.screenBounds = visible
        let initial = visible(nil).map { Self.placement(in: $0) }
        super.init(contentRect: initial ?? NSRect(origin: .zero, size: OnboardingView.size),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        isRestorable = false
        title = tr("SnapDeck einrichten","Set Up SnapDeck")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        collectionBehavior = [.fullScreenNone]
        let host = NSHostingView(rootView: view.ignoresSafeArea().tint(Color.sdYellow))
        host.sizingOptions = []
        contentView = host
        if let initial { setFrame(initial, display: false) } else { center() }
        let nc = NotificationCenter.default
        for event in [NSWindow.didChangeScreenNotification, NSWindow.didChangeBackingPropertiesNotification,
                      NSWindow.didBecomeKeyNotification, NSWindow.didResizeNotification] {
            nc.addObserver(self, selector: #selector(refit), name: event, object: self)
        }
        nc.addObserver(self, selector: #selector(refit),
                       name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func refit() {
        guard !fitting, !isMiniaturized, let area = screenBounds(self), !area.isEmpty else { return }
        let target = Self.placement(in: area, previous: frame)
        guard frame != target else { return }
        fitting = true
        defer { fitting = false }
        setFrame(target, display: isVisible)
    }

    override func zoom(_ sender: Any?) { refit() }
    override func close() {
        NotificationCenter.default.removeObserver(self)
        super.close()
        onClose?()
    }
}

struct OnboardingView: View {
    static let size = CGSize(width: 540,height: 454)
    @ObservedObject var access: ScreenAccess
    let icon: Image
    let close: () -> Void
    @Environment(\.colorScheme) var scheme

    private var title: String {
        switch access.step {
        case .welcome: tr("Willkommen bei SnapDeck","Welcome to SnapDeck")
        case .settings, .manual: tr("SnapDeck freigeben","Allow SnapDeck")
        case .ready: tr("Bereit für Screenshots","Ready for screenshots")
        }
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false,vertical: true)
        }
    }

    @ViewBuilder private var steps: some View {
        switch access.step {
        case .welcome:
            line("viewfinder",tr("Für Screenshots und Scroll-Aufnahmen braucht SnapDeck die macOS-Freigabe zur Bildschirmaufnahme.",
                                 "SnapDeck needs macOS screen recording access for screenshots and scrolling captures."))
            line("hand.raised",tr("Klicke auf „Zugriff anfragen“ und folge dem Hinweis von macOS. Dabei startet keine Aufnahme.",
                                   "Click Request Access and follow the macOS prompt. This won’t start a capture."))
            line("photo",tr("Du kannst lokale Bilder auch ohne Freigabe bearbeiten.",
                            "You can edit local images without granting access."))
        case .settings, .manual:
            if access.step == .manual {
                line("exclamationmark.triangle",tr("Öffne die Systemeinstellungen manuell im Apple-Menü.",
                                                   "Open System Settings manually from the Apple menu."))
            }
            line("1.circle",tr("Suche in „Datenschutz & Sicherheit“ nach „Bildschirmaufnahme“.",
                               "In Privacy & Security, look for Screen Recording."))
            line("2.circle",tr("Aktiviere SnapDeck. Fehlt die App, füge sie mit + hinzu.",
                               "Enable SnapDeck. If it’s missing, add it with +."))
            line("3.circle",tr("Kehre zur Prüfung zurück. Verlangt macOS einen Neustart der App, sichere deine Bilder und öffne SnapDeck erneut.",
                               "Return here to check access. If macOS asks you to restart the app, save your images first and reopen SnapDeck."))
        case .ready:
            line("menubar.rectangle",tr("Öffne SnapDeck über das Symbol in der Menüleiste.",
                                        "Open SnapDeck from its menu bar icon."))
            line("viewfinder",tr("Wähle „Bereich aufnehmen“ und ziehe einen Rahmen um den gewünschten Ausschnitt.",
                                 "Choose Capture Area and drag around the part of the screen you want to capture."))
            line("square.on.square",tr("In der Vorschau kannst du das Bild bearbeiten, kopieren oder sichern.",
                                       "Use the preview to edit, copy or save your image."))
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading,spacing: 16) {
            HStack(spacing: 12) {
                icon.resizable().frame(width: 68,height: 68).accessibilityHidden(true)
                VStack(alignment: .leading,spacing: 5) {
                    Text(title).font(.system(size: 23,weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(tr("Aufnahmen bleiben lokal auf deinem Mac.","Captures stay on your Mac.")).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading,spacing: 12) {
                HStack {
                    Text(tr("Bildschirmaufnahme","Screen Recording")).font(.headline)
                    Spacer()
                    let allowed = access.step == .ready
                    Label(allowed ? tr("Erlaubt","Allowed") : tr("Aus","Off"),
                          systemImage: allowed ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(allowed ? Color.green : Color.secondary)
                }
                Divider()
                steps
            }.padding(16).background { SettingsSurface() }
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.2)))
            if access.step != .ready {
                Text(tr("Jederzeit unter Einstellungen → Berechtigungen verfügbar.",
                        "You can return anytime in Settings → Permissions.")).font(.callout).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .vertical) {
                explanation.fixedSize(horizontal: false, vertical: true)
                ScrollView(.vertical) {
                    explanation.fixedSize(horizontal: false, vertical: true)
                }.scrollBounceBehavior(.basedOnSize)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 10) {
                if access.step != .ready {
                    ActionChip(symbol: "clock",title: tr("Später","Later"),text: true,action: close)
                        .keyboardShortcut(.cancelAction)
                }
                Spacer(minLength: 0)
                switch access.step {
                case .welcome:
                    ActionChip(symbol: "lock.open",title: tr("Zugriff anfragen","Request Access"),text: true,yellow: true) {
                        access.requestIfNeeded()
                    }.keyboardShortcut(.defaultAction)
                case .settings, .manual:
                    ActionChip(symbol: "arrow.clockwise",title: tr("Erneut prüfen","Check Again"),text: true,action: access.refresh)
                    ActionChip(symbol: "gear",title: tr("Systemeinstellungen","System Settings"),text: true,yellow: true,action: access.openSettings)
                        .keyboardShortcut(.defaultAction)
                case .ready:
                    ActionChip(symbol: "checkmark",title: tr("Fertig","Done"),text: true,yellow: true,action: close)
                        .keyboardShortcut(.defaultAction)
                }
            }.fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("setup.actions")
        }.padding(.horizontal,20).padding(.top,36).padding(.bottom,18)
            .background(scheme == .dark ? Color.sdInk : Color.sdLight)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in access.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in access.refresh() }
    }
}
