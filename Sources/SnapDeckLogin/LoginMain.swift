import AppKit
import LoginPolicy

@main enum LoginMain {
    @MainActor static func main() async {
        let own = Bundle.main
        let parent = LoginMode.parent(of: own.bundleURL)
        if CommandLine.arguments.contains("--self-test") {
            guard let parent, own.bundleIdentifier == LoginMode.helperID,
                  Bundle(url: parent)?.bundleIdentifier == LoginMode.mainID,
                  LoginMode.firstLogin.shouldOpen(boot: 2,selected: 1,completed: 0),
                  !LoginMode.firstLogin.shouldOpen(boot: 2,selected: 1,completed: 2),
                  !LoginMode.off.shouldOpen(boot: 3,selected: 0,completed: 0)
            else { exit(1) }
            print("PASS login item · embedded location / parent identity / synthetic boot decisions")
            return
        }
        guard let parent, own.bundleIdentifier == LoginMode.helperID,
              Bundle(url: parent)?.bundleIdentifier == LoginMode.mainID,
              let settings = UserDefaults(suiteName: LoginMode.mainID) else { return }
        let mode = LoginMode(stored: settings.string(forKey: LoginMode.preference))
        let boot = mode == .firstLogin ? LoginMode.bootTime() : nil
        guard mode.shouldOpen(boot: boot,selected: settings.integer(forKey: LoginMode.selectedBoot),
                              completed: UserDefaults.standard.integer(forKey: LoginMode.completedBoot)) else { return }
        // Registration itself can start the helper while the main app is open.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: LoginMode.mainID)
        let expected = parent.resolvingSymlinksInPath().standardizedFileURL
        if running.isEmpty {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            config.createsNewApplicationInstance = false
            guard let opened = try? await NSWorkspace.shared.openApplication(at: parent,configuration: config),
                  opened.bundleIdentifier == LoginMode.mainID,
                  opened.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == expected else { return }
        } else if !running.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == expected }) {
            return
        }
        if let boot { UserDefaults.standard.set(boot,forKey: LoginMode.completedBoot) }
    }
}
