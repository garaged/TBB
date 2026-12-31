import Foundation
import Testing
@testable import TBBFoundation

@Test func openingBalanceInputIsExactSignedAndBounded() {
    #expect(AccountOpeningAmountParser.minorUnits("-12,34", decimalSeparator: ",") == -1234)
    #expect(AccountOpeningAmountParser.minorUnits("0", decimalSeparator: ".") == 0)
    #expect(AccountOpeningAmountParser.minorUnits("92233720368547758.07", decimalSeparator: ".") == Int64.max)
    #expect(AccountOpeningAmountParser.minorUnits("-92233720368547758.08", decimalSeparator: ".") == Int64.min)
    for input in ["1.234", "92233720368547758.08", "-92233720368547758.09", "", "1.2.3", "abc"] {
        #expect(AccountOpeningAmountParser.minorUnits(input, decimalSeparator: ".") == nil)
    }
}

@Test func accountEditCannotOverflowAnExistingBalanceOrOverview() throws {
    var state = try LedgerState(baseCurrencyCode: "MXN")
    let first = try LedgerAccount(name: "One", kind: .cash, currencyCode: "MXN")
    let second = try LedgerAccount(name: "Two", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 1)
    try state.addAccount(first); try state.addAccount(second)
    let invalid = try LedgerAccount(id: first.id, name: first.name, kind: first.kind, currencyCode: first.currencyCode, openingBalanceMinorUnits: Int64.max)
    #expect(throws: LedgerError.amountOverflow) { try state.updateAccount(invalid) }
    #expect(state.accounts.first == first)
}

@Test func accountManagementPreservesHistoryAndRejectsReferencedDeletion() throws {
    var state = try LedgerState(baseCurrencyCode: "MXN")
    let a = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 1000)
    let b = try LedgerAccount(name: "Bank", kind: .checking, currencyCode: "MXN")
    let category = LedgerCategory(name: "Food", kind: .expense)
    try state.addAccount(a); try state.addAccount(b); try state.addCategory(category)
    try state.recordTransfer(amount: Money(minorUnits: 200, currencyCode: "MXN"), fromAccountID: a.id, toAccountID: b.id, occurredAt: .now)
    let edited = try LedgerAccount(id: a.id, name: "Wallet", kind: .savings, currencyCode: "MXN", openingBalanceMinorUnits: 1500, isArchived: true)
    try state.updateAccount(edited)
    #expect(try state.balance(of: a.id).minorUnits == 1300)
    #expect(state.activeAccounts.map(\.id) == [b.id])
    #expect(state.transactions.count == 1)
    #expect(throws: LedgerError.accountUnavailable) {
        try state.recordExpense(amount: Money(minorUnits: 100, currencyCode: "MXN"), accountID: a.id, categoryID: category.id, occurredAt: .now)
    }
    let original = try #require(state.transactions.first)
    try state.updateTransaction(id: original.id, kind: original.kind, amount: original.amount, accountID: a.id,
        categoryID: nil, counterpartyAccountID: b.id, occurredAt: original.occurredAt, note: "Updated")
    for account in [edited, b] {
        let deleted = try LedgerAccount(id: account.id, name: account.name, kind: account.kind, currencyCode: account.currencyCode,
            openingBalanceMinorUnits: account.openingBalanceMinorUnits, isDeleted: true)
        #expect(throws: LedgerError.accountInUse) { try state.updateAccount(deleted) }
    }
    let wrongCurrency = try LedgerAccount(id: a.id, name: "Wallet", kind: .cash, currencyCode: "USD")
    #expect(throws: LedgerError.accountUnavailable) { try state.updateAccount(wrongCurrency) }
    try state.updateAccount(LedgerAccount(id: a.id, name: "Wallet", kind: .savings, currencyCode: "MXN", openingBalanceMinorUnits: 1500))
    #expect(state.activeAccounts.count == 2)
}

