import Foundation

public enum LedgerError: Error, Equatable, Sendable {
    case invalidCurrencyCode
    case nonPositiveAmount
    case duplicateAccountName
    case duplicateCategoryName
    case duplicateBudget
    case unknownAccount
    case unknownCategory
    case unknownTransaction
    case unknownBudget
    case wrongCategoryKind
    case accountCurrencyMismatch
    case sameTransferAccount
    case accountInUse
    case accountUnavailable
    case amountOverflow
}

public struct Money: Codable, Equatable, Sendable {
    public let minorUnits: Int64
    public let currencyCode: String

    public init(minorUnits: Int64, currencyCode: String) throws {
        let normalized = currencyCode.uppercased()
        guard normalized.count == 3, normalized.allSatisfy({ $0.isLetter }) else { throw LedgerError.invalidCurrencyCode }
        self.minorUnits = minorUnits
        self.currencyCode = normalized
    }
}

public enum AccountKind: String, Codable, Sendable { case cash, checking, savings, creditCard }

/// Exact, ungrouped signed input for the current two-decimal account UI.
public enum AccountOpeningAmountParser {
    public static func minorUnits(_ input: String, decimalSeparator: String) -> Int64? {
        guard !decimalSeparator.isEmpty else { return nil }
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let negative = text.hasPrefix("-")
        if negative || text.hasPrefix("+") { text.removeFirst() }
        let parts = text.components(separatedBy: decimalSeparator)
        guard (1...2).contains(parts.count), !parts[0].isEmpty,
              parts.allSatisfy({ $0.allSatisfy { $0 >= "0" && $0 <= "9" } }),
              parts.count == 1 || (!parts[1].isEmpty && parts[1].count <= 2),
              let whole = UInt64(parts[0]) else { return nil }
        let fractionText = parts.count == 2 ? parts[1] : ""
        let fraction = UInt64(fractionText + String(repeating: "0", count: 2 - fractionText.count)) ?? 0
        let (major, overflow) = whole.multipliedReportingOverflow(by: 100)
        let (magnitude, sumOverflow) = major.addingReportingOverflow(fraction)
        let limit = UInt64(Int64.max) + (negative ? 1 : 0)
        guard !overflow, !sumOverflow, magnitude <= limit else { return nil }
        if negative && magnitude == UInt64(Int64.max) + 1 { return .min }
        return negative ? -Int64(magnitude) : Int64(magnitude)
    }
}

public struct LedgerAccount: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let kind: AccountKind
    public let currencyCode: String
    public let openingBalanceMinorUnits: Int64
    public let isArchived: Bool
    public let isDeleted: Bool
    public let recoveryToken: UUID?

    public init(id: UUID = UUID(), name: String, kind: AccountKind, currencyCode: String, openingBalanceMinorUnits: Int64 = 0, isArchived: Bool = false, isDeleted: Bool = false, recoveryToken: UUID? = nil) throws {
        self.id = id
        self.name = name
        self.kind = kind
        self.currencyCode = try Money(minorUnits: 0, currencyCode: currencyCode).currencyCode
        self.openingBalanceMinorUnits = openingBalanceMinorUnits
        self.isArchived = isArchived
        self.isDeleted = isDeleted
        self.recoveryToken = recoveryToken
    }

    private enum CodingKeys: String, CodingKey { case id, name, kind, currencyCode, openingBalanceMinorUnits, isArchived, isDeleted, recoveryToken }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(UUID.self, forKey: .id), name: c.decode(String.self, forKey: .name),
                      kind: c.decode(AccountKind.self, forKey: .kind), currencyCode: c.decode(String.self, forKey: .currencyCode),
                      openingBalanceMinorUnits: c.decode(Int64.self, forKey: .openingBalanceMinorUnits),
                      isArchived: c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false,
                      isDeleted: c.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false,
                      recoveryToken: c.decodeIfPresent(UUID.self, forKey: .recoveryToken))
    }
}

public enum CategoryKind: String, Codable, Sendable { case expense, income }

