import Foundation
import Testing
@testable import TBBFoundation

@Test func watchCaptureRejectsArchivedAndDeletedAccountsWithoutLosingIdempotence() throws {
    let (space, state, account, category) = try watchFixture()
    let capture = WatchCapture(spaceID: space.id, kind: .expense, amount: try Money(minorUnits: 50, currencyCode: "MXN"), accountID: account.id, categoryID: category.id, occurredAt: .now)
    for deleted in [false, true] {
        var copy = state
        try copy.updateAccount(LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, isArchived: !deleted, isDeleted: deleted))
        #expect(WatchSnapshot.make(space: space, state: copy, now: .now).accounts.isEmpty)
        #expect(WatchCaptureValidator.evaluate(capture, in: space, state: copy, canWrite: true, processedCaptureIDs: []) == .invalid)
        #expect(WatchCaptureValidator.evaluate(capture, in: space, state: copy, canWrite: true, processedCaptureIDs: [capture.id]) == .alreadyProcessed)
        let restored = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, recoveryToken: deleted ? UUID() : nil)
        try copy.updateAccount(restored)
        guard case .accepted = WatchCaptureValidator.evaluate(capture, in: space, state: copy, canWrite: true, processedCaptureIDs: []) else {
            Issue.record("The original pending capture could not be retried after account recovery")
            return
        }
    }
}

@Test func watchCaptureUsesLedgerValidationAndStableIdentity() throws {
    let (space, state, account, category) = try watchFixture()
    let id = UUID()
    let date = Date(timeIntervalSince1970: 1_704_067_200)
    let capture = WatchCapture(id: id, spaceID: space.id, kind: .expense,
                               amount: try Money(minorUnits: 1234, currencyCode: "MXN"),
                               accountID: account.id, categoryID: category.id, occurredAt: date)
    guard case let .accepted(transaction) = WatchCaptureValidator.evaluate(capture, in: space, state: state, canWrite: true, processedCaptureIDs: []) else {
        Issue.record("Valid capture was rejected")
        return
    }
    #expect(transaction.id == id)
    #expect(transaction.amount.minorUnits == 1234)
    #expect(transaction.occurredAt == date)
    #expect(state.transactions.isEmpty)
    #expect(WatchCaptureValidator.evaluate(capture, in: space, state: state, canWrite: true, processedCaptureIDs: [id]) == .alreadyProcessed)
}

@Test func watchCaptureRejectsWrongSpacePermissionsAndInvalidLedgerData() throws {
    let (space, state, account, category) = try watchFixture()
    func capture(spaceID: UUID, amount: Int64, accountID: UUID, categoryID: UUID, kind: LedgerTransactionKind = .expense) throws -> WatchCapture {
        WatchCapture(spaceID: spaceID, kind: kind, amount: try Money(minorUnits: amount, currencyCode: "MXN"),
                     accountID: accountID, categoryID: categoryID, occurredAt: .now)
    }
    let good = try capture(spaceID: space.id, amount: 100, accountID: account.id, categoryID: category.id)
    #expect(WatchCaptureValidator.evaluate(good, in: space, state: state, canWrite: false, processedCaptureIDs: []) == .notWritable)
    let wrong = try capture(spaceID: UUID(), amount: 100, accountID: account.id, categoryID: category.id)
    #expect(WatchCaptureValidator.evaluate(wrong, in: space, state: state, canWrite: true, processedCaptureIDs: []) == .wrongSpace)
    for invalid in [try capture(spaceID: space.id, amount: 0, accountID: account.id, categoryID: category.id),
                    try capture(spaceID: space.id, amount: 100, accountID: UUID(), categoryID: category.id),
                    try capture(spaceID: space.id, amount: 100, accountID: account.id, categoryID: category.id, kind: .income),
                    try capture(spaceID: space.id, amount: 100, accountID: account.id, categoryID: category.id, kind: .transfer)] {
        #expect(WatchCaptureValidator.evaluate(invalid, in: space, state: state, canWrite: true, processedCaptureIDs: []) == .invalid)
    }
}

@Test func watchCaptureDoesNotOverwriteExistingTransactions() throws {
    let (space, state, account, category) = try watchFixture()
    let capture = WatchCapture(spaceID: space.id, kind: .expense, amount: try Money(minorUnits: 50, currencyCode: "MXN"), accountID: account.id, categoryID: category.id, occurredAt: .now)
    let existing = LedgerTransaction(id: capture.id, kind: .expense, amount: capture.amount, accountID: account.id, categoryID: category.id, occurredAt: capture.occurredAt)
    let occupied = try LedgerState(baseCurrencyCode: "MXN", accounts: [account], categories: [category], transactions: [existing])
    #expect(WatchCaptureValidator.evaluate(capture, in: space, state: occupied, canWrite: true, processedCaptureIDs: []) == .identityConflict)
    #expect(state.transactions.isEmpty)
}

private func watchFixture() throws -> (BudgetSpace, LedgerState, LedgerAccount, LedgerCategory) {
    let space = BudgetSpace(name: "Home", scope: .privateSpace, role: .owner)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    let state = try LedgerState(baseCurrencyCode: "MXN", accounts: [account], categories: [category])
    return (space, state, account, category)
}
