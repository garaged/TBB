#if canImport(SwiftUI) && canImport(CoreData)
import SwiftUI
import TBBFoundation

struct LedgerHomeView: View {
    let privacyMode: PrivacyMode
    @ObservedObject var model: LedgerViewModel
    @State private var showingAccountEntry = false
    @State private var editingAccount: LedgerAccount?
    @State private var showingTransactionEntry = false
    @State private var editingTransaction: LedgerTransaction?
    @State private var transactionPendingDeletion: LedgerTransaction?

    var body: some View {
        List {
            Section {
                Text(totalBalanceText).font(.system(size: 32, weight: .bold, design: .rounded))
                    .accessibilityLabel(privacyMode == .concealed ? String(localized: "Amounts hidden") : totalBalanceText)
                    .accessibilityIdentifier("overview.available")
            } header: { Text("Available") }

            Section {
                NavigationLink { TBBGuideView() } label: { Label("How to use TBB", systemImage: "questionmark.circle") }
            }

            Section("Accounts") {
                if model.state.activeAccounts.isEmpty {
                    if model.state.accounts.contains(where: { $0.isArchived && !$0.isDeleted }) {
                        Text("No active accounts. Restore an archived account or add a new one.").foregroundStyle(.secondary)
                    } else {
                        ContentUnavailableView("Add your first account", systemImage: "wallet.bifold", description: Text("Start with cash, checking, savings, or a credit card."))
                    }
                } else {
                    ForEach(model.state.activeAccounts) { account in
                        Button { editingAccount = account } label: { HStack {
                            Label(account.name, systemImage: icon(for: account.kind))
                            Spacer()
                            Text(display(model.balance(for: account))).monospacedDigit()
                        } }.buttonStyle(.plain)
                            .accessibilityHint("Opens account editing")
                            .accessibilityIdentifier("account.\(account.id.uuidString)")
                    }
                }
                Button { showingAccountEntry = true } label: { Label("Add account", systemImage: "plus.circle.fill") }.accessibilityIdentifier("account.add")
            }

            if model.state.accounts.contains(where: { $0.isArchived && !$0.isDeleted }) {
                Section("Archived accounts") {
                    ForEach(model.state.accounts.filter { $0.isArchived && !$0.isDeleted }) { account in
                        Button { editingAccount = account } label: {
                            HStack {
                                Label(account.name, systemImage: icon(for: account.kind))
                                Spacer()
                                Text(display(model.balance(for: account))).monospacedDigit()
                            }
                        }.buttonStyle(.plain).accessibilityHint("Opens account editing")
                            .accessibilityIdentifier("account.\(account.id.uuidString)")
                    }
                }
            }

            if model.state.accounts.contains(where: { $0.isDeleted }) {
                Section {
                    NavigationLink("Restore removed accounts") {
                        List {
                            Text("Restore an account before retrying a pending Watch transaction.").font(.footnote)
                            ForEach(model.state.accounts.filter { $0.isDeleted }) { account in
                                Button { model.restoreRemovedAccount(account) } label: {
                                    Label(account.name, systemImage: "arrow.uturn.backward.circle")
                                }
                            }
                        }.navigationTitle("Restore removed accounts")
                    }
                }
            }

            Section("Recent activity") {
                if model.state.transactions.isEmpty {
                    Text("Record your first expense, income, or transfer.").foregroundStyle(.secondary)
                } else {
                    ForEach(model.state.transactions.sorted(by: { $0.occurredAt > $1.occurredAt })) { transaction in
                        Button { editingTransaction = transaction } label: {
                            transactionRow(transaction)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens transaction editing")
                        .accessibilityIdentifier("activity.\(transaction.id.uuidString)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Edit") { editingTransaction = transaction }
                                .tint(.accentColor)
                            Button("Delete", role: .destructive) { transactionPendingDeletion = transaction }
                        }
                        .contextMenu {
                            Button("Edit transaction") { editingTransaction = transaction }
                            Button("Delete transaction", role: .destructive) { transactionPendingDeletion = transaction }
                        }
                    }
                }
                Button { showingTransactionEntry = true } label: { Label("Record transaction", systemImage: "plus.circle.fill") }
                    .accessibilityIdentifier("activity.add")
                    .disabled(model.state.activeAccounts.isEmpty)
            }
        }
        .navigationTitle("Overview")
        .sheet(isPresented: $showingAccountEntry) {
            AccountEntryView(baseCurrencyCode: model.state.baseCurrencyCode) { name, kind, openingBalance in
                model.addAccount(name: name, kind: kind, openingBalanceMinorUnits: openingBalance)
            }
        }
        .sheet(item: $editingAccount) { account in
            AccountEditView(account: account, privacyMode: privacyMode,
                hasHistory: model.state.transactions.contains { $0.accountID == account.id || $0.counterpartyAccountID == account.id }) { name, kind, opening, archived, deleted in
                    try model.updateAccount(account, name: name, kind: kind, openingBalanceMinorUnits: opening,
                                            isArchived: archived, isDeleted: deleted)
                }
        }
        .sheet(isPresented: $showingTransactionEntry) {
            TransactionEntryView(state: model.state, privacyMode: privacyMode) { kind, amount, account, category, destination, occurredAt, note in
                model.record(
                    kind: kind,
                    minorUnits: CurrencyFormatter.minorUnits(from: amount),
                    accountID: account,
                    categoryID: category,
                    destinationID: destination,
                    occurredAt: occurredAt,
                    note: note
                )
            }
        }
        .sheet(item: $editingTransaction) { transaction in
            TransactionEntryView(state: model.state, transaction: transaction, privacyMode: privacyMode,
                                 onDelete: { model.delete(transactionID: transaction.id) }) { kind, amount, account, category, destination, occurredAt, note in
                model.update(
                    transactionID: transaction.id,
                    kind: kind,
                    minorUnits: CurrencyFormatter.minorUnits(from: amount),
                    accountID: account,
                    categoryID: category,
                    destinationID: destination,
                    occurredAt: occurredAt,
                    note: note
                )
            }
        }
        .alert("Delete transaction?", isPresented: Binding(
            get: { transactionPendingDeletion != nil },
            set: { if !$0 { transactionPendingDeletion = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let transactionPendingDeletion {
                    model.delete(transactionID: transactionPendingDeletion.id)
                }
                transactionPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { transactionPendingDeletion = nil }
        } message: {
            Text("This permanently removes the transaction and recalculates affected balances and dashboard periods.")
        }
        .alert("Could not update budget", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })) {
            Button("OK", role: .cancel) { model.dismissError() }
        } message: { Text(model.errorMessage ?? "") }
    }

    private func transactionRow(_ transaction: LedgerTransaction) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(model.categoryName(for: transaction.categoryID))
                if !transaction.note.isEmpty { Text(transaction.note).font(.footnote).foregroundStyle(.secondary) }
                Text(transaction.occurredAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(display(transaction.amount)).monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }

    private var totalBalanceText: String {
        let total = model.state.accounts.filter { !$0.isDeleted }.reduce(Int64(0)) { $0 + model.balance(for: $1).minorUnits }
        return display(try! Money(minorUnits: total, currencyCode: model.state.baseCurrencyCode))
    }

    private func display(_ money: Money) -> String {
        privacyMode.displayAmount(CurrencyFormatter.string(minorUnits: money.minorUnits, currencyCode: money.currencyCode))
    }

    private func icon(for kind: AccountKind) -> String {
        switch kind { case .cash: "banknote"; case .checking: "building.columns"; case .savings: "archivebox"; case .creditCard: "creditcard" }
    }
}

private struct TBBGuideView: View {
    var body: some View {
        List {
            Section("Get started") {
                Text("1. In Overview, add an account with its opening balance.")
                Text("2. Record an expense or income. Choose its account and category, then save.")
                Text("3. In Budgets, add expense categories and plans. Each plan tracks spending in its category and carries its balance forward.")
                Text("4. Use Dashboard to review activity by period. Use the eye to hide amounts on this device.")
            }
            Section("More help") {
                NavigationLink("Household and sharing") {
                    guideDetail("Household and sharing", "In Household, select or create a budget space. The owner can share it through iCloud and manage participants. Changes appear as iCloud syncs; use Refresh household data to reload the local view.")
                }
                NavigationLink("Backups and restore") {
                    guideDetail("Backups and restore", "In Household, export the selected budget. Password encryption protects the file; keep the backup password safe. Restore previews a file and creates a separate private copy without replacing existing budgets.")
                }
                NavigationLink("Privacy and security") {
                    guideDetail("Privacy and security", "The eye hides amounts on this device; it does not encrypt or change shared records. Use the lock to configure local protection. The backup password is separate from the app lock.")
                }
                NavigationLink("Using Apple Watch") {
                    guideDetail("Using Apple Watch", "Open and unlock TBB on the paired iPhone and select a budget. On Watch, refresh, show amounts, then add an expense or income. A pending transaction is queued until the iPhone confirms it; check Needs attention if delivery is rejected.")
                }
            }
        }
        .navigationTitle("How to use TBB")
    }

