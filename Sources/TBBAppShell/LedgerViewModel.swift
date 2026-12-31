#if canImport(SwiftUI) && canImport(CoreData)
import Combine
import CoreData
import Foundation
#if canImport(CloudKit)
import CloudKit
#endif
import TBBFoundation

#if DEBUG && os(iOS) && targetEnvironment(simulator)
enum TBBUITestMode {
    static let enabled = ProcessInfo.processInfo.environment["TBB_UI_TEST_MODE"] == "1"
}
#endif

@MainActor
final class LedgerViewModel: ObservableObject {
    @Published private(set) var state: LedgerState
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var spaces: [StoredBudgetSpace] = []
    @Published private(set) var activeSpace: StoredBudgetSpace? = nil
    @Published private(set) var householdRefreshMessage: String? = nil

    private var store: CoreDataLedgerStore?
    private let budgetNotifications = BudgetNotificationCoordinator()

    func watchSnapshot() -> WatchSnapshot? {
        guard let activeSpace else { return nil }
        let space = BudgetSpace(id: activeSpace.id, name: activeSpace.name, scope: activeSpace.scope, role: activeSpace.role)
        return WatchSnapshot.make(space: space, state: state, now: .now)
    }

    func recordWatchCapture(_ capture: WatchCapture) -> WatchDeliveryResult {
        guard let store else { return .retryLater }
        do {
            switch try store.recordWatchCapture(capture) {
            case .accepted, .alreadyProcessed:
                if activeSpace?.id == capture.spaceID {
                    state = try store.load(spaceID: capture.spaceID)
                    budgetNotifications.refresh(state: state)
                }
                return .committed
            case .wrongSpace, .notWritable, .invalid, .identityConflict:
                return .rejected
            }
        } catch LedgerPersistenceError.unknownBudgetSpace {
            return .rejected
        } catch {
            return .retryLater
        }
    }

    init() {
        do {
            #if DEBUG && os(iOS) && targetEnvironment(simulator)
            let persistentStore = try CoreDataLedgerStore(inMemory: TBBUITestMode.enabled)
            #else
            let persistentStore = try CoreDataLedgerStore()
            #endif
            store = persistentStore
            let active = try persistentStore.defaultBudgetSpace(baseCurrencyCode: "MXN")
            var initial = try persistentStore.load(spaceID: active.id)
            #if DEBUG && os(iOS) && targetEnvironment(simulator)
            if TBBUITestMode.enabled {
                let wallet = try LedgerAccount(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    name: "Test Wallet", kind: .cash, currencyCode: "MXN", openingBalanceMinorUnits: 10_000)
                let spare = try LedgerAccount(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                    name: "Test Spare", kind: .checking, currencyCode: "MXN")
                let food = LedgerCategory(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Test Food", kind: .expense)
                try initial.addAccount(wallet); try initial.addAccount(spare); try initial.addCategory(food)
                let transaction = LedgerTransaction(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, kind: .expense,
                    amount: try Money(minorUnits: 1_250, currencyCode: "MXN"), accountID: wallet.id, categoryID: food.id,
                    occurredAt: Date(timeIntervalSince1970: 1_704_067_200), note: "Test lunch")
                initial = try LedgerState(baseCurrencyCode: initial.baseCurrencyCode, accounts: initial.accounts,
                    categories: initial.categories, transactions: [transaction], budgets: initial.budgets)
                try persistentStore.save(initial, in: active.id)
            }
            #endif
            state = initial
            activeSpace = active
            spaces = try persistentStore.budgetSpaces(baseCurrencyCode: "MXN")
            seedCategoriesIfNeeded()
            budgetNotifications.refresh(state: state)
        } catch {
            store = nil
            state = try! LedgerState(baseCurrencyCode: "MXN")
            errorMessage = String(localized: "TBB could not open local budget storage.")
        }
    }

    func addAccount(name: String, kind: AccountKind, openingBalanceMinorUnits: Int64 = 0) {
        do {
            try state.addAccount(.init(name: name, kind: kind, currencyCode: state.baseCurrencyCode, openingBalanceMinorUnits: openingBalanceMinorUnits))
            try persist()
        } catch {
            errorMessage = String(localized: "TBB could not add that account. Account names must be unique.")
        }
    }

    func updateAccount(_ account: LedgerAccount, name: String, kind: AccountKind,
                       openingBalanceMinorUnits: Int64, isArchived: Bool, isDeleted: Bool = false, recoveryToken: UUID? = nil) throws {
        guard let store, let activeSpace else { throw LedgerPersistenceError.unknownBudgetSpace }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CategoryCreationError.emptyName }
        let changed = try LedgerAccount(id: account.id, name: trimmed, kind: kind, currencyCode: account.currencyCode,
            openingBalanceMinorUnits: openingBalanceMinorUnits, isArchived: isArchived, isDeleted: isDeleted,
            recoveryToken: recoveryToken ?? account.recoveryToken)
        state = try store.updateAccount(changed, in: activeSpace.id)
    }

