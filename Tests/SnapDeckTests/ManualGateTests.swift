import AppKit
import Testing
@testable import SnapDeck

@MainActor struct ManualGateTests {
    private let box = CGRect(x: 0,y: 0,width: 1024,height: 800)
    private var target: CaptureWindow { .init(id: 5,owner: 40,frame: box) }
    private var row: ScrollWindowRecord { .init(window: target) }
    private var region: CGRect { box.insetBy(dx: 160,dy: 180) }
    private var layer: ScrollWindowRecord { .init(window: .init(id: 31,owner: 91,frame: box),layer: 25) }
    private var resized: ScrollWindowRecord { .init(window: .init(id: 31,owner: 91,frame: box.insetBy(dx: 1,dy: 1)),layer: 25) }
    private var helper: ScrollWindowRecord { .init(window: .init(id: 32,owner: 40,frame: CGRect(x: 240,y: 300,width: 60,height: 32))) }

    private func image(_ covered: Bool = false) throws -> CGImage {
        let c = try #require(CGContext(data: nil,width: 704,height: 440,bitsPerComponent: 8,bytesPerRow: 2816,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(gray: 1,alpha: 1)
        c.fill(box)
        if covered { c.setFillColor(gray: 0,alpha: 1); c.fill(CGRect(x: 175,y: 160,width: 1,height: 1)) }
        return try #require(c.makeImage())
    }

    private func plan(_ rows: [ScrollWindowRecord]) throws -> ScrollWindowPlan {
        try ScrollWindowPlan(region: region,records: rows,windows: [target],foreground: 40,ownPID: 20)
    }

    private func gate(_ original: ScrollWindowPlan) -> ManualScrollGate {
        ManualScrollGate(plan: original,trace: ScrollTrace(region: region,ownPID: 20,target: target,front: 40))
    }

