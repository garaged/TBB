import Foundation
import Testing
@testable import TBBFoundation

@Test func watchSnapshotUsesBudgetProjectionAndExcludesBalances() throws {
    let now = Date(timeIntervalSince1970: 1_704_067_200)
    let space = BudgetSpace(name: "Home", scope: .privateSpace, role: .owner)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 99_999)
    let category = LedgerCategory(name: "Food", kind: .expense)
    let plan = BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 5000, startsAt: now)
    let second = BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 8000, startsAt: now)
    let state = try LedgerState(baseCurrencyCode: "MXN", accounts: [account], categories: [category], budgets: [plan, second])
    let snapshot = WatchSnapshot.make(space: space, state: state, now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
    #expect(snapshot.accounts.first?.openingBalanceMinorUnits == 0)
    #expect(snapshot.budgets.first?.remainingMinorUnits == BudgetInsights.progress(plan: plan, state: state, anchor: now, timeZone: TimeZone(secondsFromGMT: 0)!).remainingMinorUnits)
    #expect(snapshot.budgets.map(\.id) == [plan.id, second.id])
    #expect(snapshot.budgets.last?.remainingMinorUnits == 8000)
    #expect(snapshot.isFresh(at: now))
    #expect(!snapshot.isFresh(at: now.addingTimeInterval(901)))
    #expect(!snapshot.isFresh(at: now.addingTimeInterval(-1)))
    #expect(try JSONDecoder().decode(WatchSnapshot.self, from: JSONEncoder().encode(snapshot)) == snapshot)
}

@Test func watchSnapshotExpiresAtTheBudgetPeriodBoundary() throws {
    let now = Date(timeIntervalSince1970: 1_704_067_140) // Dec 31, 23:59 UTC
    let zone = TimeZone(secondsFromGMT: 0)!
    let space = BudgetSpace(name: "Home", scope: .privateSpace, role: .owner)
    let category = LedgerCategory(name: "Food", kind: .expense)
    let plan = BudgetPlan(categoryID: category.id, cadence: .month, plannedMinorUnits: 1000, startsAt: now)
    let state = try LedgerState(baseCurrencyCode: "MXN", categories: [category], budgets: [plan])
    let snapshot = WatchSnapshot.make(space: space, state: state, now: now, timeZone: zone)
    #expect(snapshot.isFresh(at: now.addingTimeInterval(59)))
    #expect(!snapshot.isFresh(at: now.addingTimeInterval(60)))
}

@Test func watchCaptureDefaultsOnlyUnambiguousEligibleChoices() throws {
    let space = BudgetSpace(name: "Home", scope: .privateSpace, role: .owner)
    let expense = LedgerCategory(name: "Food", kind: .expense)
    let income = LedgerCategory(name: "Pay", kind: .income)
    let account = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let now = Date(timeIntervalSince1970: 1_704_067_200)
    func snapshot(_ accounts: [LedgerAccount], _ categories: [LedgerCategory]) throws -> WatchSnapshot {
        let state = try LedgerState(baseCurrencyCode: "MXN", accounts: accounts, categories: categories)
        return WatchSnapshot.make(space: space, state: state, now: now)
    }
    let empty = try snapshot([], [])
    #expect(WatchCaptureDefaults.account(in: empty) == nil)
    #expect(WatchCaptureDefaults.category(in: empty, kind: .expense) == nil)
    let single = try snapshot([account], [expense, income])
    #expect(WatchCaptureDefaults.account(in: single) == account.id)
    #expect(WatchCaptureDefaults.category(in: single, kind: .expense) == expense.id)
    #expect(WatchCaptureDefaults.category(in: single, kind: .income) == income.id)
    #expect(WatchCaptureDefaults.category(in: single, kind: .transfer) == nil)
    let multiple = try snapshot([account, try LedgerAccount(name: "Bank", kind: .checking, currencyCode: "MXN")],
                                [expense, income, LedgerCategory(name: "Fuel", kind: .expense)])
    #expect(WatchCaptureDefaults.account(in: multiple) == nil)
    #expect(WatchCaptureDefaults.category(in: multiple, kind: .expense) == nil)
    #expect(WatchCaptureDefaults.category(in: multiple, kind: .income) == income.id)
}
