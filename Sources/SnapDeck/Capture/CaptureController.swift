import AppKit
import ScreenCaptureKit

enum CaptureError: LocalizedError {
    case permission, session, display, window, scroll, size, busy

    var errorDescription: String? {
        switch self {
        case .permission:
            return tr("Bitte SnapDeck in Systemeinstellungen › Datenschutz & Sicherheit › Bildschirmaufnahme erlauben und bei Bedarf neu starten. Import und Editor bleiben verfügbar.",
                      "Allow SnapDeck in System Settings › Privacy & Security › Screen Recording and restart if required. Import and editing remain available.")
        case .session:
            return tr("Aufnahme nur in einer aktiven, entsperrten Sitzung möglich.",
                      "Capture requires an active, unlocked session.")
        case .display:
            return tr("Anzeige nicht verfügbar oder geändert. Bitte erneut auswählen.",
                      "Display changed or unavailable. Please select again.")
        case .window:
            return tr("Das Fenster wurde verschoben, geändert oder geschlossen. Bitte erneut auswählen.",
                      "The window moved, changed or closed. Please select again.")
        case .scroll:
            return tr("S6 · Die Scrollserie wurde unterbrochen. Bitte das bisherige Teilbild prüfen.",
                      "S6 · Scrolling capture was interrupted. Check the partial image.")
        case .size:
            return tr("Bildgröße ungültig oder zu groß. Bitte eine kleinere Fläche wählen.",
                      "Invalid or oversized image. Please select a smaller area.")
        case .busy:
            return tr("Eine Aufnahme läuft bereits.", "A capture is already in progress.")
        }
    }
}

private struct CaptureDisplay: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let quartzFrame: CGRect
    let scale: CGFloat
    let rotation: Double

    @MainActor
    init?(_ screen: NSScreen) {
        guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
              CGDisplayIsActive(id) != 0, CGDisplayIsAsleep(id) == 0,
              CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
        self.id = id
        frame = screen.frame
        quartzFrame = CGDisplayBounds(id)
        scale = screen.backingScaleFactor
        rotation = CGDisplayRotation(id)
    }

    var pixels: CGSize {
        CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
    }

    @MainActor
    func validate() throws {
        guard NSScreen.screens.contains(where: { CaptureDisplay($0) == self }) else { throw CaptureError.display }
    }
}

private struct ScrollArea {
    let display: CaptureDisplay
    let plan: ScrollWindowPlan
    let manual: ManualScrollGate
    var binding: ScrollTarget { plan.target }
    var window: CaptureWindow { binding.quartz }
    let source: CGRect
    let size: CGSize
    let started: ContinuousClock.Instant
    let date: Date
    let app: NSRunningApplication

    var target: CGRect { binding.region }

    @MainActor
    func visible(front: pid_t?) -> Bool {
        guard started.duration(to: .now) < .seconds(180), app.isActive, !app.isTerminated,
              app.processIdentifier == window.owner, front == window.owner,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else { return false }
        guard let records = ScrollWindowRecord.frontThroughTarget(window.id,in: rows) else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        // This is eligibility to *request* the next frame, never permission to
        // store one. Only the manual gate can admit a new image.
        guard (try? plan.refreshed(records: records,windows: [binding.shareable],front: front,ownPID: own)) != nil else {
            manual.trace.record(.monitor,records,front: front)
            return false
        }
        return true
    }

    static func records() -> [ScrollWindowRecord?] {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                              kCGNullWindowID) as? [[String:Any]]
        return rows?.map { ScrollWindowRecord($0) } ?? [nil]
    }
}

enum CaptureChoice {
    case area(CGRect, CaptureMode)
    case window(CaptureWindow,CGPoint)
    case cancel
}

@MainActor
final class CaptureController: NSObject {
    typealias Completion = (Result<CaptureResult?, Error>) -> Void
    var includeCursor = false
    private var request = CaptureRequest<Completion>()
    private var initiatingPID: pid_t?
    private var focusTransition: ScrollFocus?
    var focusPrompt: ((CGRect?) -> Void)?
    var comparisonPrompt: ((CGRect,UUID) -> Void)?
    private var approval: ScrollApproval?
    var waitingForComparison: Bool { approval != nil }
    func respondToComparison(_ token: UUID, approve: Bool) {
        let id = session
        approval?.respond(approve,token: token,request: id)
    }