    private func guideDetail(_ title: LocalizedStringKey, _ description: LocalizedStringKey) -> some View {
        List { Text(description) }.navigationTitle(title)
    }
}

private struct AccountEditView: View {
    let account: LedgerAccount
    let privacyMode: PrivacyMode
    let hasHistory: Bool
    let onSave: (String, AccountKind, Int64, Bool, Bool) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: AccountKind
    @State private var opening: String
    @State private var archived: Bool
    @State private var confirmDelete = false
    @State private var errorMessage: String?

    init(account: LedgerAccount, privacyMode: PrivacyMode, hasHistory: Bool,
         onSave: @escaping (String, AccountKind, Int64, Bool, Bool) throws -> Void) {
        self.account = account
        self.privacyMode = privacyMode
        self.hasHistory = hasHistory
        self.onSave = onSave
        _name = State(initialValue: account.name)
        _kind = State(initialValue: account.kind)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 2
        let value = NSDecimalNumber(value: account.openingBalanceMinorUnits).multiplying(byPowerOf10: -2)
        _opening = State(initialValue: formatter.string(from: value) ?? CurrencyFormatter.inputString(minorUnits: account.openingBalanceMinorUnits))
        _archived = State(initialValue: account.isArchived)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Account name", text: $name).accessibilityIdentifier("account.name")
                Picker("Type", selection: $kind) {
                    Text("Cash").tag(AccountKind.cash)
                    Text("Checking").tag(AccountKind.checking)
                    Text("Savings").tag(AccountKind.savings)
                    Text("Credit card").tag(AccountKind.creditCard)
                }
                if privacyMode == .concealed {
                    SecureField("Opening balance", text: $opening).accessibilityLabel("Amount hidden")
                } else {
                    TextField("Opening balance", text: $opening)
                }
                Text("Currency: \(account.currencyCode)").foregroundStyle(.secondary)
                if parsedOpening == nil {
                    Text("Enter a valid amount with at most two decimal places.").font(.footnote).foregroundStyle(.secondary)
                }
                Text("Changing the opening balance recalculates this account and the total.").font(.footnote)
                Toggle("Archive account", isOn: $archived)
                Text("Archived accounts keep their history and balance but cannot be used for new transactions.").font(.footnote)
                Section {
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                        .disabled(hasHistory).accessibilityIdentifier("account.delete")
                    if hasHistory { Text("Accounts with transactions cannot be deleted. Archive them instead.").font(.footnote) }
                }
            }
            .navigationTitle("Edit account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(deleted: false) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsedOpening == nil)
                }
            }
            .confirmationDialog("Delete account?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) { save(deleted: true) }.accessibilityIdentifier("account.confirmDelete")
                Button("Cancel", role: .cancel) { }.accessibilityIdentifier("account.cancelDelete")
            } message: {
                Text("This removes the account from view and totals. Its record is kept for sync; pending Watch transactions may need attention.")
            }
            .alert("Could not update account", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save(deleted: Bool) {
        do {
            if deleted {
                try onSave(account.name, account.kind, account.openingBalanceMinorUnits, account.isArchived, true)
            } else {
                guard let amount = parsedOpening else { return }
                try onSave(name, kind, amount, archived, false)
            }
            dismiss()
        } catch LedgerError.duplicateAccountName {
            errorMessage = String(localized: "An account with that name already exists.")
        } catch LedgerError.accountInUse {
            errorMessage = String(localized: "Accounts with transactions cannot be deleted. Archive them instead.")
        } catch LedgerError.amountOverflow {
            errorMessage = String(localized: "This opening balance is too large for the account or total.")
        } catch {
            errorMessage = String(localized: "TBB could not save that account. Please try again.")
        }
    }

    private var parsedOpening: Int64? {
        AccountOpeningAmountParser.minorUnits(opening, decimalSeparator: Locale.current.decimalSeparator ?? ".")
    }
}

private struct AccountEntryView: View {
    let baseCurrencyCode: String
    let onSave: (String, AccountKind, Int64) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: AccountKind = .checking
    @State private var openingBalance = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Account name", text: $name).accessibilityIdentifier("account.name")
                Picker("Type", selection: $kind) { Text("Cash").tag(AccountKind.cash); Text("Checking").tag(AccountKind.checking); Text("Savings").tag(AccountKind.savings); Text("Credit card").tag(AccountKind.creditCard) }
                TextField("Opening balance", text: $openingBalance)
                Text("Currency: \(baseCurrencyCode)").foregroundStyle(.secondary)
            }.navigationTitle("New account").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { onSave(name.trimmingCharacters(in: .whitespacesAndNewlines), kind, CurrencyFormatter.minorUnits(from: openingBalance)); dismiss() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
    }
}

