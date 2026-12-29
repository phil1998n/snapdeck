import AppKit

/// Manual frames only. Both reads are restricted to the same selected
/// rectangle. The optional visible crop never leaves this function.
@MainActor final class ManualScrollGate {
    private(set) var comparisonAllowed = false
    private let original: ScrollWindowPlan
    let trace: ScrollTrace

    init(plan: ScrollWindowPlan, trace: ScrollTrace) {
        original = plan
        self.trace = trace
    }

    func frame(first: Bool, frozen: CGImage?,
               sample: (ScrollTrace.Stage) async throws -> ScrollWindowPlan,
               authorize: () async throws -> Bool,
               isolated: () async throws -> CGImage,
               visible: () async throws -> CGImage) async throws -> CGImage {
        // Only a transient helper stack may settle. A new normal window,
        // changed target, missing metadata or focus loss throws immediately.
        func current(_ phase: ScrollTrace.Stage) async throws -> ScrollWindowPlan {
            try Task.checkCancellation()
            let plan = try await sample(phase)
            guard plan.target.quartz == original.target.quartz,
                  plan.target.shareable == original.target.shareable,
                  plan.target.region == original.target.region else { throw ScrollSelectionError.changed }
            return plan
        }
        var previous = try await current(.settling)
        var attempts = 0
        for _ in 0..<7 {
            if first || previous.requiresComparison { try await Task.sleep(for: .milliseconds(70)) }
            let before = try await current(.beforeTarget)
            guard previous.sameStack(as: before) else { previous = before; continue }
            if before.requiresComparison && !comparisonAllowed {
                trace.mark(.authorization)
                guard try await authorize() else { throw CancellationError() }
                try Task.checkCancellation()
                comparisonAllowed = true
                previous = try await current(.settling)
                continue
            }
            guard attempts < 2 else { break }
            attempts += 1
            let candidate = try await isolated()
            let after = try await current(.afterTarget)
            guard before.sameStack(as: after) else { previous = after; continue }
            // The page can finish rendering while the approval panel is up.
            // A fresh authorized comparison of the entire rectangle is a
            // stronger proof of current visibility than an old frozen crop.
            if first && original.requiresComparison && !after.requiresComparison {
                trace.mark(.frozenComparison)
                try original.confirm(first: candidate,preview: frozen)
            }
            if after.requiresComparison {
                guard comparisonAllowed else { throw ScrollSelectionError.covered }
                trace.mark(.liveComparison)
                let reference = try await visible()
                try Task.checkCancellation()
                let end = try await current(.afterComparison)
                guard after.sameStack(as: end) else { throw ScrollSelectionError.covered }
                trace.mark(.liveComparison)
                do {
                    try end.confirm(first: candidate,preview: reference)
                } catch let reason as ScrollSelectionError where first && attempts == 1
                            && (reason == .helperPixels || reason == .layerPixels) {
                    // Discard both samples and allow a single settling interval.
                    // Retry with a fresh pair, never with a pixel tolerance.
                    trace.mark(.retry)
                    try await Task.sleep(for: .milliseconds(160))
                    previous = try await current(.settling)
                    continue
                }
            }
            try Task.checkCancellation()
            trace.mark(.accepted)
            return candidate
        }
        throw ScrollSelectionError.covered
    }
}
