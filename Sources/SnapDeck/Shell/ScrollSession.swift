import SwiftUI
import Combine

@MainActor final class ScrollSession: ObservableObject {
    weak var owner: Coordinator?
    private weak var driver: (any ScrollDriver)?
    private var stack = Stitcher()
    private let capturedAt: ContinuousClock.Instant
    private let date: Date
    private var panel: NSPanel?
    private var hiddenPins = Set<UUID>()
    private var timeout: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    @Published var problem: String?
    @Published var diagnostic: ScrollDiagnostic?
    @Published var didCopyDiagnostic = false
    @Published var busy = false
    @Published var count = 0
    @Published var stopped = false {
        didSet {
            if stopped && ownsEscape {
                owner?.hotkeys.releaseEscape()
                ownsEscape = false
            }
        }
    }
    private var observers = Set<AnyCancellable>()
    private var generation = UUID()
    private var ownsEscape = false

    init(owner: Coordinator, initial: CGImage, capturedAt: ContinuousClock.Instant = .now, date: Date = Date(), driver: (any ScrollDriver)? = nil) {
        self.capturedAt = capturedAt
        self.date = date
        self.owner = owner
        self.driver = driver ?? owner
        do { try stack.add(initial); count = stack.count }
        catch { problem = message(for: error,at: .firstFrame) }
    }

    func present() {
        guard let owner, owner.scroll === self, panel == nil else { return }
        guard count > 0 else {
            let failure: Error = diagnostic.map { $0 as Error } ??
                NSError(domain: "SnapDeck",code: 1,userInfo: [NSLocalizedDescriptionKey: problem ?? "SnapDeck"])
            stop()
            owner.error(failure)
            return
        }
        guard let display = owner.capture.scrollDisplayID, let frame = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        })?.visibleFrame else { stop(); return }
        owner.deckChanged()
        guard let centerPoint = owner.capture.scrollCenter, let selection = owner.capture.scrollFrame else { stop(); return }
        let placement = ScrollPanelPlacement.place(in: frame,avoiding: centerPoint,
                                                   selection: selection,pointer: NSEvent.mouseLocation)
        for (id,pin) in owner.pins where pin.isVisible && pin.frame.intersects(selection) {
            hiddenPins.insert(id)
            pin.orderOut(nil)
        }
        let p = owner.float(ScrollControls(session: self), size: placement.size)
        p.isMovableByWindowBackground = true
        p.setFrameOrigin(placement.origin)
        p.orderFrontRegardless()
        panel = p
        ownsEscape = owner.hotkeys.reserveEscape()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            center.publisher(for: name).sink { [weak self] _ in
                Task { @MainActor in self?.stop() }
            }.store(in: &observers)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in Task { @MainActor in self?.stop() } }.store(in: &observers)
        center.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor in
                guard let self else { return }
                if let pid, self.owner?.capture.permitsScrollActivation(pid) == true,
                   self.driver?.scrollTargetVisible == true { return }
                self.loseTarget()
            }
        }.store(in: &observers)
        timeout = Task { [weak self] in
            while !Task.isCancelled {
                do { try await ContinuousClock().sleep(for: .seconds(1)) } catch { return }
                guard let self, let owner = self.owner, let driver = self.driver, owner.scroll === self else { return }
                guard !owner.suspended, driver.scrollSessionPermitted,
                      self.capturedAt.duration(to: .now) < .seconds(180) else { self.stop(); return }
                if !self.stopped && !driver.scrollTargetVisible { self.loseTarget() }
            }
        }
    }

    private func message(for error: Error, at stage: ScrollTrace.Stage) -> String {
        if error is CancellationError {
            let failure = owner?.capture.interruption(at: stage) ?? ScrollDiagnostic.interruption(at: stage)
            diagnostic = failure
            return failure.localizedDescription
        }
        if let failure = error as? ScrollDiagnostic { diagnostic = failure }
        return error.localizedDescription
    }

    private func loseTarget() {
        guard let owner, owner.scroll === self, !stopped else { return }
        generation = UUID()
        worker?.cancel()
        busy = false
        stopped = true
        diagnostic = owner.capture.monitorFailure
        driver?.cancelFrame()
        problem = tr("Fensterwechsel oder Verdeckung. Nur das bisherige Teilbild ist verfügbar.",
                     "Target changed or covered. Only the partial image is available.")
    }

    func next() {
        guard let owner, let driver, !busy, !stopped, !owner.suspended, owner.scroll === self else { return }
        guard driver.scrollSessionPermitted, capturedAt.duration(to: .now) < .seconds(180) else { stop(); return }
        guard count < Stitcher.maxFrames else {
            problem = Stitcher.Failure.limit.localizedDescription
            stopped = true
            return
        }
        problem = nil
        busy = true
        let token = generation
        driver.requestFrame { [weak self] result in
            guard let self, self.owner?.scroll === self, self.generation == token else { return }
            do {
                guard let frame = try result.get() else { self.stop(); return }
                let previous = self.stack
                self.worker = Task {
                    defer { if self.generation == token { self.busy = false } }
                    do {
                        let work = Task.detached(priority: .userInitiated) {
                            var updated = previous
                            try updated.add(frame.image)
                            return updated
                        }
                        let update = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
                        try Task.checkCancellation()
                        guard self.generation == token else { return }
                        self.stack = update
                        self.count = update.count
                        if update.count >= Stitcher.maxFrames {
                            self.problem = Stitcher.Failure.limit.localizedDescription
                            self.stopped = true
                        }
                    } catch {
                        guard self.generation == token else { return }
                        self.busy = false
                        if (error as? Stitcher.Failure) == .limit { self.stopped = true }
                        self.problem = self.message(for: error,at: .stitch)
                    }
                }
            } catch {
                self.busy = false
                self.stopped = true
                self.diagnostic = error as? ScrollDiagnostic
                let message = (error as? Stitcher.Failure) == .unchanged
                    ? tr("Seitenende erreicht. Bitte abschließen und Ergebnis prüfen.",
                         "End of page reached. Finish and check the result.")
                    : self.message(for: error,at: .delivery)
                self.problem = message
            }
        }
    }

    func composite() throws -> CGImage { try stack.output() }

    func finish() {
        guard !busy, let owner, let driver, owner.scroll === self, !owner.suspended else { return }
        guard driver.scrollSessionPermitted, capturedAt.duration(to: .now) < .seconds(180) else { stop(); return }
        do {
            let frame = try composite()
            let shot = try owner.store.insert(.init(image: frame,mode: .scroll,capturedAt: capturedAt,date: date))
            owner.expanded = false
            stop()
            owner.presentAccepted(shot,open: false)
        } catch DeckFailure.full {
            stopped = true
            driver.cancelFrame()
            problem = tr("Deck voll. Entferne eine unbenötigte Karte in der Bibliothek und wähle erneut „Abschließen“. Die Zeitgrenze läuft weiter.",
                         "Deck full. Remove an unneeded item in the library and choose Finish again. The time limit still applies.")
        } catch { problem = message(for: error,at: .output) }
    }

    func stop() {
        guard let owner, owner.scroll === self else { return }
        owner.scroll = nil
        if ownsEscape { owner.hotkeys.releaseEscape(); ownsEscape = false }
        generation = UUID()
        timeout?.cancel()
        observers.removeAll()
        worker?.cancel()
        panel?.close()
        panel = nil
        if !owner.suspended {
            for id in hiddenPins where owner.store.all.contains(where: { $0.id == id && owner.store.isLive($0) }) {
                owner.pins[id]?.orderFrontRegardless()
            }
        }
        hiddenPins.removeAll()
        driver?.cancelFrame()
        owner.deckChanged()
    }
}

