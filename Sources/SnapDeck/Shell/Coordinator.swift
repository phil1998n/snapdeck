import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Coordinator: NSObject, NSApplicationDelegate, ObservableObject {
    let store = DeckStore()
    let capture = CaptureController()
    let privacyStatus = PrivacyStatus()
    @Published var privacyRequest: UUID?
    let hotkeys = Hotkeys()
    var status: NSStatusItem!
    var deckPanel: NSPanel?
    var editor: NSWindow?
    var library: NSWindow?
    var movieWindow: NSWindow?
    var settings: NSWindow?
    var pins: [UUID: NSPanel] = [:]
    var reading: NSWindow?
    var readingID: UUID?
    var recognition: Task<Void, Never>?
    var delayed: Task<Void, Never>?
    private var countdown: NSPanel?
    private var countdownEscape = false
    var scroll: ScrollSession?
    var lastMode = CaptureMode.region
    var capturing = false
    private var barrier = SessionBarrier()
    var suspended: Bool { barrier.suspended }
    var presentationTarget: DisplayTarget?
    var lastTarget: DisplayTarget?
    var expanded = false
    var subscriptions = Set<AnyCancellable>()
    @Published var active: Shot?
    @Published var note: String?
    var noteTask: Task<Void, Never>?
    let prefs = UserDefaults.standard
    var format: String { Destination.format(prefs.string(forKey: "format")) }
    var saving = false
    var movieExports = 0
    private var waitingToQuit = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard saving || movieExports > 0 else { return .terminateNow }
        waitingToQuit = true
        return .terminateLater
    }

    func finishPendingQuit() {
        guard waitingToQuit, !saving, movieExports == 0 else { return }
        waitingToQuit = false
        NSApp.reply(toApplicationShouldTerminate: true)
    }
    var importing = false
    var copying = false
    var cutting = false
    var sessionGeneration = UUID()
    var folder: URL? {
        guard let url = prefs.url(forKey: "folder"), let saved = prefs.string(forKey: "folderIdentity"),
              (try? Destination.identity(url)) == saved else { return nil }
        return url
    }
    var left: Bool { prefs.bool(forKey: "left") }
    var copyToken = UUID()
    var editing: Shot? {
        guard let editor, editor.isKeyWindow, !(editor.firstResponder is NSTextView), editor.attachedSheet == nil else { return nil }
        return active
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store.protectedIDs = { [weak self] in
            guard let self else { return [] }
            var ids = Set(pins.keys)
            if let active { ids.insert(active.id) }
            return ids
        }
        store.onEdit = { [weak self] id in
            self?.invalidateMenu(id)
            if self?.readingID == id { self?.stopReading() }
        }
        store.onChange = { [weak self] in self?.deckChanged() }
        store.onRemoved = { [weak self] ids in
            guard let self else { return }
            for id in ids { invalidateMenu(id) }
            if let active, ids.contains(active.id) { editor?.close(); self.active = nil }
            if let readingID, ids.contains(readingID) { stopReading() }
            for id in ids { pins.removeValue(forKey: id)?.close() }
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let url = Bundle.main.url(forResource: "MenuBarTemplate", withExtension: "png"),
           let icon = NSImage(contentsOf: url) {
            icon.isTemplate = true
            icon.size = CGSize(width: 18, height: 18)
            status.button?.image = icon
        } else { status.button?.image = NSImage(systemSymbolName: "square.stack", accessibilityDescription: "SnapDeck") }
        status.button?.toolTip = "SnapDeck"
        setupMenus()
        hotkeys.onPress = { [weak self] command in self?.performCommand(command, trigger: .shortcut) }
        hotkeys.reload()
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name,Notification.Name,SessionBarrier.Reason)] = [
            (NSWorkspace.willSleepNotification,NSWorkspace.didWakeNotification,.sleep),
            (NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification,.displays),
            (NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.sessionDidBecomeActiveNotification,.inactive)
        ]
        for (off,on,reason) in events {
            center.publisher(for: off).sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.barrier.suspend(reason) else { return }
                    self.abortCapture()
                    self.copyToken = UUID()
                    self.sessionGeneration = UUID()
                    self.stopReading()
                    self.invalidateMenu()
                    for panel in self.pins.values { panel.orderOut(nil) }
                }
            }.store(in: &subscriptions)
            center.publisher(for: on).sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.barrier.resume(reason) else { return }
                    self.store.purge()
                    for panel in self.pins.values { panel.orderFrontRegardless() }
                }
            }.store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.delayed != nil { self.abortCapture() }
                    else if !self.capturing && self.deckPanel?.isVisible == true { self.deckChanged() }
                }
            }.store(in: &subscriptions)
        if !prefs.bool(forKey: "started") {
            prefs.set(true, forKey: "started")
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if store.deck.isEmpty { showSettings() } else { showDeck(true) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        barrier.suspend(.termination)
        abortCapture()
        recognition?.cancel()
        hotkeys.unregister()
    }

    func error(_ err: Error) {
        if suspended || err is CancellationError { return }
        if (err as? CaptureError) == .session {
            status?.button?.toolTip = err.localizedDescription
            return
        }
        let alert = NSAlert()
        alert.messageText = "SnapDeck"
        alert.informativeText = err.localizedDescription
        alert.alertStyle = .warning
        let diagnostic = err as? ScrollDiagnostic
        let needsScreen = (err as? CaptureError) == .permission
        if needsScreen {
            alert.addButton(withTitle: tr("Bildschirmaufnahme öffnen","Open Screen Recording"))
            alert.addButton(withTitle: tr("Abbrechen","Cancel"))
        } else if diagnostic != nil {
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: tr("Diagnose kopieren","Copy Diagnostics"))
            if diagnostic?.localOwners.isEmpty == false {
                alert.addButton(withTitle: tr("App-Namen lokal anzeigen","Show App Names Locally"))
            }
        }
        NSApp.activate()
        var answer = alert.runModal()
        if answer == .alertThirdButtonReturn, let diagnostic {
            let names = diagnostic.appLabels { pid in
                guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return nil }
                return app.localizedName
            }
            alert.informativeText += "\n\n" + tr("Bei der Auswahl · nur hier sichtbar","At selection · shown only here") + "\n" + names
            alert.buttons.last?.isHidden = true
            answer = alert.runModal()
        }
        if needsScreen && answer == .alertFirstButtonReturn {
            openPrivacy(.screen,fromError: true)
        } else if answer == .alertSecondButtonReturn, let diagnostic {
            if !diagnostic.copy(to: .general) { NSSound.beep() }
        }
    }

    func notify(_ message: String) {
        noteTask?.cancel()
        note = message
        noteTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.note = nil
        }
    }

    private func endCountdown() {
        if countdownEscape { hotkeys.releaseEscape() }
        countdownEscape = false
        countdown?.close()
        countdown = nil
    }

    private func showCountdown(_ remaining: Int) {
        let control = Countdown(seconds: remaining, escape: countdownEscape) { [weak self] in self?.abortCapture() }
        if let countdown {
            (countdown.contentView as? NSHostingView<Countdown>)?.rootView = control
            return
        }
        let panel = float(control, size: .init(width: 290,height: 62))
        if let screen = NSScreen.screens.first(where: { $0.frame == presentationTarget?.frame }) {
            panel.setFrameOrigin(.init(x: screen.visibleFrame.midX-145, y: screen.visibleFrame.maxY-96))
        }
        countdown = panel
        panel.orderFrontRegardless()
    }

    private func showFocusPrompt(_ selection: CGRect?) {
        endCountdown()
        guard let selection, let screen = NSScreen.screens.first(where: { $0.frame == presentationTarget?.frame }) else { return }
        countdownEscape = hotkeys.reserveEscape()
        let prompt = ScrollFocusPrompt(name: { [weak self] in self?.capture.selectedAppLabel() },
                                       cancel: { [weak self] in self?.abortCapture() })
        let panel = float(prompt,size: ScrollPanelPlacement.size)
        let placement = ScrollPanelPlacement.place(in: screen.visibleFrame,
            avoiding: CGPoint(x: selection.midX,y: selection.midY), selection: selection, pointer: NSEvent.mouseLocation)
        panel.setFrameOrigin(placement.origin)
        countdown = panel
        panel.orderFrontRegardless()
    }

    private func showComparison(_ selection: CGRect, token: UUID) {
        endCountdown()
        guard let screen = NSScreen.screens.first(where: { $0.frame == presentationTarget?.frame }) else {
            abortCapture()
            return
        }
        countdownEscape = hotkeys.reserveEscape()
        let card = ScrollComparisonPrompt(approve: { [weak self] in self?.capture.respondToComparison(token,approve: true) },
                                          cancel: { [weak self] in self?.capture.respondToComparison(token,approve: false) })
        let panel = float(card,size: ScrollPanelPlacement.size)
        let location = ScrollPanelPlacement.place(in: screen.visibleFrame,
            avoiding: CGPoint(x: selection.midX,y: selection.midY), selection: selection, pointer: NSEvent.mouseLocation)
        panel.setFrameOrigin(location.origin)
        countdown = panel
        panel.orderFrontRegardless()
    }

    func abortCapture() {
        endCountdown()
        delayed?.cancel()
        delayed = nil
        capture.cancel()
        scroll?.stop()
        scroll = nil
        capturing = false
        deckChanged()
    }

    func begin(_ mode: CaptureMode, on chosen: DisplayTarget? = nil, trigger: CaptureTrigger = .menu) {
        guard !suspended, !capturing, scroll == nil, NSApp.modalWindow == nil else { return }
        guard let target = chosen ?? DisplayTarget.atPointer(), target.valid(in: DisplayTarget.connected()) else {
            error(CaptureError.display)
            return
        }
        status?.button?.toolTip = "SnapDeck"
        presentationTarget = target
        capturing = true
        lastMode = mode
        lastTarget = chosen
        deckPanel?.orderOut(nil)
        capture.comparisonPrompt = { [weak self] in self?.showComparison($0,token: $1) }
        capture.focusPrompt = { [weak self] in self?.showFocusPrompt($0) }
        capture.includeCursor = prefs.bool(forKey: "cursor")
        let delay = min(max(prefs.integer(forKey: "delay"), 0), 10)
        delayed = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                if delay > 0 {
                    countdownEscape = hotkeys.reserveEscape()
                    for remaining in (1...delay).reversed() {
                        showCountdown(remaining)
                        try await Task.sleep(for: .seconds(1))
                    }
                    endCountdown()
                }
                try await Task.sleep(for: .milliseconds(160))
            } catch { return }
            guard capturing else { return }
            delayed = nil
            guard !suspended, target.valid(in: DisplayTarget.connected()) else {
                abortCapture()
                if !suspended { error(CaptureError.display) }
                return
            }
            capture.start(mode, displayID: target.id, trigger: trigger) { [weak self] result in
                guard let self else { return }
                self.capturing = false
                do {
                    if let shot = try result.get() {
                        if shot.mode == .scroll {
                            self.scroll = ScrollSession(owner: self, initial: shot.image, capturedAt: shot.capturedAt, date: shot.date)
                            self.scroll?.present()
                        } else { self.accept(shot) }
                    } else { self.deckChanged() }
                } catch {
                    if (error as? CaptureError) != .session { self.deckChanged() }
                    self.error(error)
                }
            }
        }
    }

    func accept(_ result: CaptureResult, open: Bool = false) {
        expanded = false
        let shot: Shot
        do { shot = try store.insert(result) } catch { self.error(error); return }
        presentAccepted(shot,open: open)
    }

    func presentAccepted(_ shot: Shot,open: Bool) {
        if shot.mode == .text { recognize(shot) }
        if shot.mode == .measure || shot.mode == .color {
            shot.doc.selectTool(shot.mode.rawValue)
            if shot.mode == .color, shot.doc.scene.source.width == 1, shot.doc.scene.source.height == 1,
               let sample = try? CanvasSample.read(from: shot.doc.scene.source, at: .zero) {
                shot.doc.sampledHex = sample.hex
                shot.doc.message = "sRGB " + sample.hex
            }
            edit(shot)
        } else if open || prefs.bool(forKey: "autoEdit") { edit(shot) }
    }

    func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = tr("Ordner wählen", "Choose Folder")
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let identity = try Destination.identity(url)
            prefs.set(url,forKey: "folder")
            prefs.set(identity,forKey: "folderIdentity")
            objectWillChange.send()
            return url
        }
        catch { self.error(error); return nil }
    }

    func openImages(overlay: Shot? = nil, stitch: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png,.jpeg,.tiff,.heic,.gif,.bmp]
        panel.allowsMultipleSelection = overlay == nil
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls, overlay: overlay, stitch: stitch)
    }

    func importFiles(_ urls: [URL], overlay: Shot? = nil, stitch: Bool = false) {
        guard !suspended else { return }
        guard overlay?.doc.pendingRegion == nil else { error(CanvasError.pendingRegion); return }
        let overlayRevision = overlay?.doc.revision
        guard !importing else { error(DeckFailure.busy); return }
        importing = true
        let generation = sessionGeneration
        Task {
            defer { importing = false }
            do {
                guard urls.count <= 30 else { throw DeckFailure.tooLarge }
                let ordered = stitch ? urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } : urls
                var stack = Stitcher()
                for url in ordered {
                    let image = try await Task.detached(priority: .userInitiated) { try ImageIOService.read(url) }.value
                    guard generation == sessionGeneration, !suspended else { return }
                    if let overlay {
                        guard overlay.doc.revision == overlayRevision else { throw DeckFailure.expired }
                        guard try store.overlay(image,on: overlay) else { throw DeckFailure.tooLarge }
                        return
                    }
                    if stitch { try stack.add(image) }
                    else { accept(.init(image: image, mode: .region), open: url == ordered.last) }
                }
                if stitch { accept(.init(image: try stack.output(), mode: .scroll), open: true) }
            } catch { self.error(error) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) { importFiles(urls) }

    func copy(_ item: Shot) {
        guard !suspended else { return }
        guard !copying else { error(DeckFailure.busy); return }
        do {
            let clipboardRevision = NSPasteboard.general.changeCount
            let frame = try store.render(item)
            let revision = item.doc.revision
            let token = UUID()
            copyToken = token
            copying = true
            Task {
                defer { copying = false }
                do {
                    let png = try await Task.detached(priority: .userInitiated) { try ImageIOService.clipboardPNG(frame) }.value
                    guard copyToken == token, clipboardRevision == NSPasteboard.general.changeCount,
                          item.doc.revision == revision, item.doc.pendingRegion == nil,
                          store.isLive(item) else { return }
                    try ImageIOService.copyPNG(png)
                    notify(tr("Kopiert", "Copied"))
                } catch { self.error(error) }
            }
        } catch { self.error(error) }
    }

    func save(_ items: [Shot], as ask: Bool = false) {
        guard !suspended, let first = items.first else { return }
        guard !saving else { error(DeckFailure.busy); return }
        let generation = sessionGeneration
        let revisions = items.map { $0.doc.revision }
        guard items.allSatisfy({ $0.doc.pendingRegion == nil }) else { error(CanvasError.pendingRegion); return }
        let requestedFormat = format
        var target: URL?
        var root: URL?
        if ask {
            let panel = NSSavePanel()
            let ext = Destination.format(requestedFormat,masked: first.doc.hasRedactions)
            panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .png]
            panel.nameFieldStringValue = Destination.filename(ext, date: first.date)
            panel.directoryURL = folder
            NSApp.activate()
            guard panel.runModal() == .OK else { return }
            target = panel.url
        } else {
            if let folder, (try? Destination.check(folder)) != nil { root = folder }
            else { root = chooseFolder() }
            guard root != nil else { return }
        }
        let outputs: [ImageIOService.ApprovedOutput]
        do {
            guard !ask || (items.count == 1 && target != nil) else { throw DeckFailure.folder }
            outputs = try items.map { item in
                let ext = Destination.format(requestedFormat,masked: item.doc.hasRedactions)
                guard let url = target ?? root?.appendingPathComponent(Destination.filename(ext,date: item.date))
                else { throw DeckFailure.folder }
                guard Destination.matches(url,format: ext) else { throw DeckFailure.wrongType }
                let approved = try ImageIOService.ApprovedOutput(url,allowReplacement: ask)
                guard ask || approved.directoryIdentity == prefs.string(forKey: "folderIdentity") else { throw DeckFailure.folder }
                return approved
            }
        } catch { self.error(error); return }
        saving = true
        Task {
            defer { saving = false; finishPendingQuit() }
            var count = 0
            do {
                for (index,item) in items.enumerated() {
                    let output = outputs[index]
                    @MainActor func current() -> Bool {
                        generation == sessionGeneration && !suspended && store.isLive(item) &&
                        item.doc.revision == revisions[index] && item.doc.pendingRegion == nil
                    }
                    guard current() else { throw DeckFailure.expired }
                    let frame = try store.render(item)
                    let prepared = try await Task.detached(priority: .userInitiated) {
                        try ImageIOService.prepare(frame,for: output)
                    }.value
                    try prepared.commit(ifCurrent: current)
                    count += 1
                }
                notify(tr("Gesichert", "Saved") + (count > 1 ? " × \(count)" : ""))
            } catch { self.error(error) }
        }
    }

    func stopReading() {
        recognition?.cancel()
        recognition = nil
        readingID = nil
        let prior = reading
        reading = nil
        prior?.close()
    }

    func recognize(_ item: Shot) {
        guard store.isLive(item), !suspended else { return }
        stopReading()
        readingID = item.id
        let rev = item.doc.revision
        do {
            let frame = try store.render(item)
            let state = Readout()
            state.canCopy = { [weak self,weak item] in
                guard let self, let item else { return false }
                return !self.suspended && self.readingID == item.id && self.store.isLive(item)
                    && item.doc.revision == rev && item.doc.pendingRegion == nil
            }
            reading = window(item.mode == .text ? CaptureMode.text.command : tr("Text und QR-Codes", "Text and QR Codes"),
                             size: CGSize(width: 520, height: 360), view: ReadoutView(state: state))
            (reading as? CloseWindow)?.onClose = { [weak self] in
                self?.recognition?.cancel()
                self?.recognition = nil
                self?.readingID = nil
                self?.reading = nil
            }
            recognition = Task { [weak self, weak item] in
                do {
                    let text = try await Recognition.scan(frame)
                    guard !Task.isCancelled, let item, self?.store.isLive(item) == true, self?.readingID == item.id, rev == item.doc.revision else { return }
                    state.result = text
                } catch { if !Task.isCancelled { state.problem = error.localizedDescription } }
            }
        } catch { self.error(error) }
    }
}
