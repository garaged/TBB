#if canImport(CoreData)
import Foundation
import Testing
@testable import TBBFoundation

@Test @MainActor func watchCaptureReceiptSurvivesRefreshEditAndDeletion() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let space = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    var state = try store.load(spaceID: space.id)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    try state.addAccount(account)
    try state.addCategory(category)
    try store.save(state, in: space.id)
    let capture = WatchCapture(spaceID: space.id, kind: .expense,
        amount: try Money(minorUnits: 400, currencyCode: "MXN"),
        accountID: account.id, categoryID: category.id, occurredAt: Date(timeIntervalSince1970: 1000))

    guard case .accepted = try store.recordWatchCapture(capture) else {
        Issue.record("Capture was not accepted")
        return
    }
    try store.refreshLocalView()
    #expect(try store.recordWatchCapture(capture) == .alreadyProcessed)
    state = try store.load(spaceID: space.id)
    #expect(state.transactions.count == 1)
    try state.updateTransaction(id: capture.id, kind: .expense,
        amount: Money(minorUnits: 500, currencyCode: "MXN"), accountID: account.id,
        categoryID: category.id, counterpartyAccountID: nil, occurredAt: capture.occurredAt, note: "")
    try store.save(state, in: space.id)
    #expect(try store.recordWatchCapture(capture) == .alreadyProcessed)
    state = try store.load(spaceID: space.id)
    #expect(state.transactions.first?.amount.minorUnits == 500)
    try state.deleteTransaction(id: capture.id)
    try store.save(state, in: space.id)
    try store.refreshLocalView()
    #expect(try store.recordWatchCapture(capture) == .alreadyProcessed)
    #expect(try store.load(spaceID: space.id).transactions.isEmpty)
    let altered = WatchCapture(id: capture.id, spaceID: space.id, kind: .expense,
        amount: try Money(minorUnits: 600, currencyCode: "MXN"), accountID: account.id,
        categoryID: category.id, occurredAt: capture.occurredAt)
    #expect(try store.recordWatchCapture(altered) == .identityConflict)
}

@Test @MainActor func watchCaptureCannotWriteAnotherSpaceOrInvalidData() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let space = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    let capture = WatchCapture(spaceID: space.id, kind: .expense,
        amount: try Money(minorUnits: 10, currencyCode: "MXN"),
        accountID: UUID(), categoryID: UUID(), occurredAt: .now)
    #expect(try store.recordWatchCapture(capture) == .invalid)
    #expect(try store.load(spaceID: space.id).transactions.isEmpty)
    let foreign = WatchCapture(spaceID: UUID(), kind: .expense, amount: capture.amount,
        accountID: capture.accountID, categoryID: capture.categoryID, occurredAt: capture.occurredAt)
    #expect(throws: LedgerPersistenceError.unknownBudgetSpace) { try store.recordWatchCapture(foreign) }
}

@Test @MainActor func watchCaptureCannotReuseADeletedPhoneTransactionIdentity() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let space = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    let id = UUID()
    let amount = try Money(minorUnits: 10, currencyCode: "MXN")
    let transaction = LedgerTransaction(id: id, kind: .expense, amount: amount, accountID: account.id,
                                        categoryID: category.id, occurredAt: .now)
    var state = try LedgerState(baseCurrencyCode: "MXN", accounts: [account], categories: [category],
                                transactions: [transaction])
    try store.save(state, in: space.id)
    try state.deleteTransaction(id: id)
    try store.save(state, in: space.id)
    let capture = WatchCapture(id: id, spaceID: space.id, kind: .expense, amount: amount,
                               accountID: account.id, categoryID: category.id, occurredAt: transaction.occurredAt)
    #expect(try store.recordWatchCapture(capture) == .identityConflict)
    #expect(try store.load(spaceID: space.id).transactions.isEmpty)
}
#endif
