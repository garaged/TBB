import Foundation

/// A Watch capture has one identity for its entire lifetime, including retries.
public struct WatchCapture: Codable, Equatable, Sendable {
    public let id: UUID
    public let spaceID: UUID
    public let kind: LedgerTransactionKind
    public let amount: Money
    public let accountID: UUID
    public let categoryID: UUID
    public let occurredAt: Date

    public init(id: UUID = UUID(), spaceID: UUID, kind: LedgerTransactionKind, amount: Money,
                accountID: UUID, categoryID: UUID, occurredAt: Date) {
        self.id = id
        self.spaceID = spaceID
        self.kind = kind
        self.amount = amount
        self.accountID = accountID
        self.categoryID = categoryID
        self.occurredAt = occurredAt
    }
}

public enum WatchCaptureDecision: Equatable, Sendable {
    case accepted(LedgerTransaction)
    case alreadyProcessed
    case wrongSpace
    case notWritable
    case invalid
    case identityConflict
}

public enum WatchCaptureValidator {
    /// `processedCaptureIDs` must come from durable acceptance history in this
    /// exact space, including captures whose transactions were later deleted.
    /// The caller must atomically persist both the accepted transaction and
    /// its receipt before acknowledging delivery; this function does not save.
    public static func evaluate(_ capture: WatchCapture, in space: BudgetSpace,
                                state: LedgerState, canWrite: Bool,
                                processedCaptureIDs: Set<UUID>) -> WatchCaptureDecision {
        guard capture.spaceID == space.id else { return .wrongSpace }
        guard canWrite else { return .notWritable }
        if processedCaptureIDs.contains(capture.id) { return .alreadyProcessed }
        guard state.activeAccounts.contains(where: { $0.id == capture.accountID }) else { return .invalid }
        guard !state.transactions.contains(where: { $0.id == capture.id }) else { return .identityConflict }
        guard capture.kind == .expense || capture.kind == .income else { return .invalid }
        let transaction = LedgerTransaction(id: capture.id, kind: capture.kind, amount: capture.amount,
                                            accountID: capture.accountID, categoryID: capture.categoryID,
                                            occurredAt: capture.occurredAt)
        let mutation = BudgetSpaceMutation(id: capture.id, spaceID: space.id, logicalTimestamp: 0,
                                           originDeviceID: capture.id, payload: .upsertTransaction(transaction))
        let result = BudgetSpaceProjector.rebuild(space: space, baseState: state, mutations: [mutation])
        guard result.auditEntries.first?.disposition == .applied else { return .invalid }
        return .accepted(transaction)
    }
}
