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
            onboarding.makeKeyAndOrderFront(nil)
            return
        }
        let view = OnboardingView(access: access, icon: Image(nsImage: NSApp.applicationIconImage)) { [weak self] in
            self?.onboarding?.close()
        }
        let w = window(tr("SnapDeck einrichten","Set Up SnapDeck"), size: OnboardingView.size,
                       custom: true, view: view)
        w.contentMinSize = OnboardingView.size
        w.onClose = { [weak self] in self?.onboarding = nil }
        onboarding = w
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

    var body: some View {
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
            Spacer(minLength: 0)
            if access.step != .ready {
                Text(tr("Jederzeit unter Einstellungen → Berechtigungen verfügbar.",
                        "You can return anytime in Settings → Permissions.")).font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if access.step != .ready {
                    ActionChip(symbol: "clock",title: tr("Später","Later"),text: true,action: close)
                }
                Spacer(minLength: 0)
                switch access.step {
                case .welcome:
                    ActionChip(symbol: "lock.open",title: tr("Zugriff anfragen","Request Access"),text: true,yellow: true) {
                        access.requestIfNeeded()
                    }
                case .settings, .manual:
                    ActionChip(symbol: "arrow.clockwise",title: tr("Erneut prüfen","Check Again"),text: true,action: access.refresh)
                    ActionChip(symbol: "gear",title: tr("Systemeinstellungen","System Settings"),text: true,yellow: true,action: access.openSettings)
                case .ready:
                    ActionChip(symbol: "checkmark",title: tr("Fertig","Done"),text: true,yellow: true,action: close)
                }
            }
        }.padding(.horizontal,26).padding(.top,40).padding(.bottom,24)
            .background(scheme == .dark ? Color.sdInk : Color.sdLight)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in access.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in access.refresh() }
    }
}