    func restoreRemovedAccount(_ account: LedgerAccount) {
        do {
            try updateAccount(account, name: account.name, kind: account.kind, openingBalanceMinorUnits: account.openingBalanceMinorUnits,
                              isArchived: false, recoveryToken: UUID())
        } catch {
            errorMessage = String(localized: "TBB could not restore that account. Please try again.")
        }
    }

    func addCategory(name: String, kind: CategoryKind) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw CategoryCreationError.emptyName }
        guard let store, let activeSpace else { throw LedgerPersistenceError.unknownBudgetSpace }
        var updated = state
        try updated.addCategory(.init(name: name, kind: kind))
        try store.saveCategoryChange(updated, in: activeSpace.id)
        state = updated
    }

    func addBudget(categoryID: UUID, cadence: BudgetCadence, minorUnits: Int64, startsAt: Date) {
        do {
            try state.addBudget(.init(categoryID: categoryID, cadence: cadence, plannedMinorUnits: minorUnits, startsAt: startsAt))
            try persist()
            budgetNotifications.requestAuthorizationAndRefresh(state: state)
        } catch {
            errorMessage = String(localized: "TBB could not add that budget. Check the category and amount.")
        }
    }

    func updateBudget(id: UUID, categoryID: UUID, cadence: BudgetCadence, minorUnits: Int64, startsAt: Date) {
        do {
            try state.updateBudget(.init(id: id, categoryID: categoryID, cadence: cadence, plannedMinorUnits: minorUnits, startsAt: startsAt))
            try persist()
            budgetNotifications.refresh(state: state)
        } catch {
            errorMessage = String(localized: "TBB could not update that budget. Check the category and amount.")
        }
    }

    func deleteBudget(id: UUID) {
        do {
            try state.deleteBudget(id: id)
            try persist()
        } catch {
            errorMessage = String(localized: "TBB could not delete that budget.")
        }
    }

    func record(kind: LedgerTransactionKind, minorUnits: Int64, accountID: UUID, categoryID: UUID?, destinationID: UUID?, occurredAt: Date, note: String) {
        do {
            let amount = try Money(minorUnits: minorUnits, currencyCode: state.baseCurrencyCode)
            switch kind {
            case .expense:
                guard let categoryID else { return }
                try state.recordExpense(amount: amount, accountID: accountID, categoryID: categoryID, occurredAt: occurredAt, note: note)
            case .income:
                guard let categoryID else { return }
                try state.recordIncome(amount: amount, accountID: accountID, categoryID: categoryID, occurredAt: occurredAt, note: note)
            case .transfer:
                guard let destinationID else { return }
                try state.recordTransfer(amount: amount, fromAccountID: accountID, toAccountID: destinationID, occurredAt: occurredAt, note: note)
            }
            try persist()
            budgetNotifications.refresh(state: state)
        } catch {
            errorMessage = String(localized: "TBB could not record that transaction. Check the account, category, and amount.")
        }
    }

    func update(transactionID: UUID, kind: LedgerTransactionKind, minorUnits: Int64, accountID: UUID, categoryID: UUID?, destinationID: UUID?, occurredAt: Date, note: String) {
        do {
            try state.updateTransaction(
                id: transactionID,
                kind: kind,
                amount: Money(minorUnits: minorUnits, currencyCode: state.baseCurrencyCode),
                accountID: accountID,
                categoryID: categoryID,
                counterpartyAccountID: destinationID,
                occurredAt: occurredAt,
                note: note
            )
            try persist()
            budgetNotifications.refresh(state: state)
        } catch {
            errorMessage = String(localized: "TBB could not update that transaction. Check the account, category, and amount.")
        }
    }

    @discardableResult
    func delete(transactionID: UUID) -> Bool {
        do {
            guard let store, let activeSpace else { throw LedgerPersistenceError.unknownBudgetSpace }
            state = try store.deleteTransaction(id: transactionID, in: activeSpace.id)
            budgetNotifications.refresh(state: state)
            errorMessage = nil
            return true
        } catch {
            errorMessage = String(localized: "TBB could not delete that transaction.")
            return false
        }
    }

    func exportSnapshot(for id: UUID) throws -> LedgerState {
        guard let store else { throw LedgerPersistenceError.unknownBudgetSpace }
        return try store.load(spaceID: id)
    }

    #if canImport(CommonCrypto) && canImport(CryptoKit) && canImport(Security)
    func restore(_ preview: BackupPreview, name: String) throws {
        guard let store else { throw LedgerPersistenceError.privateCloudStoreUnavailable }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = try store.restorePrivateCopy(preview, name: trimmed)
        // The insert has committed. Publishing the validated snapshot needs no second fetch.
        let copy = StoredBudgetSpace(id: id, name: trimmed, scope: .privateSpace, role: .owner)
        spaces.append(copy)
        activeSpace = copy
        state = preview.ledger
        budgetNotifications.refresh(state: state)
    }
    #endif

    func createBudgetSpace(name: String) -> Bool {
        guard let store else {
            errorMessage = String(localized: "TBB could not access local budget storage.")
            return false
        }
        do {
            let result = try store.createPrivateBudget(name: name, baseCurrencyCode: state.baseCurrencyCode)
            let created = StoredBudgetSpace(id: result.id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), scope: .privateSpace, role: .owner)
            spaces.append(created)
            activeSpace = created
            state = result.state
            budgetNotifications.refresh(state: state)
            return true
        } catch LedgerPersistenceError.invalidBudgetSpaceName {
            errorMessage = String(localized: "Enter a budget name between 1 and 80 characters.")
        } catch {
            errorMessage = String(localized: "TBB could not create this budget.")
        }
        return false
    }

    func selectBudgetSpace(id: UUID) {
        do {
            guard let selected = spaces.first(where: { $0.id == id }) else { return }
            state = try store?.load(spaceID: id) ?? state
            activeSpace = selected
            budgetNotifications.refresh(state: state)
        } catch {
            errorMessage = String(localized: "TBB could not open that household budget.")
        }
    }

    func renameActiveBudgetSpace(to name: String) -> Bool {
        guard let store, let activeSpace else { return false }
        do {
            try store.renameBudgetSpace(id: activeSpace.id, to: name)
            try refreshSpaces()
            return true
        } catch LedgerPersistenceError.invalidBudgetSpaceName {
            errorMessage = String(localized: "Enter a budget name between 1 and 80 characters.")
        } catch {
            errorMessage = String(localized: "TBB could not rename this budget.")
        }
        return false
    }

    #if canImport(CloudKit)
    func createOrFetchShareForActiveSpace() async -> CloudKitShareSession? {
        guard let store, let activeSpace else {
            errorMessage = String(localized: "TBB could not prepare household sharing.")
            return nil
        }
        do {
            let session = try await store.createOrFetchShare(for: activeSpace.id)
            try refreshSpaces()
            return session
        } catch {
            #if DEBUG
            print("TBB CloudKit sharing failed: \(error)")
            #endif
            errorMessage = householdSharingMessage(for: error)
            return nil
        }
    }

    func acceptShareInvitation(_ metadata: CKShare.Metadata) {
        guard let store else {
            errorMessage = String(localized: "TBB could not access local budget storage.")
            return
        }
        householdRefreshMessage = String(localized: "Accepting the invitation…")
        Task {
            do {
                try await store.accept(metadata)
                householdRefreshMessage = String(localized: "Invitation accepted. Waiting for iCloud to import the budget.")
                _ = refreshHouseholdAfterImport()
            } catch {
                householdRefreshMessage = nil
                errorMessage = String(localized: "TBB could not accept this invitation. Check your iCloud account and connection, then open the invitation again.")
            }
        }
    }

    func cloudImportFinished(_ notification: Notification) {
        guard let store, store.ownsCloudEvent(from: notification.object),
              let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
              event.type == .import, event.endDate != nil else { return }
        guard event.succeeded else {
            householdRefreshMessage = String(localized: "iCloud could not import changes. Check your connection and try again.")
            return
        }
        if refreshHouseholdAfterImport() {
            householdRefreshMessage = String(localized: "iCloud import completed. Check the budget picker for shared budgets.")
        }
    }

    @discardableResult
    private func refreshHouseholdAfterImport() -> Bool {
        guard let store else { return false }
        do {
            try store.refreshLocalView()
            try refreshSpaces()
            if let activeSpace {
                state = try store.load(spaceID: activeSpace.id)
            }
            budgetNotifications.refresh(state: state)
            return true
        } catch {
            householdRefreshMessage = nil
            errorMessage = String(localized: "TBB could not refresh household budgets. Please try again.")
            return false
        }
    }

    func refreshHouseholdData() {
        guard let store else {
            householdRefreshMessage = nil
            errorMessage = String(localized: "TBB could not access local budget storage.")
            return
        }
        do {
            try store.refreshLocalView()
            try refreshSpaces()
            if let activeSpace {
                state = try store.load(spaceID: activeSpace.id)
            }
            budgetNotifications.refresh(state: state)
            householdRefreshMessage = String(localized: "Local data refreshed. iCloud sync happens automatically and may take time.")
        } catch {
            householdRefreshMessage = nil
            errorMessage = String(localized: "TBB could not refresh household data. Please try again.")
        }
    }
    #endif

    #if canImport(CloudKit)
    private func householdSharingMessage(for error: Error) -> String {
        if let cloudError = error as? CKError {
            switch cloudError.code {
            case .notAuthenticated:
                return String(localized: "Sign in to iCloud in Settings, enable iCloud Drive, then close and reopen TBB before sharing.")
            case .accountTemporarilyUnavailable:
                return String(localized: "Your iCloud account is not ready for sharing yet. Wait a moment, then try again.")
            case .networkUnavailable, .networkFailure:
                return String(localized: "TBB needs an internet connection to start household sharing. Check the connection and try again.")
            default:
                break
            }
        }

        if let persistenceError = error as? LedgerPersistenceError {
            switch persistenceError {
            case .cloudContainerUnavailable:
                return String(localized: "TBB started in local-only mode because CloudKit could not load. Reinstall the current build, then check the Xcode console.")
            case .privateCloudStoreUnavailable:
                return String(localized: "TBB could not configure its private CloudKit store. Reinstall the current build, then check the Xcode console.")
            case .sharingUnavailable:
                return String(localized: "iCloud sharing is unavailable in this build. Confirm the CloudKit container is enabled for TBB, then reinstall and try again.")
            default:
                break
            }
        }

        return String(localized: "TBB could not start iCloud sharing. Confirm this device is signed in to iCloud, then try again.")
    }
    #endif

    func balance(for account: LedgerAccount) -> Money {
        (try? state.balance(of: account.id)) ?? (try! Money(minorUnits: 0, currencyCode: account.currencyCode))
    }

    func categoryName(for id: UUID?) -> String {
        state.categories.first(where: { $0.id == id })?.name ?? String(localized: "Transfer")
    }

    func dismissError() { errorMessage = nil }

    private func seedCategoriesIfNeeded() {
        guard state.categories.isEmpty else { return }
        do {
            try state.addCategory(.init(name: "General", kind: .expense))
            try state.addCategory(.init(name: "Income", kind: .income))
            try persist()
        } catch {
            errorMessage = String(localized: "TBB could not prepare default categories.")
        }
    }

    private func persist() throws {
        if let activeSpace {
            try store?.save(state, in: activeSpace.id)
        } else {
            try store?.save(state)
        }
        try refreshSpaces()
    }

    private func refreshSpaces() throws {
        guard let store else { return }
        spaces = try store.budgetSpaces(baseCurrencyCode: state.baseCurrencyCode)
        if let activeSpace {
            self.activeSpace = try spaces.first(where: { $0.id == activeSpace.id }) ?? store.defaultBudgetSpace(baseCurrencyCode: state.baseCurrencyCode)
        } else {
            self.activeSpace = try store.defaultBudgetSpace(baseCurrencyCode: state.baseCurrencyCode)
        }
    }
}

enum CategoryCreationError: Error { case emptyName }
#endif
