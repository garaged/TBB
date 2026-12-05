#if canImport(CoreData)
import Foundation
import Testing
@testable import TBBFoundation

@Test @MainActor func coreDataLedgerStoreRoundTripsTheExactLedgerState() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    var state = try LedgerState(baseCurrencyCode: "MXN")
    let account = try LedgerAccount(name: "Wallet", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 500)
    let category = LedgerCategory(name: "Food", kind: .expense)
    try state.addAccount(account)
    try state.addCategory(category)
    try state.recordExpense(
        amount: Money(minorUnits: 125, currencyCode: "MXN"),
        accountID: account.id,
        categoryID: category.id,
        occurredAt: Date(timeIntervalSince1970: 1_000)
    )

    try store.save(state)
    let restored = try store.load(baseCurrencyCode: "USD")

    #expect(restored == state)
    #expect(try restored.balance(of: account.id).minorUnits == 375)
}
#endif

#if canImport(CoreData)
@Test @MainActor func creatingPrivateBudgetsKeepsExistingSpacesIndependent() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let original = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    var originalState = try store.load(spaceID: original.id)
    try originalState.addAccount(.init(name: "Original", kind: .cash, currencyCode: "MXN"))
    try store.save(originalState, in: original.id)

    let second = try store.createPrivateBudget(name: "Second", baseCurrencyCode: "MXN")
    let third = try store.createPrivateBudget(name: "  Travel  ", baseCurrencyCode: "USD")
    try store.refreshLocalView()
    let spaces = try store.budgetSpaces(baseCurrencyCode: "MXN")
    #expect(spaces.count == 3)
    #expect(Set(spaces.map(\.id)).count == 3)
    #expect(spaces.first(where: { $0.id == third.id })?.name == "Travel")
    #expect(spaces.first(where: { $0.id == third.id })?.scope == .privateSpace)
    #expect(spaces.first(where: { $0.id == third.id })?.role == .owner)
    #expect(third.state.baseCurrencyCode == "USD")
    #expect(Set(third.state.categories.map(\.kind)) == [.expense, .income])
    #expect(third.state.accounts.isEmpty)
    #expect(try store.load(spaceID: third.id) == third.state)
    #expect(try store.load(spaceID: second.id) == second.state)
    #expect(try store.load(spaceID: original.id) == originalState)
    #expect(throws: LedgerPersistenceError.invalidBudgetSpaceName) {
        try store.createPrivateBudget(name: "  ", baseCurrencyCode: "USD")
    }
    #expect(throws: LedgerPersistenceError.invalidBudgetSpaceName) {
        try store.createPrivateBudget(name: String(repeating: "x", count: 81), baseCurrencyCode: "USD")
    }
    #expect(try store.budgetSpaces(baseCurrencyCode: "MXN").count == 3)

    #if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
    let data = try BackupArchive.encode(name: "Travel", ledger: store.load(spaceID: third.id), password: "test")
    let preview = try BackupArchive.preflight(data, password: "test")
    #expect(preview.ledger == third.state)
    #endif
}
#endif