struct ScrollComparisonPrompt: View {
    let approve: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading,spacing: 8) {
            Label(tr("Sichtbarkeit prüfen?", "Check visibility?"), systemImage: "square.on.square")
                .font(.headline)
            Text(tr("Eine Fensterebene überlappt die Auswahl. Bei Bedarf vergleicht SnapDeck für jedes manuell angeforderte Bild den sichtbaren Ausschnitt lokal mit dem Zielfenster. Das Vergleichsbild wird sofort verworfen.",
                    "A window layer overlaps the selection. When needed, SnapDeck compares the visible area locally with the target for each frame you request manually. The comparison image is discarded immediately."))
                .font(.system(size: 13)).fixedSize(horizontal: false,vertical: true)
            HStack {
                Spacer()
                ActionChip(symbol: "xmark",title: tr("Abbrechen","Cancel"),text: true,action: cancel)
                ActionChip(symbol: "checkmark",title: tr("Für diese Serie prüfen","Check for This Session"),text: true,yellow: true,action: approve)
            }
        }.padding(16).frame(width: 532,height: 164).background(.regularMaterial,in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ScrollControls: View {
    @ObservedObject var session: ScrollSession
    var body: some View {
        VStack(alignment: .leading,spacing: 8) {
            HStack {
                Text(session.stopped ? tr("Angehalten","Stopped") : tr("2 · Manuell","2 · Manual"))
                    .fontWeight(.semibold).foregroundStyle(Color.sdInk)
                    .padding(.horizontal,9).padding(.vertical,4).background(Color.sdYellow,in: Capsule())
                Text(tr("Teilbilder","Frames") + " · \(session.count)").bold()
                Spacer()
                Text(tr("Max. 3 Minuten","Up to 3 minutes")).foregroundStyle(.secondary)
                ActionChip(symbol: "xmark",title: tr("Abbrechen","Cancel")) { session.stop() }
            }
            Text(session.problem ?? tr("Jetzt im Fenster eine halbe Seite scrollen. Dann „Nächstes Bild“ wählen oder den Scroll-Kurzbefehl erneut drücken.",
                     "Scroll half a page in the window. Choose Next Frame or press the scrolling capture shortcut again."))
                .font(.system(size: 13)).lineLimit(3).fixedSize(horizontal: false,vertical: true)
                .frame(maxWidth: .infinity,minHeight: 48,alignment: .leading)
            HStack {
                if session.busy { ProgressView().controlSize(.small) }
                Spacer()
                if let diagnostic = session.diagnostic {
                    ActionChip(symbol: "doc.on.doc",title: session.didCopyDiagnostic
                        ? tr("Kopiert","Copied") : tr("Diagnose kopieren","Copy Diagnostics"),text: true) {
                        session.didCopyDiagnostic = diagnostic.copy(to: .general)
                        if !session.didCopyDiagnostic { NSSound.beep() }
                    }
                } else {
                    ActionChip(symbol: "plus",title: tr("Nächstes Bild","Next Frame"),text: true,yellow: session.count == 1) { session.next() }
                        .disabled(session.busy || session.stopped)
                }
                ActionChip(symbol: "checkmark",title: tr("Abschließen","Finish"),text: true,yellow: session.count > 1) { session.finish() }
                    .disabled(session.busy)
            }
        }.padding(16).background(.regularMaterial,in: RoundedRectangle(cornerRadius: 16))
    }
}