public struct LedgerCategory: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let kind: CategoryKind

    public init(id: UUID = UUID(), name: String, kind: CategoryKind) {
        self.id = id
        self.name = name
        self.kind = kind
    }
}

public enum LedgerTransactionKind: String, Codable, Sendable { case expense, income, transfer }

public struct LedgerTransaction: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: LedgerTransactionKind
    public let amount: Money
    public let accountID: UUID
    public let counterpartyAccountID: UUID?
    public let categoryID: UUID?
    public let occurredAt: Date
    public let note: String

    public init(id: UUID = UUID(), kind: LedgerTransactionKind, amount: Money, accountID: UUID, counterpartyAccountID: UUID? = nil, categoryID: UUID? = nil, occurredAt: Date, note: String = "") {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.accountID = accountID
        self.counterpartyAccountID = counterpartyAccountID
        self.categoryID = categoryID
        self.occurredAt = occurredAt
        self.note = note
    }
}

public struct LedgerState: Codable, Equatable, Sendable {
    public let baseCurrencyCode: String
    public private(set) var accounts: [LedgerAccount]
    public private(set) var categories: [LedgerCategory]
    public private(set) var transactions: [LedgerTransaction]
    public private(set) var budgets: [BudgetPlan]

    private enum CodingKeys: String, CodingKey {
        case baseCurrencyCode, accounts, categories, transactions, budgets
    }

    public init(baseCurrencyCode: String, accounts: [LedgerAccount] = [], categories: [LedgerCategory] = [], transactions: [LedgerTransaction] = [], budgets: [BudgetPlan] = []) throws {
        self.baseCurrencyCode = try Money(minorUnits: 0, currencyCode: baseCurrencyCode).currencyCode
        self.accounts = accounts
        self.categories = categories
        self.transactions = transactions
        self.budgets = budgets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        baseCurrencyCode = try container.decode(String.self, forKey: .baseCurrencyCode)
        accounts = try container.decode([LedgerAccount].self, forKey: .accounts)
        categories = try container.decode([LedgerCategory].self, forKey: .categories)
        transactions = try container.decode([LedgerTransaction].self, forKey: .transactions)
        budgets = try container.decodeIfPresent([BudgetPlan].self, forKey: .budgets) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(baseCurrencyCode, forKey: .baseCurrencyCode)
        try container.encode(accounts, forKey: .accounts)
        try container.encode(categories, forKey: .categories)
        try container.encode(transactions, forKey: .transactions)
        try container.encode(budgets, forKey: .budgets)
    }

    public mutating func addAccount(_ account: LedgerAccount) throws {
        guard !accounts.contains(where: { $0.name.localizedCaseInsensitiveCompare(account.name) == .orderedSame }) else { throw LedgerError.duplicateAccountName }
        accounts.append(account)
    }

    public mutating func updateAccount(_ account: LedgerAccount) throws {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { throw LedgerError.unknownAccount }
        let previous = accounts[index]
        guard account.currencyCode == previous.currencyCode else { throw LedgerError.accountUnavailable }
        if previous.isDeleted && !account.isDeleted {
            guard let token = account.recoveryToken, token != previous.recoveryToken else { throw LedgerError.accountUnavailable }
        } else if let token = previous.recoveryToken, account.recoveryToken != token {
            throw LedgerError.accountUnavailable
        }
        guard !accounts.contains(where: { $0.id != account.id && $0.name.localizedCaseInsensitiveCompare(account.name) == .orderedSame }) else { throw LedgerError.duplicateAccountName }
        if account.isDeleted && transactions.contains(where: { $0.accountID == account.id || $0.counterpartyAccountID == account.id }) {
            throw LedgerError.accountInUse
        }
        var candidate = self
        candidate.accounts[index] = account
        try candidate.validateAccountTotals()
        accounts[index] = account
    }

    public var activeAccounts: [LedgerAccount] { accounts.filter { !$0.isArchived && !$0.isDeleted } }