@Test func deletedUnusedAccountAndOldAccountEncodingAreCompatible() throws {
    struct OldAccount: Codable { let id: UUID; let name: String; let kind: AccountKind; let currencyCode: String; let openingBalanceMinorUnits: Int64 }
    let old = OldAccount(id: UUID(), name: "Old", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 0)
    let decoded = try JSONDecoder().decode(LedgerAccount.self, from: JSONEncoder().encode(old))
    #expect(!decoded.isArchived && !decoded.isDeleted)
    var state = try LedgerState(baseCurrencyCode: "MXN")
    try state.addAccount(decoded)
    let deleted = try LedgerAccount(id: decoded.id, name: decoded.name, kind: decoded.kind, currencyCode: decoded.currencyCode, isDeleted: true)
    try state.updateAccount(deleted)
    #expect(state.activeAccounts.isEmpty)
    #expect(try JSONDecoder().decode(LedgerState.self, from: JSONEncoder().encode(state)) == state)
    #expect(try BackupLedgerValidator.validate(state) == state)
    #expect(throws: LedgerError.accountUnavailable) { try state.updateAccount(decoded) }
    let recovery = UUID()
    let restored = try LedgerAccount(id: decoded.id, name: decoded.name, kind: decoded.kind, currencyCode: decoded.currencyCode, recoveryToken: recovery)
    try state.updateAccount(restored)
    #expect(state.activeAccounts == [restored])
    let deletedAgain = try LedgerAccount(id: decoded.id, name: decoded.name, kind: decoded.kind, currencyCode: decoded.currencyCode, isDeleted: true, recoveryToken: recovery)
    try state.updateAccount(deletedAgain)
    #expect(throws: LedgerError.accountUnavailable) { try state.updateAccount(restored) }
}

@Test func ledgerUsesExactMinorUnitsAndCalculatesBalances() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let checking = try LedgerAccount(name: "Checking", kind: .checking, currencyCode: "MXN", openingBalanceMinorUnits: 10_000)
    let groceries = LedgerCategory(name: "Groceries", kind: .expense)
    let salary = LedgerCategory(name: "Salary", kind: .income)
    try ledger.addAccount(checking)
    try ledger.addCategory(groceries)
    try ledger.addCategory(salary)

    try ledger.recordExpense(amount: Money(minorUnits: 1_250, currencyCode: "MXN"), accountID: checking.id, categoryID: groceries.id, occurredAt: .now)
    try ledger.recordIncome(amount: Money(minorUnits: 2_500, currencyCode: "MXN"), accountID: checking.id, categoryID: salary.id, occurredAt: .now)

    #expect(try ledger.balance(of: checking.id) == Money(minorUnits: 11_250, currencyCode: "MXN"))
}

@Test func ledgerPreservesUserSelectedOccurrenceDateAndTime() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let food = LedgerCategory(name: "Food", kind: .expense)
    let occurredAt = Date(timeIntervalSince1970: 1_704_112_496) // 2024-01-01T12:34:56Z
    try ledger.addAccount(cash)
    try ledger.addCategory(food)

    try ledger.recordExpense(amount: Money(minorUnits: 1_500, currencyCode: "MXN"), accountID: cash.id, categoryID: food.id, occurredAt: occurredAt)

    #expect(ledger.transactions.first?.occurredAt == occurredAt)
    let january = DashboardNavigator(period: .month, anchor: occurredAt, timeZone: TimeZone(secondsFromGMT: 0)!).range
    #expect(LedgerInsights.summarize(state: ledger, range: january).expenseMinorUnits == 1_500)
}

