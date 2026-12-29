import Testing
@testable import SnapDeck

@MainActor struct OnboardingTests {
    @MainActor private final class System {
        var granted = false
        var acceptsURL = true
        var checks = 0
        var prompts = 0
        var launches = 0
        func access() -> ScreenAccess {
            ScreenAccess(read: { self.checks += 1; return self.granted },
                         request: { self.prompts += 1 },
                         open: { self.launches += 1; return self.acceptsURL })
        }
    }

    @Test func firstLaunchLaterUpgradeAndManualReturn() {
        let owner = Coordinator()
        let system = System()
        let setup = system.access()
        var started = false
        var shown = 0
        func launch() {
            owner.firstLaunch(started: started, markStarted: { started = true }) {
                #expect(started)
                shown += 1
                setup.refresh()
            }
        }
        launch()
        #expect(shown == 1 && setup.step == .welcome)
        // Neither the Later button nor window close touches the permission.
        launch()
        #expect(shown == 1 && system.checks == 1)
        owner.firstLaunch(started: true,markStarted: { Issue.record("Rewrote upgrade flag") },
                          present: { Issue.record("Unexpected upgrade prompt") })
        system.granted = true
        setup.refresh()
        #expect(setup.step == .ready && system.prompts == 0 && system.launches == 0)
    }

    @Test func initiallyGrantedOrGrantedBeforeClick() {
        let system = System()
        let setup = system.access()
        system.granted = true
        #expect(setup.requestIfNeeded())
        #expect(setup.step == .ready)
        setup.openSettings()
        #expect(system.prompts == 0 && system.launches == 0)
        system.granted = false
        setup.refresh()
        #expect(setup.step == .settings)
        system.granted = true
        let fresh = system.access()
        fresh.refresh()
        #expect(fresh.step == .ready && system.prompts == 0)
    }

    @Test func deniedThenReopenRecheckAndGrant() {
        let system = System()
        let setup = system.access()
        setup.refresh()
        #expect(system.prompts == 0)
        #expect(!setup.requestIfNeeded())
        #expect(setup.step == .settings)
        for _ in 0..<4 { setup.refresh() }
        #expect(!setup.requestIfNeeded())
        #expect(system.prompts == 1 && system.launches == 0)
        setup.openSettings()
        #expect(setup.step == .settings && system.launches == 1)
        system.granted = true
        setup.refresh()
        #expect(setup.step == .ready)
        #expect(setup.requestIfNeeded())
        #expect(system.prompts == 1 && system.launches == 1)
    }

    @Test func failedLinkManualRouteAndRetry() {
        let system = System()
        let setup = system.access()
        system.acceptsURL = false
        setup.requestIfNeeded()
        setup.openSettings()
        setup.refresh()
        #expect(setup.step == .manual && system.launches == 1)
        system.acceptsURL = true
        setup.openSettings()
        #expect(setup.step == .settings && system.launches == 2)
        system.granted = true
        setup.openSettings()
        #expect(setup.step == .ready && system.launches == 2 && system.prompts == 1)
    }

    @Test func immediateGrantComesFromFreshCheck() {
        let system = System()
        let setup = ScreenAccess(read: { system.granted },request: { system.granted = true },
                                 open: { Issue.record("Unexpected settings launch"); return false })
        #expect(setup.requestIfNeeded())
        #expect(setup.step == .ready)
    }
}
