import Foundation

public struct WatchBudgetItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let categoryName: String
    public let cadence: BudgetCadence
    public let remainingMinorUnits: Int64
    public let alert: String
    public let periodEnd: Date
}

/// Minimal snapshot for one explicitly selected phone budget. No transaction
/// history, balances, notes, or credentials are included.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public let spaceID: UUID
    public let spaceName: String
    public let currencyCode: String
    public let generatedAt: Date
    public let accounts: [LedgerAccount]
    public let categories: [LedgerCategory]
    public let budgets: [WatchBudgetItem]

    public static func make(space: BudgetSpace, state: LedgerState, now: Date,
                            timeZone: TimeZone = .current) -> WatchSnapshot {
        let budgets = state.budgets.compactMap { plan -> WatchBudgetItem? in
            guard let category = state.categories.first(where: { $0.id == plan.categoryID }) else { return nil }
            let progress = BudgetInsights.progress(plan: plan, state: state, anchor: now, timeZone: timeZone)
            return WatchBudgetItem(id: plan.id, categoryName: category.name, cadence: plan.cadence,
                remainingMinorUnits: progress.remainingMinorUnits, alert: progress.alertState.rawValue,
                periodEnd: progress.range.endExclusive)
        }
        // Opening balances are financial data that capture does not need.
        let accounts = state.activeAccounts.compactMap { account in
            try? LedgerAccount(id: account.id, name: account.name, kind: account.kind,
                               currencyCode: account.currencyCode)
        }
        return .init(spaceID: space.id, spaceName: space.name, currencyCode: state.baseCurrencyCode,
                     generatedAt: now, accounts: accounts, categories: state.categories, budgets: budgets)
    }

    /// A future timestamp or crossed budget period is never presented as fresh.
    public func isFresh(at now: Date, maximumAge: TimeInterval = 900) -> Bool {
        now >= generatedAt && now.timeIntervalSince(generatedAt) <= maximumAge &&
            budgets.allSatisfy { now < $0.periodEnd }
    }
}

/// Only unambiguous, eligible choices may be selected without user input.
public enum WatchCaptureDefaults {
    public static func account(in snapshot: WatchSnapshot) -> UUID? {
        snapshot.accounts.count == 1 ? snapshot.accounts.first?.id : nil
    }

    public static func category(in snapshot: WatchSnapshot, kind: LedgerTransactionKind) -> UUID? {
        let categoryKind: CategoryKind
        switch kind {
        case .expense: categoryKind = .expense
        case .income: categoryKind = .income
        case .transfer: return nil
        }
        let choices = snapshot.categories.filter { $0.kind == categoryKind }
        return choices.count == 1 ? choices.first?.id : nil
    }
}