    func permitsScrollActivation(_ pid: pid_t) -> Bool {
        pid == scrollOwner || (approval?.focus.permits(pid) == true && pid == ownPID)
    }

    func interruption(at stage: ScrollTrace.Stage) -> ScrollDiagnostic {
        guard let trace = scroll?.manual.trace else {
            return ScrollDiagnostic.interruption(at: stage)
        }
        trace.mark(stage)
        return trace.failure(.interrupted)
    }

    var monitorFailure: ScrollDiagnostic? {
        guard let scroll else { return nil }
        let front = frontPID
        scroll.manual.trace.record(.monitor,ScrollArea.records(),front: front)
        return scroll.manual.trace.failure(front == scroll.window.owner ? .covered : .inactive)
    }
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var allowedFocus: ScrollFocus? {
        if let approval { return approval.focus }
        if let focusTransition { return focusTransition }
        guard overlay?.selectingScroll == true, let initiatingPID else { return nil }
        return ScrollFocus(initiator: initiatingPID, ownPID: ownPID)
    }
    private var session: UUID? { request.id }
    private var task: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var overlay: CapturePanel?
    private var scroll: ScrollArea?
    private var requestedPermission = false

    func start(_ mode: CaptureMode, displayID: CGDirectDisplayID? = nil,
               trigger: CaptureTrigger = .menu, completion: @escaping Completion) {
        guard let id = request.reserve(completion) else { return completion(.failure(CaptureError.busy)) }
        endScroll()
        let state = Self.sessionState
        guard state.active else { finish(.failure(CaptureError.session)); return }
        initiatingPID = state.foreground
        let screens = NSScreen.screens
        let choices = screens.compactMap { screen -> CaptureScreenChoice? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return CaptureScreenChoice(id: number.uint32Value, frame: screen.frame)
        }
        let selected = CaptureScreenChoice.select(choices, requested: displayID,
                                                   pointer: displayID == nil ? NSEvent.mouseLocation : nil)
        guard let selected, let screen = screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == selected
        }), let display = CaptureDisplay(screen) else { finish(.failure(CaptureError.display)); return }
        if !CGPreflightScreenCaptureAccess() {
            if !requestedPermission {
                requestedPermission = true
                _ = CGRequestScreenCaptureAccess()
            }
            guard session == id else { return }
            guard CGPreflightScreenCaptureAccess() else { finish(.failure(CaptureError.permission)); return }
        }
        begin(display, id: id) { [self] id in
            let content = try await available(on: display)
            let windows = candidates(content, display)
            // Freeze only IDs, owners and geometry. No titles or AX access.
            let records = ScrollArea.records()
            let shareable = scrollWindows(content)
            let timestamp = ContinuousClock.now
            let date = Date()
            let image = try await snapshot(content, on: display, area: nil, cursor: mode != .scroll && includeCursor)
            try validate(display)
            guard session == id else { return }
            if mode == .display {
                finish(.success(CaptureResult(image: image, mode: .display, capturedAt: timestamp, date: date)))
                return
            }
            let refreshed = try await available(on: display)
            guard session == id else { return }
            let afterFreeze = candidates(refreshed,display)
            let panel = CapturePanel(frame: display.frame, image: image, mode: mode,
                                     windows: windows, trigger: trigger,
                                     scrollWindows: ScrollWindowPlan.guides(records: records,windows: shareable,
                                                                            display: display.quartzFrame,ownPID: ownPID)) { [weak self] choice in
                guard let self, self.session == id else { return }
                if case .window(let selected,let point) = choice, !selected.isFront(at: point,in: afterFreeze) {
                    self.finish(.failure(CaptureError.window))
                    return
                }
                self.accept(choice, image: image, display: display, trigger: trigger, records: records, windows: shareable, capturedAt: timestamp, date: date)
            }
            overlay = panel
            panel.present()
        }
    }

    // A single step, either manual or during an explicitly armed, visible session.
    func nextScrollFrame(completion: @escaping Completion) {
        guard let id = request.reserve(completion) else { return completion(.failure(CaptureError.busy)) }
        guard let area = scroll else { finish(.failure(CaptureError.scroll)); return }
        initiatingPID = area.window.owner
        begin(area.display, id: id) { [self] id in
            let frame = try await manualFrame(area,first: false,frozen: nil,id: id)
            guard session == id else { return }
            finish(.success(CaptureResult(image: frame,mode: .scroll)))
        }
    }

    var scrollFrame: CGRect? {
        guard let scroll else { return nil }
        return CGRect(x: scroll.display.frame.minX + scroll.source.minX,
                      y: scroll.display.frame.maxY - scroll.source.maxY,
                      width: scroll.source.width, height: scroll.source.height)
    }

    var scrollCenter: CGPoint? {
        scrollFrame.map { CGPoint(x: $0.midX,y: $0.midY) }
    }

    var scrollOwner: pid_t? { scroll?.window.owner }

    // Only the explicit reveal button resolves this local label.
    func selectedAppLabel() -> String? {
        guard let area = scroll, !area.app.isTerminated, area.app.processIdentifier == area.window.owner else { return nil }
        return area.app.localizedName
    }

    var scrollDisplayID: CGDirectDisplayID? { scroll?.display.id }

    var scrollSessionPermitted: Bool {
        Self.sessionState.active && CGPreflightScreenCaptureAccess()
    }

    var scrollTargetVisible: Bool {
        guard let area = scroll, (try? area.display.validate()) != nil else { return false }
        if let approval {
            return approval.request == session && approval.focus.permits(frontPID) && !area.app.isTerminated
        }
        return area.visible(front: frontPID)
    }

    func endScroll() { scroll = nil }

    func cancel() {
        endScroll()
        finish(.success(nil))
    }

    private var frontPID: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    private static var sessionState: CaptureSessionState {
        let unavailable = CaptureSessionState(onConsole: false, loggedIn: false, foreground: nil, protectedUI: true)
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any],
              let app = NSWorkspace.shared.frontmostApplication, app.isActive, !app.isTerminated,
              let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return unavailable }
        // Some systems keep the old foreground app while the login UI covers it.
        let protectedApps = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]
        let pids = Set(protectedApps.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .map(\.processIdentifier))
        let protectedUI = protectedApps.contains(app.bundleIdentifier ?? "") || entries.contains { row in
            guard let owner = row[kCGWindowOwnerPID as String] as? pid_t, pids.contains(owner) else { return false }
            guard let layer = row[kCGWindowLayer as String] as? Int else { return true }
            return layer >= Int(CGWindowLevelForKey(.normalWindow))
        }
        return CaptureSessionState(onConsole: info[kCGSessionOnConsoleKey] as? Bool == true,
                                   loggedIn: info[kCGSessionLoginDoneKey] as? Bool == true,
                                   foreground: app.processIdentifier, protectedUI: protectedUI)
    }

    private func validate(_ display: CaptureDisplay) throws {
        try Task.checkCancellation()
        let state = Self.sessionState
        guard state.active else { throw CaptureError.session }
        let access = CGPreflightScreenCaptureAccess()
        let active = (try? display.validate()) != nil
        let expected = allowedFocus?.permits(state.foreground) == true ? state.foreground : initiatingPID
        guard state.permits(initiator: expected, access: access, displayActive: active) else {
            if !access { throw CaptureError.permission }
            if !active { throw CaptureError.display }
            if scroll != nil || allowedFocus != nil { throw ScrollSelectionError.inactive }
            throw CancellationError()
        }
    }

    private func begin(_ display: CaptureDisplay, id: UUID,
                       action: @escaping @MainActor (UUID) async throws -> Void) {
        guard session == id else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(interrupted(_:)), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        task = Task {
            do {
                try self.validate(display)
                try await action(id)
            } catch {
                if self.session == id { self.finish(.failure(error)) }
            }
        }
        watchdog = Task { [weak self] in
            let started = ContinuousClock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                guard let self, self.session == id else { return }
                do {
                    try self.validate(display)
                    if started.duration(to: .now) >= .seconds(180) { self.cancel() }
                } catch {
                    if self.session == id { self.finish(.failure(error)) }
                    return
                }
            }
        }
    }

    @objc private func interrupted(_ note: Notification) {
        if note.name == NSWorkspace.didActivateApplicationNotification,
           let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            let pid = app.processIdentifier
            if allowedFocus?.permits(pid) == true || pid == initiatingPID { return }
            if scroll != nil { finish(.failure(ScrollSelectionError.inactive)); return }
        }
        cancel()
    }

    private func finish(_ result: Result<CaptureResult?, Error>) {
        guard let id = session, let callback = request.take(id) else { return }
        if focusTransition != nil || approval != nil { focusPrompt?(nil) }
        approval = nil
        focusTransition = nil
        initiatingPID = nil
        // The successful worker is also the synchronous caller of the
        // completion. Cancelling it here cancels Stitcher.add(first) as well.
        // On interruption only, stop outstanding work before returning.
        if case .success(.some) = result { scroll?.manual.trace.mark(.delivery) }
        else { task?.cancel() }
        task = nil
        if let watchdog {
            watchdog.cancel()
            self.watchdog = nil
            NSWorkspace.shared.notificationCenter.removeObserver(self)
            NotificationCenter.default.removeObserver(self)
        }
        overlay?.dismiss()
        overlay = nil
        if case .failure(let error) = result {
            let trace = scroll?.manual.trace
            endScroll()
            if error is CancellationError, let trace {
                callback(.failure(trace.failure(.interrupted)))
                return
            }
            if let reason = error as? ScrollSelectionError, let trace {
                callback(.failure(trace.failure(reason)))
                return
            }
        }
        callback(result)
    }

    private func accept(_ choice: CaptureChoice, image: CGImage, display: CaptureDisplay, trigger: CaptureTrigger,
                        records: [ScrollWindowRecord?], windows: [CaptureWindow],
                        capturedAt: ContinuousClock.Instant, date: Date) {
        switch choice {
        case .cancel:
            cancel()
        case .window(let selected,let point):
            overlay?.dismiss()
            overlay = nil
            guard let id = session else { return }
            task = Task {
                do {
                    let content = try await available(on: display)
                    guard selected.isFront(at: point,in: candidates(content,display)),
                          let window = content.windows.first(where: { $0.windowID == selected.id })
                    else { throw CaptureError.window }
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    let scale = CGFloat(filter.pointPixelScale)
                    let size = CGSize(width: (filter.contentRect.width * scale).rounded(),
                                      height: (filter.contentRect.height * scale).rounded())
                    let result = try await screenshot(filter, on: display, size: size, source: nil, cursor: includeCursor)
                    let after = try await available(on: display)
                    guard session == id, selected.isFront(at: point,in: candidates(after,display)) else { throw CaptureError.window }
                    finish(.success(CaptureResult(image: result, mode: .window)))
                } catch {
                    if session == id { finish(.failure(error)) }
                }
            }
        case .area(let rect, let mode):
            // Resolve the intended window before dismissing the nonactivating
            // surface. Resigning key can synchronously change the front PID.
            guard session != nil else { return }
            do {
                try Task.checkCancellation()
                let geometry = CaptureGeometry(frame: CGRect(origin: .zero, size: display.frame.size),
                                               pixels: CGSize(width: image.width, height: image.height))
                guard let pixels = geometry.pixelRect(for: rect) else { throw CaptureError.size }
                if mode == .scroll {
                    let source = geometry.sourceRect(pixels)
                    let region = source.offsetBy(dx: display.quartzFrame.minX, dy: display.quartzFrame.minY)
                    let plan: ScrollWindowPlan
                    do {
                        let handoff = try ScrollWindowPlan.nominate(region: region,records: records,windows: windows,
                                                                   initiator: initiatingPID,ownPID: ownPID)
                        plan = handoff.plan
                        focusTransition = handoff.focus
                    } catch let reason as ScrollSelectionError {
                        let trace = ScrollTrace(region: region,ownPID: ownPID,target: nil,front: initiatingPID,trigger: trigger)
                        trace.record(.selection,records,front: initiatingPID,shareable: windows)
                        throw trace.failure(reason)
                    }
                    overlay?.dismiss()
                    overlay = nil
                    guard session != nil else { return }
                    try validate(display)
                    let trace = ScrollTrace(region: region,ownPID: ownPID,target: plan.target.quartz,front: initiatingPID,trigger: trigger)
                    trace.record(.selection,records,front: initiatingPID,shareable: windows)
                    trace.record(.orderOut,ScrollArea.records(),front: frontPID)
                    guard pixels.width <= 8192, pixels.height <= 8192, pixels.width * pixels.height <= 8_388_608
                    else { throw Stitcher.Failure.frameSize }
                    let preview = plan.requiresComparison ? CaptureGeometry.copyPixels(pixels,from: image) : nil
                    guard let app = NSRunningApplication(processIdentifier: plan.target.quartz.owner),
                          let id = session else { throw ScrollSelectionError.changed }
                    let area = ScrollArea(display: display, plan: plan, manual: ManualScrollGate(plan: plan,trace: trace),
                                          source: source, size: pixels.size, started: capturedAt, date: date, app: app)
                    startManual(area, preview: preview, id: id)
                    return
                }
                overlay?.dismiss()
                overlay = nil
                guard session != nil else { return }
                try validate(display)
                let output: CGImage
                if mode == .display { output = image }
                else if let cropped = CaptureGeometry.copyPixels(pixels, from: image) { output = cropped }
                else { throw CaptureError.size }
                try validate(display)
                finish(.success(CaptureResult(image: output, mode: mode, capturedAt: capturedAt, date: date)))
            } catch { finish(.failure(error)) }
        }
    }

    private func startManual(_ area: ScrollArea, preview: CGImage?, id: UUID) {
        scroll = area
        guard focusTransition?.target == area.window.owner else {
            finish(.failure(ScrollSelectionError.changed))
            return
        }
        task = Task {
            do {
                // Let AppKit finish dispatching mouseUp and resign the nonactivating panel.
                try await Task.sleep(for: .milliseconds(50))
                let deadline = ContinuousClock.now + .seconds(15)
                var prompting = false
                while focusTransition?.ready(frontPID, active: area.app.isActive) != true {
                    try validate(area.display)
                    guard !area.app.isTerminated else { throw ScrollSelectionError.changed }
                    guard ContinuousClock.now < deadline else { throw ScrollSelectionError.inactive }
                    if !prompting {
                        focusPrompt?(scrollFrame)
                        prompting = true
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                try validate(area.display)
                guard session == id else { return }
                initiatingPID = area.window.owner
                focusTransition = nil
                if prompting { focusPrompt?(nil) }
                area.manual.trace.record(.focus,ScrollArea.records(),front: frontPID)
                let first = try await manualFrame(area,first: true,frozen: preview,id: id)
                guard session == id else { return }
                finish(.success(CaptureResult(image: first, mode: .scroll,capturedAt: area.started,date: area.date)))
            } catch {
                if session == id { finish(.failure(error)) }
            }
        }
    }

    private func awaitApproval(_ area: ScrollArea,id: UUID) async throws {
        let trace = area.manual.trace
        trace.mark(.authorization)
        guard let comparisonPrompt, let rect = scrollFrame, session == id else { throw ScrollSelectionError.staleRequest }
        let ticket = ScrollApproval(request: id,target: area.window.owner,own: ownPID)
        approval = ticket
        defer {
            if approval?.token == ticket.token {
                focusPrompt?(nil)
                approval = nil
            }
        }
        comparisonPrompt(rect,ticket.token)
        var promptAt: ContinuousClock.Instant?
        while true {
            try await Task.sleep(for: .milliseconds(50))
            guard session == id, approval?.token == ticket.token else { throw ScrollSelectionError.staleRequest }
            try validate(area.display)
            guard !area.app.isTerminated else { throw ScrollSelectionError.changed }
            let front = frontPID
            let phase = try approval?.poll(request: id,front: front,active: area.app.isActive)
            switch phase {
            case .waiting: continue
            case .dismiss:
                trace.record(.approved,ScrollArea.records(),front: front)
                focusPrompt?(nil)
                promptAt = .now + .milliseconds(350)
            case .restoring:
                trace.mark(.focusReturn)
                if let time = promptAt, ContinuousClock.now >= time {
                    promptAt = nil
                    focusPrompt?(rect)
                }
            case .ready:
                trace.record(.focusReturn,ScrollArea.records(),front: front)
                return
            case nil: throw ScrollSelectionError.staleRequest
            }
        }
    }

    private func manualFrame(_ area: ScrollArea, first: Bool, frozen: CGImage?, id: UUID) async throws -> CGImage {
        var ready: SCShareableContent?
        return try await area.manual.frame(first: first,frozen: frozen,sample: { stage in
            let content = try await available(on: area.display)
            guard session == id, area.app.isActive, !area.app.isTerminated,
                  area.started.duration(to: .now) < .seconds(180) else { throw ScrollSelectionError.inactive }
            let windows = scrollWindows(content)
            let rows = ScrollArea.records()
            let front = frontPID
            area.manual.trace.record(stage,rows,front: front,shareable: windows)
            let current = try area.plan.refreshed(records: rows,windows: windows,front: front,ownPID: ownPID)
            ready = content
            return current
        },authorize: {
            try await awaitApproval(area,id: id)
            return true
        },isolated: {
            guard let ready, session == id else { throw ScrollSelectionError.staleRequest }
            return try await snapshot(ready,on: area.display,area: area,cursor: false)
        },visible: {
            guard let ready, session == id, area.manual.comparisonAllowed else { throw ScrollSelectionError.staleRequest }
            return try await snapshot(ready,on: area.display,area: area,cursor: false,comparison: true)
        })
    }

    private func scrollWindows(_ content: SCShareableContent) -> [CaptureWindow] {
        content.windows.compactMap { window in
            guard window.isOnScreen, window.windowLayer == 0,
                  let owner = window.owningApplication?.processID, owner != ownPID else { return nil }
            return CaptureWindow(id: window.windowID, owner: owner, frame: window.frame)
        }
    }

    private func available(on display: CaptureDisplay) async throws -> SCShareableContent {
        try validate(display)
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try validate(display)
        return content
    }

    private func candidates(_ content: SCShareableContent, _ display: CaptureDisplay) -> [CaptureWindow] {
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                               kCGNullWindowID) as? [[String: Any]]) ?? []
        var byID: [CGWindowID: CaptureWindow] = [:]
        for window in content.windows where window.isOnScreen && window.windowLayer == 0 {
            guard let owner = window.owningApplication,
                  owner.processID != ProcessInfo.processInfo.processIdentifier,
                  window.frame.intersects(display.quartzFrame) else { continue }
            let local = CaptureGeometry.localWindow(window.frame, on: display.quartzFrame)
            byID[window.windowID] = CaptureWindow(id: window.windowID, owner: owner.processID, frame: local)
        }
        return order.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, let candidate = byID[id],
                  info[kCGWindowOwnerPID as String] as? pid_t == candidate.owner,
                  (info[kCGWindowAlpha as String] as? Double) != 0 else { return nil }
            return candidate
        }
    }

    private func snapshot(_ content: SCShareableContent, on display: CaptureDisplay,
                          area: ScrollArea?, cursor: Bool, comparison: Bool = false) async throws -> CGImage {
        if comparison && area?.manual.comparisonAllowed != true { throw ScrollSelectionError.staleRequest }
        guard let source = content.displays.first(where: { $0.displayID == display.id })
        else { throw CaptureError.display }
        let pid = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == pid }
        let filter: SCContentFilter
        if let area, !comparison {
            guard let window = content.windows.first(where: {
                $0.windowID == area.window.id && $0.owningApplication?.processID == area.window.owner
                    && $0.isOnScreen && $0.windowLayer == 0 && $0.frame == area.binding.shareable.frame
            }) else { throw ScrollSelectionError.changed }
            filter = SCContentFilter(display: source, including: [window])
        } else if ownApps.isEmpty {
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == pid }
            filter = SCContentFilter(display: source, excludingWindows: ownWindows)
        } else {
            filter = SCContentFilter(display: source, excludingApplications: ownApps, exceptingWindows: [])
        }
        return try await screenshot(filter, on: display, size: area?.size ?? display.pixels,
                                    source: area?.source, cursor: cursor, isolate: area != nil && !comparison)
    }

    private func screenshot(_ filter: SCContentFilter, on display: CaptureDisplay, size: CGSize, source: CGRect?, cursor: Bool, isolate: Bool = false) async throws -> CGImage {
        guard CaptureGeometry.validSize(size) else { throw CaptureError.size }
        let config = SCStreamConfiguration()
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        // Display-bound filters include child windows by default. Keep the
        // admitted frame limited to the bound window even when a popup opens.
        if #available(macOS 14.2, *), isolate { config.includeChildWindows = false }
        config.showsCursor = cursor
        config.colorSpaceName = CGColorSpace.sRGB
        if let source { config.sourceRect = source }
        try validate(display)
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try validate(display)
        guard image.width == config.width, image.height == config.height else { throw CaptureError.size }
        return image
    }
}

// Runs the production request/worker/finish path without display access,
// observers or a panel. Only synthetic tests and the packaged self-test use it.
extension CaptureController {
    @MainActor func syntheticDelivery(_ image: CGImage, completion: @escaping Completion) async {
        guard let id = request.reserve(completion) else { return }
        let work = Task { @MainActor in
            guard session == id else { return }
            finish(.success(CaptureResult(image: image,mode: .scroll)))
        }
        task = work
        await work.value
    }
}
