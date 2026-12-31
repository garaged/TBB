import Foundation
import Testing
@testable import TBBFoundation

@Test func sharedAccountDeletionNeverLosesOfflineTransactions() throws {
    let space = BudgetSpace(name: "Home", scope: .shared, role: .owner)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 1000)
    let deleted = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, openingBalanceMinorUnits: 1000, isDeleted: true)
    let category = LedgerCategory(name: "Food", kind: .expense)
    let base = try LedgerState(baseCurrencyCode: "MXN", accounts: [account], categories: [category])
    let transaction = LedgerTransaction(kind: .expense, amount: try Money(minorUnits: 300, currencyCode: "MXN"), accountID: account.id, categoryID: category.id, occurredAt: .now)
    let device = UUID()
    let removal = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 1, originDeviceID: device, payload: .upsertAccount(deleted))
    let offline = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 2, originDeviceID: device, payload: .upsertTransaction(transaction))
    let restored = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [offline, removal, offline])
    #expect(restored.state.transactions == [transaction])
    #expect(restored.state.accounts.first?.isArchived == true)
    #expect(restored.state.accounts.first?.isDeleted == false)
    #expect(try restored.state.balance(of: account.id).minorUnits == 700)
    #expect(restored.auditEntries.map(\.disposition) == [.applied, .applied, .ignoredDuplicate])
    #expect(try BackupLedgerValidator.validate(restored.state) == restored.state)
    let staleAfterRecovery = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 3, originDeviceID: device, payload: .upsertAccount(account))
    let stillArchived = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [removal, offline, staleAfterRecovery])
    #expect(stillArchived.state.accounts.first?.isArchived == true)
    #expect(stillArchived.auditEntries.last?.disposition == .rejectedInvalid)
    let laterRemoval = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 3, originDeviceID: device, payload: .upsertAccount(deleted))
    let rejected = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [offline, laterRemoval])
    #expect(rejected.state.transactions == [transaction])
    #expect(rejected.auditEntries.last?.disposition == .rejectedInvalid)
    let stale = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 2, originDeviceID: device, payload: .upsertAccount(account))
    let recovery = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode, openingBalanceMinorUnits: 1000, recoveryToken: UUID())
    let explicitRecovery = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 3, originDeviceID: device, payload: .upsertAccount(recovery))
    let recovered = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [removal, stale, explicitRecovery])
    #expect(recovered.auditEntries.map(\.disposition) == [.applied, .rejectedInvalid, .applied])
    #expect(recovered.state.accounts == [recovery])
}

@Test func sharedProjectionIsIdempotentAndUsesDeterministicMutationOrder() throws {
    let (space, base, transaction) = try sharedFixture()
    let device = UUID()
    let first = LedgerTransaction(
        id: transaction.id,
        kind: .expense,
        amount: try Money(minorUnits: 1_000, currencyCode: "MXN"),
        accountID: transaction.accountID,
        categoryID: transaction.categoryID,
        occurredAt: transaction.occurredAt
    )
    let later = LedgerTransaction(
        id: transaction.id,
        kind: .expense,
        amount: try Money(minorUnits: 2_500, currencyCode: "MXN"),
        accountID: transaction.accountID,
        categoryID: transaction.categoryID,
        occurredAt: transaction.occurredAt
    )
    let initial = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 10, originDeviceID: device, payload: .upsertTransaction(first))
    let winning = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 20, originDeviceID: device, payload: .upsertTransaction(later))

    let projection = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [winning, initial, winning])

    #expect(projection.state.transactions.first?.amount.minorUnits == 2_500)
    #expect(projection.auditEntries.map(\.disposition) == [.applied, .applied, .ignoredDuplicate])
}

@Test func sharedProjectionTombstonesPreventOfflineUpdatesFromResurrectingRecords() throws {
    let (space, base, transaction) = try sharedFixture()
    let device = UUID()
    let delete = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 10, originDeviceID: device, payload: .deleteTransaction(transaction.id))
    let staleUpdate = BudgetSpaceMutation(
        spaceID: space.id,
        logicalTimestamp: 20,
        originDeviceID: device,
        payload: .upsertTransaction(transaction)
    )

    let projection = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [staleUpdate, delete])

    #expect(projection.state.transactions.isEmpty)
    #expect(projection.auditEntries.map(\.disposition) == [.applied, .ignoredTombstone])
}

@Test func sharedProjectionRejectsMutationsFromAnotherBudgetSpace() throws {
    let (space, base, transaction) = try sharedFixture()
    let foreign = BudgetSpaceMutation(
        spaceID: UUID(),
        logicalTimestamp: 1,
        originDeviceID: UUID(),
        payload: .deleteTransaction(transaction.id)
    )

    let projection = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [foreign])

    #expect(projection.state == base)
    #expect(projection.auditEntries.first?.disposition == .ignoredWrongSpace)
}

private func sharedFixture() throws -> (BudgetSpace, LedgerState, LedgerTransaction) {
    let space = BudgetSpace(name: "Household", scope: .shared, role: .owner)
    let account = try LedgerAccount(name: "Checking", kind: .checking, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    let transaction = LedgerTransaction(
        kind: .expense,
        amount: try Money(minorUnits: 500, currencyCode: "MXN"),
        accountID: account.id,
        categoryID: category.id,
        occurredAt: Date(timeIntervalSince1970: 1_704_067_200)
    )
    let state = try LedgerState(
        baseCurrencyCode: "MXN",
        accounts: [account],
        categories: [category],
        transactions: [transaction]
    )
    return (space, state, transaction)
}

@Test func sharedProjectionPreservesIndependentPlansForSameCategory() throws {
    let (space, base, transaction) = try sharedFixture()
    let categoryID = try #require(transaction.categoryID)
    let first = BudgetPlan(categoryID: categoryID, cadence: .month, plannedMinorUnits: 1_000, startsAt: transaction.occurredAt)
    let second = BudgetPlan(categoryID: categoryID, cadence: .month, plannedMinorUnits: 2_000, startsAt: transaction.occurredAt)
    let device = UUID()
    let a = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 1, originDeviceID: device, payload: .upsertBudget(first))
    let b = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 2, originDeviceID: device, payload: .upsertBudget(second))
    let projection = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [b, a, b])
    #expect(projection.state.budgets == [first, second])
    #expect(projection.auditEntries.map(\.disposition) == [.applied, .applied, .ignoredDuplicate])
    let deleted = BudgetSpaceMutation(spaceID: space.id, logicalTimestamp: 3, originDeviceID: device, payload: .deleteBudget(first.id))
    let afterDelete = BudgetSpaceProjector.rebuild(space: space, baseState: base, mutations: [a, b, deleted])
    #expect(afterDelete.state.budgets == [second])
    #expect(afterDelete.state.transactions == base.transactions)
}
