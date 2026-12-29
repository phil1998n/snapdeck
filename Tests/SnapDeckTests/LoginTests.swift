import Foundation
import ServiceManagement
import LoginPolicy
import Testing
@testable import SnapDeck

@MainActor struct LoginTests {
    private final class Fake {
        var mode = LoginMode.off
        var state = SMAppService.Status.notRegistered
        var stamp: Int? = 40
        var selected: Int?
        var calls: [String] = []
        var fail = false
        @MainActor var service: LoginService {
            LoginService(status: { self.state }, register: {
                self.calls.append("register")
                if self.fail { throw CocoaError(.fileWriteNoPermission) }
                self.state = .requiresApproval
            },unregister: {
                self.calls.append("unregister")
                if self.fail { throw CocoaError(.fileWriteNoPermission) }
                self.state = .notRegistered
            },read: { self.mode },save: { mode,boot in
                self.mode = mode
                self.selected = boot
            },boot: { self.stamp })
        }
    }

    @Test func firstLoginPerBootAndManualFallback() {
        #expect(LoginMode(stored: nil) == .off)
        #expect(LoginMode(stored: "unknown") == .off)
        #expect(!LoginMode.off.shouldOpen(boot: 2,selected: 1,completed: 0))
        #expect(!LoginMode.firstLogin.shouldOpen(boot: nil,selected: 1,completed: 0))
        #expect(!LoginMode.firstLogin.shouldOpen(boot: 40,selected: 40,completed: 0))
        #expect(LoginMode.firstLogin.shouldOpen(boot: 41,selected: 40,completed: 0))
        #expect(!LoginMode.firstLogin.shouldOpen(boot: 41,selected: 40,completed: 41))
        #expect(LoginMode.firstLogin.shouldOpen(boot: 42,selected: 40,completed: 41))
        #expect(LoginMode.everyLogin.shouldOpen(boot: nil,selected: 40,completed: 41))
    }

    @Test func registrationIsExplicitAndRefreshNeverWrites() {
        let fake = Fake()
        let service = fake.service
        #expect(service.current().mode == .off)
        #expect(fake.calls.isEmpty)
        let requested = service.change(to: .firstLogin)
        #expect(fake.calls == ["register"] && requested.status == .requiresApproval && fake.selected == 40)
        fake.state = .enabled
        #expect(service.current().status == .enabled)
        #expect(service.change(to: .everyLogin).mode == .everyLogin)
        #expect(fake.calls == ["register"] && fake.selected == nil)
        fake.state = .requiresApproval
        #expect(service.current().status == .requiresApproval)
        #expect(service.change(to: .off).mode == .off)
        #expect(fake.calls == ["register","unregister"])
        #expect(fake.mode == .off)
    }

    @Test func failedChangesDoNotMisreportState() {
        let fake = Fake()
        let service = fake.service
        fake.stamp = nil
        #expect(service.change(to: .firstLogin).failure != nil)
        #expect(fake.calls.isEmpty)
        fake.fail = true
        #expect(service.change(to: .everyLogin).failure != nil)
        #expect(fake.mode == .off)
        fake.state = .enabled
        fake.mode = .everyLogin
        let attempted = service.change(to: .off)
        #expect(attempted.mode == .everyLogin && attempted.failure != nil)
        fake.state = .notRegistered
        #expect(service.current().mode == .off)
        #expect(fake.calls == ["register","unregister"])
    }

    @Test func helperLaunchesOnlyItsContainingApplication() {
        let bundle = URL(fileURLWithPath: "/sample/Example.app",isDirectory: true)
        let helper = bundle.appendingPathComponent("Contents/Library/LoginItems/SnapDeckLogin.app",isDirectory: true)
        #expect(LoginMode.parent(of: helper)?.path == bundle.path)
        #expect(LoginMode.parent(of: bundle) == nil)
        #expect(LoginMode.parent(of: bundle.appendingPathComponent("SnapDeckLogin.app")) == nil)
    }
}
