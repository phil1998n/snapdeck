import SwiftUI
import Combine

enum PrivacyDestination: CaseIterable {
    case screen, privacy

    var url: URL {
        switch self {
        case .screen: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        case .privacy: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!
        }
    }

    /// Launch Services can accept a URL even if a particular pane is unavailable.
    /// The guide therefore also exposes the parent pane as a separate button.
    func open(using launch: (URL) -> Bool) -> Bool {
        launch(url) || (self != .privacy && launch(Self.privacy.url))
    }
}

struct PermissionSnapshot: Equatable {
    let screen: Bool

    @MainActor static func read() -> Self {
        Self(screen: CGPreflightScreenCaptureAccess())
    }
}

@MainActor final class PrivacyStatus: ObservableObject {
    @Published private(set) var snapshot: PermissionSnapshot?
    private let read: @MainActor () -> PermissionSnapshot
    init(read: @escaping @MainActor () -> PermissionSnapshot = { PermissionSnapshot.read() }) { self.read = read }
    func refresh() { snapshot = read() }
}

extension Coordinator {
    func openPrivacy(_ page: PrivacyDestination, fromError: Bool = false) {
        if fromError {
            privacyRequest = UUID()
            showSettings()
        }
        guard !page.open(using: { NSWorkspace.shared.open($0) }) else { return }
        let alert = NSAlert()
        alert.messageText = tr("Systemeinstellungen öffnen","Open System Settings")
        alert.informativeText = tr("Wähle im Apple-Menü „Systemeinstellungen“ und dann „Datenschutz & Sicherheit“. Suche dort nach „Bildschirmaufnahme“.",
                                   "From the Apple menu, open System Settings and choose Privacy & Security. Look for Screen Recording.")
        alert.runModal()
    }
}

struct PrivacySection: View {
    @ObservedObject var status: PrivacyStatus
    let open: (PrivacyDestination) -> Void
    var body: some View {
        PermissionGuide(snapshot: status.snapshot,open: open,refresh: status.refresh)
            .onAppear { status.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                status.refresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                status.refresh()
            }
    }
}

struct PermissionGuide: View {
    let snapshot: PermissionSnapshot?
    let open: (PrivacyDestination) -> Void
    let refresh: () -> Void

    private var screenRecording: some View {
        let title = tr("Bildschirmaufnahme","Screen Recording")
        let granted = snapshot?.screen
        return HStack(spacing: 10) {
            VStack(alignment: .leading,spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(tr("Für Screenshots und Scroll-Aufnahmen.","For screenshots and scrolling captures."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true)
            }
            Spacer(minLength: 0)
            Label(granted.map { $0 ? tr("Erlaubt","Allowed") : tr("Aus","Off") } ?? "…",
                  systemImage: granted == true ? "checkmark.circle.fill" : "circle")
                .font(.callout).foregroundStyle(granted == true ? Color.green : Color.secondary)
            ActionChip(symbol: "arrow.up.forward",title: tr("Öffnen","Open"),text: true,
                       yellow: granted == false) { open(.screen) }
                .accessibilityLabel(title + " · " + tr("Öffnen","Open"))
        }
    }

    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            screenRecording
            Divider()
            Text(tr("1. Klicke auf „Öffnen“ und aktiviere SnapDeck in den Systemeinstellungen. Fehlt die App, füge sie mit + hinzu.\n2. Kehre zu SnapDeck zurück. Die Freigabe wird automatisch geprüft. Falls macOS einen Neustart der App verlangt, sichere vorher deine Bilder.",
                    "1. Click Open and enable SnapDeck in System Settings. If the app is missing, use + to add it.\n2. Return to SnapDeck for an automatic check. If macOS asks you to restart the app, save your images first."))
                .font(.callout).fixedSize(horizontal: false,vertical: true)
            HStack {
                ActionChip(symbol: "lock",title: tr("Datenschutz & Sicherheit","Privacy & Security"),text: true) { open(.privacy) }
                Spacer()
                ActionChip(symbol: "arrow.clockwise",title: tr("Erneut prüfen","Check Again"),text: true,action: refresh)
            }
        }.padding(.vertical,9)
    }
}

struct ScrollFocusPrompt: View {
    let name: () -> String?
    let cancel: () -> Void
    @LocalState private var label: String?
    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            Label(tr("Gewähltes Fenster aktivieren","Activate the selected window"),systemImage: "cursorarrow.click.2")
                .font(.headline)
            Text(tr("Klicke in das gewählte Fenster, um es zu bestätigen. Warte mit dem Scrollen, bis das Bedienfeld erscheint.",
                    "Click the selected window to confirm it. Wait for the controls before scrolling."))
                .fixedSize(horizontal: false,vertical: true)
            HStack {
                if let label {
                    Text(label).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                } else {
                    ActionChip(symbol: "eye",title: tr("Ziel-App anzeigen","Show Target App"),text: true) {
                        label = name() ?? tr("App nicht verfügbar","App unavailable")
                    }
                }
                Spacer()
                ActionChip(symbol: "xmark",title: tr("Abbrechen","Cancel"),text: true,action: cancel).fixedSize()
            }
        }.padding(18).frame(width: 532,height: 164).background(.regularMaterial,in: RoundedRectangle(cornerRadius: 16))
    }
}