    /// Match the display's accumulation order without allowing integer overflow.
    public func validateAccountTotals() throws {
        let visibleIDs = Set(accounts.filter { !$0.isDeleted }.map(\.id))
        var movements: [UUID: Int64] = [:]
        func apply(_ id: UUID, _ amount: Int64, subtract: Bool) throws {
            guard visibleIDs.contains(id) else { return }
            let previous = movements[id, default: 0]
            let result = subtract ? previous.subtractingReportingOverflow(amount) : previous.addingReportingOverflow(amount)
            guard !result.overflow else { throw LedgerError.amountOverflow }
            movements[id] = result.partialValue
        }
        for transaction in transactions {
            switch transaction.kind {
            case .expense:
                try apply(transaction.accountID, transaction.amount.minorUnits, subtract: true)
            case .income:
                try apply(transaction.accountID, transaction.amount.minorUnits, subtract: false)
            case .transfer:
                try apply(transaction.accountID, transaction.amount.minorUnits, subtract: true)
                if let destination = transaction.counterpartyAccountID {
                    try apply(destination, transaction.amount.minorUnits, subtract: false)
                }
            }
        }
        var total: Int64 = 0
        for account in accounts where !account.isDeleted {
            let balance = account.openingBalanceMinorUnits.addingReportingOverflow(movements[account.id, default: 0])
            guard !balance.overflow else { throw LedgerError.amountOverflow }
            let sum = total.addingReportingOverflow(balance.partialValue)
            guard !sum.overflow else { throw LedgerError.amountOverflow }
            total = sum.partialValue
        }
    }

    public mutating func addCategory(_ category: LedgerCategory) throws {
        guard !categories.contains(where: { $0.name.localizedCaseInsensitiveCompare(category.name) == .orderedSame && $0.kind == category.kind }) else { throw LedgerError.duplicateCategoryName }
        categories.append(category)
    }

    public mutating func addBudget(_ plan: BudgetPlan) throws {
        try validateBudget(plan, excludingID: nil)
        budgets.append(plan)
    }

    public mutating func updateBudget(_ plan: BudgetPlan) throws {
        guard let index = budgets.firstIndex(where: { $0.id == plan.id }) else { throw LedgerError.unknownBudget }
        try validateBudget(plan, excludingID: plan.id)
        budgets[index] = plan
    }

