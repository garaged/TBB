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
    try state.addBudget(BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 1_000))
    try state.addBudget(BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 2_000))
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

@Test @MainActor func accountUpdateReloadsCurrentSpaceAndRefusesReferencedDeletion() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let space = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    var original = try store.load(spaceID: space.id)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    try original.addAccount(account); try original.addCategory(category)
    try store.save(original, in: space.id)
    var changed = try store.load(spaceID: space.id)
    try changed.recordExpense(amount: Money(minorUnits: 100, currencyCode: "MXN"), accountID: account.id, categoryID: category.id, occurredAt: .now)
    try store.save(changed, in: space.id)
    let deleted = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, isDeleted: true)
    #expect(throws: LedgerError.accountInUse) { try store.updateAccount(deleted, in: space.id) }
    let archived = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, isArchived: true)
    let updated = try store.updateAccount(archived, in: space.id)
    #expect(updated.transactions.count == 1)
    try store.refreshLocalView()
    #expect(try store.load(spaceID: space.id) == updated)
    #if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
    let backup = try BackupArchive.encode(name: "Household", ledger: updated, password: "test")
    let preview = try BackupArchive.preflight(backup, password: "test")
    #expect(preview.ledger == updated)
    let restored = try store.restorePrivateCopy(preview, name: "Recovered")
    #expect(try store.load(spaceID: restored) == updated)
    #endif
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

@Test @MainActor func categoryAndParallelPlansPersistOnlyInSelectedSpace() throws {
    let store = try CoreDataLedgerStore(inMemory: true)
    let original = try store.defaultBudgetSpace(baseCurrencyCode: "MXN")
    let other = try store.createPrivateBudget(name: "Other", baseCurrencyCode: "MXN")
    var state = try store.load(spaceID: original.id)
    let category = LedgerCategory(name: "Transport", kind: .expense)
    try state.addCategory(category)
    try store.saveCategoryChange(state, in: original.id)
    try state.addBudget(BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 1_000))
    try state.addBudget(BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 2_000))
    try store.save(state, in: original.id)
    try store.refreshLocalView()
    let restored = try store.load(spaceID: original.id)
    #expect(restored == state)
    #expect(!(try store.load(spaceID: other.id)).categories.contains(where: { $0.id == category.id }))
    #if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
    let archive = try BackupArchive.encode(name: "Original", ledger: restored, password: "test")
    #expect(try BackupArchive.preflight(archive, password: "test").ledger == state)
    #endif
}
#endif
