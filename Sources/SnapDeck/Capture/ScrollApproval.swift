import Foundation

/// A prompt belongs to exactly one manual frame. Only the original foreground
/// process and this app may participate until the panel has been dismissed.
struct ScrollApproval {
    enum Phase { case waiting, dismiss, restoring, ready }
    let request: UUID
    let token = UUID()
    let focus: ScrollFocus
    private let expires: ContinuousClock.Instant
    private var decision: Bool?
    private var closed: ContinuousClock.Instant?

    init(request: UUID, target: pid_t, own: pid_t, now: ContinuousClock.Instant = .now) {
        self.request = request
        self.focus = ScrollFocus(initiator: target,ownPID: own,target: target)
        expires = now + .seconds(30)
    }

    mutating func respond(_ answer: Bool, token: UUID, request: UUID?, now: ContinuousClock.Instant = .now) {
        guard token == self.token, request == self.request, decision == nil, now < expires else { return }
        decision = answer
    }

    mutating func poll(request: UUID?, front: pid_t?, active: Bool, now: ContinuousClock.Instant = .now) throws -> Phase {
        guard request == self.request else { throw ScrollSelectionError.staleRequest }
        guard focus.permits(front) else { throw ScrollSelectionError.inactive }
        guard let decision else {
            guard now < expires else { throw ScrollSelectionError.approvalTimeout }
            return .waiting
        }
        guard decision else { throw ScrollSelectionError.declined }
        guard let closed else {
            self.closed = now
            return .dismiss
        }
        guard now < closed + .seconds(15) else { throw ScrollSelectionError.focusTimeout }
        guard now >= closed + .milliseconds(100), focus.ready(front,active: active) else { return .restoring }
        return .ready
    }
}