@Test func ledgerUpdatesTransactionWithoutChangingItsIdentity() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let food = LedgerCategory(name: "Food", kind: .expense)
    let salary = LedgerCategory(name: "Salary", kind: .income)
    let editedDate = Date(timeIntervalSince1970: 1_706_788_800) // 2024-02-01T12:00:00Z
    try ledger.addAccount(cash)
    try ledger.addCategory(food)
    try ledger.addCategory(salary)
    try ledger.recordExpense(amount: Money(minorUnits: 1_500, currencyCode: "MXN"), accountID: cash.id, categoryID: food.id, occurredAt: .now, note: "Lunch")
    let transactionID = try #require(ledger.transactions.first?.id)

    try ledger.updateTransaction(
        id: transactionID,
        kind: .income,
        amount: Money(minorUnits: 4_200, currencyCode: "MXN"),
        accountID: cash.id,
        categoryID: salary.id,
        counterpartyAccountID: nil,
        occurredAt: editedDate,
        note: "Corrected salary"
    )

    let updated = try #require(ledger.transactions.first)
    #expect(updated.id == transactionID)
    #expect(updated.kind == .income)
    #expect(updated.amount.minorUnits == 4_200)
    #expect(updated.categoryID == salary.id)
    #expect(updated.occurredAt == editedDate)
    #expect(updated.note == "Corrected salary")
    #expect(try ledger.balance(of: cash.id).minorUnits == 4_200)
}

@Test func ledgerRejectsInvalidEditWithoutMutatingTheExistingTransaction() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let food = LedgerCategory(name: "Food", kind: .expense)
    try ledger.addAccount(cash)
    try ledger.addCategory(food)
    try ledger.recordExpense(amount: Money(minorUnits: 500, currencyCode: "MXN"), accountID: cash.id, categoryID: food.id, occurredAt: .now)
    let original = try #require(ledger.transactions.first)

    #expect(throws: LedgerError.sameTransferAccount) {
        try ledger.updateTransaction(
            id: original.id,
            kind: .transfer,
            amount: Money(minorUnits: 500, currencyCode: "MXN"),
            accountID: cash.id,
            categoryID: nil,
            counterpartyAccountID: cash.id,
            occurredAt: .now,
            note: ""
        )
    }

    #expect(ledger.transactions == [original])
}

@Test func ledgerDeletesTransactionAndRecalculatesBalance() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 2_000)
    let food = LedgerCategory(name: "Food", kind: .expense)
    try ledger.addAccount(cash)
    try ledger.addCategory(food)
    try ledger.recordExpense(amount: Money(minorUnits: 500, currencyCode: "MXN"), accountID: cash.id, categoryID: food.id, occurredAt: .now)
    let transactionID = try #require(ledger.transactions.first?.id)

    try ledger.deleteTransaction(id: transactionID)

    #expect(ledger.transactions.isEmpty)
    #expect(try ledger.balance(of: cash.id).minorUnits == 2_000)
    #expect(throws: LedgerError.unknownTransaction) {
        try ledger.deleteTransaction(id: transactionID)
    }
}

@Test func transfersPreserveTotalAcrossAccounts() throws {
    var ledger = try LedgerState(baseCurrencyCode: "USD")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "USD", openingBalanceMinorUnits: 10_000)
    let savings = try LedgerAccount(name: "Savings", kind: .savings, currencyCode: "USD")
    try ledger.addAccount(cash)
    try ledger.addAccount(savings)

    try ledger.recordTransfer(amount: Money(minorUnits: 3_000, currencyCode: "USD"), fromAccountID: cash.id, toAccountID: savings.id, occurredAt: .now)

    #expect(try ledger.balance(of: cash.id).minorUnits == 7_000)
    #expect(try ledger.balance(of: savings.id).minorUnits == 3_000)
}

@Test func ledgerRejectsInvalidFinancialMutations() throws {
    var ledger = try LedgerState(baseCurrencyCode: "MXN")
    let cash = try LedgerAccount(name: "Cash", kind: .cash, currencyCode: "MXN")
    let transport = LedgerCategory(name: "Transport", kind: .expense)
    try ledger.addAccount(cash)
    try ledger.addCategory(transport)

    #expect(throws: LedgerError.nonPositiveAmount) {
        try ledger.recordExpense(amount: Money(minorUnits: 0, currencyCode: "MXN"), accountID: cash.id, categoryID: transport.id, occurredAt: .now)
    }
    #expect(throws: LedgerError.sameTransferAccount) {
        try ledger.recordTransfer(amount: Money(minorUnits: 100, currencyCode: "MXN"), fromAccountID: cash.id, toAccountID: cash.id, occurredAt: .now)
    }
}
