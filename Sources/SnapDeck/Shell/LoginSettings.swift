import SwiftUI
import Combine
import ServiceManagement
import LoginPolicy

/// Only user selections reach change(). Refresh and view construction are read-only.
@MainActor struct LoginService {
    var status: () -> SMAppService.Status
    var register: () throws -> Void
    var unregister: () throws -> Void
    var read: () -> LoginMode
    var save: (LoginMode,Int?) -> Void
    var boot: () -> Int?

    static var system: Self {
        let item = SMAppService.loginItem(identifier: LoginMode.helperID)
        let defaults = UserDefaults.standard
        return Self(status: { item.status },register: { try item.register() },unregister: { try item.unregister() },
            read: { LoginMode(stored: defaults.string(forKey: LoginMode.preference)) },
            save: { mode,stamp in
                defaults.set(stamp,forKey: LoginMode.selectedBoot)
                defaults.set(mode.rawValue,forKey: LoginMode.preference)
            },boot: LoginMode.bootTime)
    }

    struct State {
        var mode: LoginMode = .off
        var status: SMAppService.Status = .notRegistered
        var failure: String?
    }

    func current() -> State {
        let actual = status()
        let choice = read()
        return .init(mode: actual == .notRegistered ? .off : choice,status: actual)
    }

    func change(to mode: LoginMode) -> State {
        let before = current()
        let registered = before.status == .enabled || before.status == .requiresApproval
        if before.mode == mode && !(mode == .off && registered) { return before }
        let stamp = mode == .firstLogin ? boot() : nil
        if mode == .firstLogin && stamp == nil {
            var result = before
            result.failure = tr("Startzeit nicht verfügbar. Wähle bei Bedarf „Jede Anmeldung“.",
                                "Boot time unavailable. You can choose Every Login instead.")
            return result
        }
        do {
            if mode == .off {
                if registered { try unregister() }
            } else if !registered {
                try register()
            }
            save(mode,stamp)
            return current()
        } catch {
            var result = current()
            result.failure = tr("Änderung fehlgeschlagen. Prüfe den App-Standort und die Anmeldeobjekte.",
                                "Could not apply the change. Check the app location and Login Items.")
            return result
        }
    }
}

struct LoginSettings: View {
    @LocalState private var state = LoginService.State()
    var body: some View {
        LoginOptions(state: state,select: { state = LoginService.system.change(to: $0) },
                     open: { SMAppService.openSystemSettingsLoginItems() })
            .onAppear { state = LoginService.system.current() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state = LoginService.system.current()
            }
    }
}

struct LoginOptions: View {
    let state: LoginService.State
    let select: (LoginMode) -> Void
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading,spacing: 9) {
            SettingsChoices(title: tr("Autostart","Launch at Login"),selection: Binding(get: { state.mode },set: select),
                            options: [(.off,tr("Aus","Off")),(.everyLogin,tr("Jede Anmeldung","Every Login")),
                                      (.firstLogin,tr("Nach Hochfahren","After Startup"))])
            Text(tr("„Nach Hochfahren“ startet SnapDeck bei deiner ersten Anmeldung nach einem Systemstart. Manuell kannst du die App jederzeit öffnen.",
                    "After Startup opens SnapDeck at your first login after a system boot. You can always open the app manually."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true)
            if let error = state.failure {
                Text(error).fixedSize(horizontal: false,vertical: true)
            } else if state.status == .requiresApproval {
                Text(tr("Erlaube SnapDeck in den Anmeldeobjekten.","Allow SnapDeck in Login Items."))
            } else if state.status == .notFound {
                Text(tr("Anmeldehilfe fehlt. Öffne das vollständige App-Paket.",
                        "Login helper missing. Open the complete app bundle."))
            }
            if state.status == .requiresApproval || state.failure != nil {
                ActionChip(symbol: "arrow.up.forward",title: tr("Anmeldeobjekte öffnen","Open Login Items"),text: true,action: open)
            }
        }.font(.callout).padding(.vertical,10)
    }
}