private struct TransactionEntryView: View {
    let state: LedgerState
    let transactionID: UUID?
    let privacyMode: PrivacyMode
    let onDelete: (() -> Bool)?
    let onSave: (LedgerTransactionKind, String, UUID, UUID?, UUID?, Date, String) -> Void
    let retainedAccountIDs: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    @State private var kind: LedgerTransactionKind
    @State private var amount: String
    @State private var accountID: UUID?
    @State private var categoryID: UUID?
    @State private var destinationID: UUID?
    @State private var occurredAt: Date
    @State private var note: String
    @State private var confirmingDelete = false
    @State private var deletionFailed = false

    init(
        state: LedgerState,
        transaction: LedgerTransaction? = nil,
        privacyMode: PrivacyMode,
        onDelete: (() -> Bool)? = nil,
        onSave: @escaping (LedgerTransactionKind, String, UUID, UUID?, UUID?, Date, String) -> Void
    ) {
        self.state = state
        transactionID = transaction?.id
        self.privacyMode = privacyMode
        self.onDelete = onDelete
        self.onSave = onSave
        retainedAccountIDs = Set([transaction?.accountID, transaction?.counterpartyAccountID].compactMap { $0 })
        _kind = State(initialValue: transaction?.kind ?? .expense)
        _amount = State(initialValue: transaction.map { CurrencyFormatter.inputString(minorUnits: $0.amount.minorUnits) } ?? "")
        _accountID = State(initialValue: transaction?.accountID)
        _categoryID = State(initialValue: transaction?.categoryID)
        _destinationID = State(initialValue: transaction?.counterpartyAccountID)
        _occurredAt = State(initialValue: transaction?.occurredAt ?? Date())
        _note = State(initialValue: transaction?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) { Text("Expense").tag(LedgerTransactionKind.expense); Text("Income").tag(LedgerTransactionKind.income); Text("Transfer").tag(LedgerTransactionKind.transfer) }
                if transactionID != nil && privacyMode == .concealed {
                    SecureField("Amount", text: $amount)
                        .accessibilityLabel("Amount hidden")
                } else {
                    TextField("Amount", text: $amount).accessibilityIdentifier("activity.amount")
                }
                DatePicker("Date and time", selection: $occurredAt, displayedComponents: [.date, .hourAndMinute])
                Picker("Account", selection: $accountID) { Text("Select account").tag(UUID?.none); ForEach(eligibleAccounts) { Text($0.name).tag(Optional($0.id)) } }.accessibilityIdentifier("activity.account")
                if kind == .transfer {
                    Picker("To account", selection: $destinationID) { Text("Select destination").tag(UUID?.none); ForEach(eligibleAccounts) { Text($0.name).tag(Optional($0.id)) } }
                } else {
                    Picker("Category", selection: $categoryID) { Text("Select category").tag(UUID?.none); ForEach(state.categories.filter { $0.kind == (kind == .expense ? .expense : .income) }) { Text($0.name).tag(Optional($0.id)) } }.accessibilityIdentifier("activity.category")
                }
                TextField("Note (optional)", text: $note).accessibilityIdentifier("activity.note")
                if onDelete != nil {
                    Section {
                        Button("Delete transaction", role: .destructive) { confirmingDelete = true }.accessibilityIdentifier("activity.delete")
                    }
                }
            }.navigationTitle(transactionID == nil ? String(localized: "New transaction") : String(localized: "Edit transaction")).toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(transactionID == nil ? String(localized: "Save") : String(localized: "Update")) {
                        if let accountID {
                            onSave(kind, amount, accountID, categoryID, destinationID, occurredAt, note)
                            dismiss()
                        }
                    }
                    .disabled(accountID == nil || CurrencyFormatter.minorUnits(from: amount) <= 0 || (kind == .transfer ? destinationID == nil : categoryID == nil))
                }
            }
            .confirmationDialog("Delete transaction?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if onDelete?() == true { dismiss() } else { deletionFailed = true }
                }.accessibilityIdentifier("activity.confirmDelete")
                Button("Cancel", role: .cancel) { }.accessibilityIdentifier("activity.cancelDelete")
            } message: {
                Text("This permanently removes the transaction and recalculates affected balances and dashboard periods.")
            }
            .alert("Could not update budget", isPresented: $deletionFailed) {
                Button("OK", role: .cancel) { }
            } message: { Text("TBB could not delete that transaction.") }
        }
    }

    private var eligibleAccounts: [LedgerAccount] {
        state.accounts.filter { !$0.isDeleted && (!$0.isArchived || retainedAccountIDs.contains($0.id)) }
    }
}

enum CurrencyFormatter {
    static func string(minorUnits: Int64, currencyCode: String) -> String {
        let formatter = NumberFormatter(); formatter.numberStyle = .currency; formatter.currencyCode = currencyCode
        return formatter.string(from: NSNumber(value: Double(minorUnits) / 100)) ?? "\(minorUnits) \(currencyCode)"
    }

    static func inputString(minorUnits: Int64) -> String {
        NSDecimalNumber(decimal: Decimal(minorUnits) / 100).stringValue
    }

    static func minorUnits(from text: String) -> Int64 {
        guard let decimal = Decimal(string: text, locale: .current) else { return 0 }
        return NSDecimalNumber(decimal: decimal * 100).rounding(accordingToBehavior: nil).int64Value
    }
}
#endif