    public mutating func deleteBudget(id: UUID) throws {
        guard let index = budgets.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownBudget }
        budgets.remove(at: index)
    }

    public mutating func recordExpense(amount: Money, accountID: UUID, categoryID: UUID, occurredAt: Date, note: String = "") throws {
        transactions.append(try validatedTransaction(id: UUID(), kind: .expense, amount: amount, accountID: accountID, categoryID: categoryID, counterpartyAccountID: nil, occurredAt: occurredAt, note: note))
    }

    public mutating func recordIncome(amount: Money, accountID: UUID, categoryID: UUID, occurredAt: Date, note: String = "") throws {
        transactions.append(try validatedTransaction(id: UUID(), kind: .income, amount: amount, accountID: accountID, categoryID: categoryID, counterpartyAccountID: nil, occurredAt: occurredAt, note: note))
    }

    public mutating func recordTransfer(amount: Money, fromAccountID: UUID, toAccountID: UUID, occurredAt: Date, note: String = "") throws {
        transactions.append(try validatedTransaction(id: UUID(), kind: .transfer, amount: amount, accountID: fromAccountID, categoryID: nil, counterpartyAccountID: toAccountID, occurredAt: occurredAt, note: note))
    }

    public mutating func updateTransaction(id: UUID, kind: LedgerTransactionKind, amount: Money, accountID: UUID, categoryID: UUID?, counterpartyAccountID: UUID?, occurredAt: Date, note: String) throws {
        guard let index = transactions.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownTransaction }
        let original = transactions[index]
        let existingAccounts = Set([original.accountID, original.counterpartyAccountID].compactMap { $0 })
        transactions[index] = try validatedTransaction(id: id, kind: kind, amount: amount, accountID: accountID, categoryID: categoryID, counterpartyAccountID: counterpartyAccountID, occurredAt: occurredAt, note: note, allowedArchived: existingAccounts)
    }

    public mutating func deleteTransaction(id: UUID) throws {
        guard let index = transactions.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownTransaction }
        transactions.remove(at: index)
    }

    public func balance(of accountID: UUID) throws -> Money {
        let account = try account(id: accountID)
        let movements = transactions.reduce(Int64(0)) { total, transaction in
            switch transaction.kind {
            case .expense where transaction.accountID == accountID: total - transaction.amount.minorUnits
            case .income where transaction.accountID == accountID: total + transaction.amount.minorUnits
            case .transfer where transaction.accountID == accountID: total - transaction.amount.minorUnits
            case .transfer where transaction.counterpartyAccountID == accountID: total + transaction.amount.minorUnits
            default: total
            }
        }
        return try Money(minorUnits: account.openingBalanceMinorUnits + movements, currencyCode: account.currencyCode)
    }

    private func validateBudget(_ plan: BudgetPlan, excludingID: UUID?) throws {
        guard plan.plannedMinorUnits > 0 else { throw LedgerError.nonPositiveAmount }
        guard try category(id: plan.categoryID).kind == .expense else { throw LedgerError.wrongCategoryKind }
        guard !budgets.contains(where: { $0.id == plan.id && $0.id != excludingID }) else { throw LedgerError.duplicateBudget }
    }

    private func validatedTransaction(id: UUID, kind: LedgerTransactionKind, amount: Money, accountID: UUID, categoryID: UUID?, counterpartyAccountID: UUID?, occurredAt: Date, note: String, allowedArchived: Set<UUID> = []) throws -> LedgerTransaction {
        try validatePositive(amount)
        let source = try account(id: accountID)
        guard !source.isDeleted && (!source.isArchived || allowedArchived.contains(source.id)) else { throw LedgerError.accountUnavailable }
        guard source.currencyCode == amount.currencyCode else { throw LedgerError.accountCurrencyMismatch }

        switch kind {
        case .expense:
            guard let categoryID else { throw LedgerError.unknownCategory }
            guard try category(id: categoryID).kind == .expense else { throw LedgerError.wrongCategoryKind }
            return .init(id: id, kind: kind, amount: amount, accountID: accountID, categoryID: categoryID, occurredAt: occurredAt, note: note)
        case .income:
            guard let categoryID else { throw LedgerError.unknownCategory }
            guard try category(id: categoryID).kind == .income else { throw LedgerError.wrongCategoryKind }
            return .init(id: id, kind: kind, amount: amount, accountID: accountID, categoryID: categoryID, occurredAt: occurredAt, note: note)
        case .transfer:
            guard let counterpartyAccountID else { throw LedgerError.unknownAccount }
            guard accountID != counterpartyAccountID else { throw LedgerError.sameTransferAccount }
            let destination = try account(id: counterpartyAccountID)
            guard !destination.isDeleted && (!destination.isArchived || allowedArchived.contains(destination.id)) else { throw LedgerError.accountUnavailable }
            guard destination.currencyCode == amount.currencyCode else { throw LedgerError.accountCurrencyMismatch }
            return .init(id: id, kind: kind, amount: amount, accountID: accountID, counterpartyAccountID: counterpartyAccountID, occurredAt: occurredAt, note: note)
        }
    }

    private func account(id: UUID) throws -> LedgerAccount {
        guard let account = accounts.first(where: { $0.id == id }) else { throw LedgerError.unknownAccount }
        return account
    }

    private func category(id: UUID) throws -> LedgerCategory {
        guard let category = categories.first(where: { $0.id == id }) else { throw LedgerError.unknownCategory }
        return category
    }

    private func validatePositive(_ amount: Money) throws {
        guard amount.minorUnits > 0 else { throw LedgerError.nonPositiveAmount }
    }
}

public actor LedgerStore {
    private var state: LedgerState
    public init(initialState: LedgerState) { self.state = initialState }
    public func snapshot() -> LedgerState { state }
    public func replace(with newState: LedgerState) { state = newState }
}