    @Test func buildSixS2ZReproductionsNowCheckCurrentPixels() async throws {
        for (before,after) in [([row],[layer,row]),([layer,row],[resized,row]),([row],[helper,row])] {
            let original = try plan(before)
            #expect(throws: ScrollSelectionError.covered) {
                try original.verify(records: after,windows: [target],ownPID: 20)
            }
            let check = gate(original)
            let isolated = try image()
            var prompts = 0, references = 0
            let result = try await check.frame(first: true,frozen: isolated,sample: { stage in
                check.trace.record(stage,after,front: 40,shareable: [target])
                return try original.refreshed(records: after,windows: [target],front: 40,ownPID: 20)
            },authorize: { prompts += 1; return true },isolated: { isolated },visible: {
                references += 1
                return try image()
            })
            #expect(result === isolated && prompts == 1 && references == 1)
            #expect(!ScrollWindowRecord.visibleTarget(target,region: region,in: after,foreground: 40,ownPID: 20))
            do {
                _ = try await check.frame(first: false,frozen: nil,sample: { _ in try plan(after) },
                    authorize: { prompts += 1; return true },isolated: { isolated },visible: { references += 1; return try image(true) })
                Issue.record("Covered frame accepted")
            } catch let reason as ScrollSelectionError {
                #expect(reason == (after.first?.layer == 0 ? .helperPixels : .layerPixels))
                #expect(check.trace.failure(reason).report.contains("stage=liveComparison"))
            }
            #expect(prompts == 1 && references == 2)
        }
    }

    @Test func transientAndLateLayersCanSettleWithoutUsingStaleFrame() async throws {
        let clean = try plan([row]), pending = try plan([layer,row])
        var reads = 0, prompts = 0, references = 0, samples = 0
        let image = try image()
        let result = try await gate(clean).frame(first: true,frozen: nil,sample: { stage in
            samples += 1
            if samples == 1 || (stage == .afterTarget && reads == 1) { return pending }
            return clean
        },authorize: { prompts += 1; return false },isolated: { reads += 1; return image },
           visible: { references += 1; return image })
        #expect(result === image && reads == 2 && references == 0 && prompts == 0)
    }

    @Test func denialAndForeignFocusCannotReadOrRebind() async throws {
        let original = try plan([row])
        let unknown = CaptureWindow(id: 9,owner: 87,frame: box)
        let sameApp = CaptureWindow(id: 10,owner: 40,frame: box)
        let foreign = ScrollWindowRecord(window: .init(id: 33,owner: 87,frame: helper.window.frame))
        let pending = try plan([layer,row])
        var reads = 0
        do {
            _ = try await gate(original).frame(first: true,frozen: nil,sample: { _ in pending },
                authorize: { false },isolated: { reads += 1; return try image() },visible: { reads += 1; return try image() })
            Issue.record("Denied probe accepted")
        } catch is CancellationError {}
        #expect(reads == 0)
        #expect(throws: ScrollSelectionError.foreign) {
            _ = try original.refreshed(records: [foreign,row],windows: [target],front: 40,ownPID: 20)
        }
        for front in [unknown,sameApp] {
            #expect(throws: ScrollSelectionError.covered) {
                _ = try original.refreshed(records: [.init(window: front),row],windows: [front,target],front: 40,ownPID: 20)
            }
        }
        #expect(throws: ScrollSelectionError.inactive) {
            _ = try original.refreshed(records: [row],windows: [target],front: 87,ownPID: 20)
        }
    }

    @Test func changesDuringLiveComparisonInvalidatePixels() async throws {
        let initial = try plan([row]), a = try plan([layer,row]), b = try plan([resized,row])
        let probe = gate(initial)
        do {
            _ = try await probe.frame(first: true,frozen: nil,sample: { $0 == .afterComparison ? b : a },
                authorize: { true },isolated: { try image() },visible: { try image() })
            Issue.record("Changed overlay accepted")
        } catch let reason as ScrollSelectionError { #expect(reason == .covered) }
    }

    @Test func cancellationAndUnstableStackNeverRequestLivePixels() async throws {
        let base = try plan([row]), pending = try plan([layer,row])
        let shifted = try plan([resized,row])
        var reads = 0, samples = 0
        do {
            _ = try await gate(base).frame(first: false,frozen: nil,sample: { _ in
                samples += 1
                return samples.isMultiple(of: 2) ? shifted : pending
            },authorize: { reads += 1; return true },isolated: { reads += 1; return try image() },
               visible: { reads += 1; return try image() })
            Issue.record("Unstable stack passed")
        } catch let reason as ScrollSelectionError { #expect(reason == .covered) }
        let task = Task { @MainActor in
            try await gate(base).frame(first: true,frozen: nil,sample: { _ in pending },
                authorize: { reads += 1; return true },isolated: { reads += 1; return try image() },
                visible: { reads += 1; return try image() })
        }
        task.cancel()
        do { _ = try await task.value; Issue.record("Cancelled sample passed") } catch is CancellationError {}
        #expect(reads == 0 && samples == 8)
    }

    @Test func reportOnlyContainsSessionAliasesAndRelativeGeometry() throws {
        let area = CGRect(x: -14820,y: -10560,width: 600,height: 420)
        let base = CaptureWindow(id: 827413,owner: 89472,frame: area)
        let trace = ScrollTrace(region: area,ownPID: 75218,target: base,front: 89472)
        let raw: [String:Any] = [kCGWindowNumber as String: NSNumber(value: 238172),
            kCGWindowOwnerPID as String: NSNumber(value: 34567),kCGWindowOwnerName as String: "Window Server",
            kCGWindowName as String: "Never print this https://private.invalid",
            kCGWindowAlpha as String: NSNumber(value: 0.6),kCGWindowLayer as String: NSNumber(value: 29),
            kCGWindowBounds as String: area.insetBy(dx: 3,dy: 4).dictionaryRepresentation]
        let system = try #require(ScrollWindowRecord(raw))
        let own = ScrollWindowRecord(window: .init(id: 918234,owner: 75218,frame: area))
        let other = ScrollWindowRecord(window: .init(id: 721654,owner: 65321,frame: area))
        trace.record(.selection,[.init(window: base)],front: base.owner)
        trace.record(.orderOut,[own,system,.init(window: base)],front: 75218)
        trace.record(.focus,[system,other,.init(window: base)],front: base.owner)
        let failure = trace.failure(.covered)
        let item = try #require(failure.pasteboardItem())
        let report = try #require(item.string(forType: .string))
        #expect(item.types == [.string] && report == failure.report)
        for expected in ["stage=focus","W1 same","W2 own","W3 system","W4 other","layer=29","xywh=3.0,4.0,594.0,412.0","alpha1000=600"] {
            #expect(report.contains(expected))
        }
        for forbidden in ["827413","89472","75218","238172","34567","Window Server","Never","private","https","-14820","-10560"] {
            #expect(!report.contains(forbidden))
        }
    }
}
