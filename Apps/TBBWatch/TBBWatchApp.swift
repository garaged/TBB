import Combine
import Foundation
import os
import SwiftUI
@preconcurrency import WatchConnectivity

private let watchRefreshLog = Logger(subsystem: "org.garaged.TBB.watch", category: "watch-connection")

#if DEBUG && targetEnvironment(simulator)
private enum WatchSimulatorProbe {
    nonisolated static func send(using session: WCSession) {
        session.sendMessage(["rawDiagnosticPing": true], replyHandler: { _ in
            watchRefreshLog.notice("Raw simulator reply callback invoked.")
        }, errorHandler: { error in
            let code = (error as? WCError)?.code.rawValue ?? -1
            watchRefreshLog.notice("Raw simulator probe error code: \(code, privacy: .public)")
        })
    }
}
#endif

@main
struct TBBWatchApp: App {
    @StateObject private var model = WatchModel()
    var body: some Scene { WindowGroup { WatchHome(model: model) } }
}

@MainActor
final class WatchModel: NSObject, ObservableObject {
    @Published var snapshot: WatchSnapshot?
    @Published var pending: [WatchPendingCapture] = []
    @Published var error = false
    @Published var concealed = true
    @Published var confirmed = false
    @Published private(set) var refreshStatus: WatchRefreshStatus = .idle
    @Published private(set) var connectionErrorCode: Int?
    private var store: WatchOutboxStore?
    private var sending = Set<UUID>()
    private var refreshTracker = WatchRefreshTracker()
    private var active = false
    private var refreshRetry: Task<Void, Never>?
    private var refreshTimeout: Task<Void, Never>?
    private var lastReachability: Bool?
    #if DEBUG && targetEnvironment(simulator)
    private var diagnosticProbeSent = false
    #endif

    override init() {
        super.init()
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
            var resourceURL = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try resourceURL.setResourceValues(values)
            store = try WatchOutboxStore(fileURL: directory.appendingPathComponent("watch-outbox.json"))
            pending = store?.outbox.entries ?? []
        } catch { self.error = true }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func setActive(_ value: Bool) {
        let wasActive = active
        active = value
        if value {
            if !wasActive { refreshTracker.allowAutomaticRetries() }
            refreshAutomatically()
        } else {
            refreshRetry?.cancel()
            refreshRetry = nil
            refreshTimeout?.cancel()
            refreshTracker.cancel()
            refreshStatus = refreshTracker.status
            concealed = true
            snapshot = nil
        }
    }

    func activationCompleted(_ succeeded: Bool) {
        guard active else { return }
        if succeeded {
            refreshAutomatically()
        } else {
            refreshRetry?.cancel()
            refreshRetry = nil
            refreshTimeout?.cancel()
            let id = refreshTracker.begin()
            _ = refreshTracker.finish(id, status: .activationFailure)
            refreshStatus = refreshTracker.status
        }
    }

    func refresh() {
        guard active else { refreshStatus = .watchInactive; return }
        refreshRetry?.cancel()
        refreshRetry = nil
        refreshTracker.allowAutomaticRetries()
        performRefresh(attempt: 0)
    }

    private func refreshAutomatically() {
        guard active, refreshTracker.canStartAutomatically(retryScheduled: refreshRetry != nil) else { return }
        performRefresh(attempt: 0)
    }

    func reachabilityChanged(_ reachable: Bool) {
        guard lastReachability != reachable else { return }
        lastReachability = reachable
        refreshAutomatically()
    }

    private func performRefresh(attempt: Int) {
        guard active else { return }
        watchRefreshLog.notice("Watch refresh started.")
        refreshTimeout?.cancel()
        let id = refreshTracker.begin()
        refreshStatus = refreshTracker.status
        connectionErrorCode = nil
        request(.snapshot, completion: { [weak self] reply in
            guard let self else { return }
            let status: WatchRefreshStatus
            switch reply {
            case .snapshot: status = .ready
            case .phoneInactive: status = .phoneInactive
            case .phoneLocked: status = .phoneLocked
            case .noBudget: status = .noBudget
            case .unavailable: status = .phoneUnavailable
            case .invalidRequest, .receipt: status = .invalidResponse
            }
            guard self.finishRefresh(id, status: status, attempt: attempt) else { return }
            if case let .snapshot(snapshot) = reply { self.snapshot = snapshot }
        }, failure: { [weak self] status, code in
            _ = self?.finishRefresh(id, status: status, attempt: attempt, errorCode: code)
        })
        if refreshStatus == .connecting {
            refreshTimeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 10_000_000_000) } catch { return }
                _ = self?.finishRefresh(id, status: .requestTimedOut, attempt: attempt)
            }
        }
        sendPending()
    }

    @discardableResult
    private func finishRefresh(_ id: UUID, status: WatchRefreshStatus, attempt: Int, errorCode: Int? = nil) -> Bool {
        guard refreshTracker.finish(id, status: status) else {
            watchRefreshLog.notice("Watch refresh result ignored because the request is no longer current.")
            return false
        }
        watchRefreshLog.notice("Watch refresh completed with status: \(String(describing: status), privacy: .public)")
        refreshTimeout?.cancel()
        refreshStatus = refreshTracker.status
        connectionErrorCode = errorCode
        if let delay = WatchRefreshRetryPolicy.delaySeconds(after: status, attempt: attempt) {
            refreshRetry = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: delay * 1_000_000_000) } catch { return }
                guard let self, self.active else { return }
                self.refreshRetry = nil
                self.performRefresh(attempt: attempt + 1)
            }
        } else if WatchRefreshRetryPolicy.delaySeconds(after: status, attempt: 0) != nil {
            refreshTracker.stopAutomaticRetries()
        }
        return true
    }

    func enqueue(kind: LedgerTransactionKind, amount: Int64, account: UUID, category: UUID, occurredAt: Date) -> Bool {
        guard let snapshot, let store, amount > 0,
              let money = try? Money(minorUnits: amount, currencyCode: snapshot.currencyCode) else { return false }
        let capture = WatchCapture(spaceID: snapshot.spaceID, kind: kind, amount: money,
                                   accountID: account, categoryID: category, occurredAt: occurredAt)
        do {
            guard try store.enqueue(capture) else { return false }
            confirmed = false
            pending = store.outbox.entries
            sendPending()
            return true
        } catch { self.error = true; return false }
    }

    func retry(_ id: UUID) {
        do { try store?.retry(id); pending = store?.outbox.entries ?? []; sendPending() }
        catch { self.error = true }
    }

    func discard(_ id: UUID) {
        do { try store?.discard(id); pending = store?.outbox.entries ?? [] }
        catch { self.error = true }
    }

    private func sendPending() {
        guard active, WCSession.isSupported(), WCSession.default.isReachable, sending.count < 4 else { return }
        let batch = pending.filter { $0.status == .pending && !sending.contains($0.id) }
            .prefix(4 - sending.count)
        for entry in batch {
            sending.insert(entry.id)
            let capture = entry.capture
            request(.capture(.init(capture: capture)), completion: { [weak self] reply in
                guard let self else { return }
                self.sending.remove(capture.id)
                guard case let .receipt(receipt) = reply else { return }
                do {
                    guard let store = self.store, try store.apply(receipt) else { return }
                    self.pending = store.outbox.entries
                    if receipt.result == .committed {
                        self.confirmed = true
                        self.refresh()
                    }
                    if receipt.result == .rejected { self.sendPending() }
                } catch { self.error = true }
            }, failure: { [weak self] _, _ in self?.sending.remove(capture.id) })
        }
    }

    private func request(_ request: WatchPhoneRequest, completion: @escaping @MainActor @Sendable (WatchPhoneReply) -> Void,
                         failure: @escaping @MainActor @Sendable (WatchRefreshStatus, Int?) -> Void = { _, _ in }) {
        guard WCSession.isSupported() else { failure(.unsupported, nil); return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            if session.activationState == .notActivated { session.activate() }
            failure(.activating, nil)
            return
        }
        guard session.isReachable else { failure(.unreachable, nil); return }
        #if DEBUG && targetEnvironment(simulator)
        if !diagnosticProbeSent {
            diagnosticProbeSent = true
            watchRefreshLog.notice("Starting simulator reply probe.")
            WatchSimulatorProbe.send(using: session)
            session.sendMessage(
                ["diagnosticPing": true],
                replyHandler: WatchMessageCallbacks.replyHandler(
                    completion: { _ in watchRefreshLog.notice("Simulator reply probe succeeded.") },
                    failure: { _, _ in watchRefreshLog.notice("Simulator reply probe failed.") }
                ),
                errorHandler: WatchMessageCallbacks.errorHandler(
                    failure: { _, _ in watchRefreshLog.notice("Simulator reply probe failed.") }
                )
            )
        }
        #endif
        guard let data = try? JSONEncoder().encode(request) else { failure(.invalidResponse, nil); return }
        session.sendMessage(
            ["payload": data],
            replyHandler: WatchMessageCallbacks.replyHandler(completion: completion, failure: failure),
            errorHandler: WatchMessageCallbacks.errorHandler(failure: failure)
        )
    }
}

extension WatchModel: WCSessionDelegate {
    #if DEBUG && targetEnvironment(simulator)
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message["directDiagnosticPing"] as? Bool == true {
            watchRefreshLog.notice("Simulator direct phone message received.")
        }
    }
    #endif
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let succeeded = activationState == .activated && error == nil
        Task { @MainActor [weak self] in self?.activationCompleted(succeeded) }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in self?.reachabilityChanged(reachable) }
    }
}

struct WatchHome: View {
    @ObservedObject var model: WatchModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var discardID: UUID?
    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
            List {
                if model.confirmed { Text("Saved to iPhone") }
                if model.pending.contains(where: { $0.status == .needsAttention }) {
                    Label("Needs attention", systemImage: "exclamationmark.circle")
                } else if !model.pending.isEmpty {
                    Label("Waiting for iPhone", systemImage: "clock")
                }
                if let snapshot = model.snapshot {
                    Text(snapshot.spaceName).font(.headline)
                    NavigationLink { WatchCaptureView(model: model, snapshot: snapshot, initialKind: .expense) } label: {
                        Label("Add expense", systemImage: "minus.circle")
                    }
                    NavigationLink { WatchCaptureView(model: model, snapshot: snapshot, initialKind: .income) } label: {
                        Label("Add income", systemImage: "plus.circle")
                    }
                    Button { model.concealed.toggle() } label: {
                        if model.concealed { Text("Show amounts") } else { Text("Hide amounts") }
                    }
                    HStack {
                        Text("Updated")
                        Text(snapshot.generatedAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                    }.font(.caption)
                    if !snapshot.isFresh(at: timeline.date) { Text("Budget data may be out of date").font(.caption) }
                    if snapshot.budgets.isEmpty {
                        Text("No budgets")
                        Text("Add a budget on iPhone.").font(.caption)
                    }
                    ForEach(snapshot.budgets) { budget in
                        VStack(alignment: .leading) {
                            Text(budget.categoryName)
                            switch budget.alert {
                            case "warning": Text("Near limit")
                            case "exceeded": Text("Limit reached")
                            default: Text("On track")
                            }
                            switch budget.cadence {
                            case .week: Text("Week").font(.caption)
                            case .month: Text("Month").font(.caption)
                            case .quarter: Text("Quarter").font(.caption)
                            case .year: Text("Year").font(.caption)
                            }
                            Text("Remaining").font(.caption)
                            Text(model.concealed ? "••••" : formatMoney(budget.remainingMinorUnits, snapshot.currencyCode))
                                .accessibilityLabel(model.concealed ? Text("Amount hidden") : Text(formatMoney(budget.remainingMinorUnits, snapshot.currencyCode)))
                        }
                    }
                } else {
                    Text("Open TBB on iPhone to refresh")
                }
                if !model.pending.isEmpty {
                Section("Pending") {
                    ForEach(model.pending) { entry in
                        VStack(alignment: .leading) {
                            if entry.status == .pending { Text("Waiting for iPhone") }
                            else { Text("Needs attention") }
                            if entry.capture.kind == .expense { Text("Expense") }
                            else { Text("Income") }
                            if let snapshot = model.snapshot, snapshot.spaceID == entry.capture.spaceID,
                               let category = snapshot.categories.first(where: { $0.id == entry.capture.categoryID }) {
                                Text(category.name).font(.caption)
                            }
                            Text(model.concealed ? "••••" : formatMoney(entry.capture.amount.minorUnits, entry.capture.amount.currencyCode))
                                .accessibilityLabel(model.concealed ? Text("Amount hidden") : Text(formatMoney(entry.capture.amount.minorUnits, entry.capture.amount.currencyCode)))
                            Text(entry.capture.occurredAt, style: .date).font(.caption)
                            if entry.status == .needsAttention {
                                Text("Check the budget and access on iPhone").font(.caption)
                                Button("Retry") { model.retry(entry.id) }
                                Button("Discard", role: .destructive) { discardID = entry.id }
                            }
                        }
                    }
                }
                }
                Button("Refresh") { model.refresh() }
                refreshFeedback
            }
            }
            .privacySensitive()
            .navigationTitle("TBB")
            .onAppear { model.setActive(scenePhase == .active) }
            .onChange(of: scenePhase) { _, phase in
                model.setActive(phase == .active)
            }
            .alert("Unable to save pending transactions", isPresented: $model.error) { Button("OK") {} }
            .confirmationDialog("Discard pending transaction?", isPresented: Binding(
                get: { discardID != nil }, set: { if !$0 { discardID = nil } }
            )) {
                Button("Discard", role: .destructive) {
                    if let discardID { model.discard(discardID) }
                    discardID = nil
                }
                Button("Cancel", role: .cancel) { discardID = nil }
            }
        }
    }

    @ViewBuilder
    private var refreshFeedback: some View {
        switch model.refreshStatus {
        case .idle: EmptyView()
        case .connecting: ProgressView("Refreshing…")
        case .activating: Text("Connecting to iPhone…")
        case .activationFailure: Text("Connection could not start. Try Refresh.")
        case .unsupported: Text("Watch connection is unavailable.")
        case .unreachable: Text("iPhone is not reachable. Open TBB on the paired iPhone.")
        case .watchInactive: Text("Open TBB on the Watch and try again.")
        case .phoneInactive: Text("Open TBB on iPhone and try again.")
        case .phoneLocked: Text("Unlock TBB on iPhone and try again.")
        case .phoneUnavailable: Text("TBB on iPhone is not ready. Try again.")
        case .noBudget: Text("No budget is available on iPhone.")
        case .invalidResponse: Text("Could not read the reply. Update both apps.")
        case .transportFailure:
            VStack(alignment: .leading) {
                Text("Watch connection failed.")
                if let code = model.connectionErrorCode {
                    HStack { Text("Error code"); Text(verbatim: String(code)) }
                }
            }
        case .requestTimedOut: Text("No reply was received in time.")
        case .ready: Text("Refresh complete")
        }
    }
}

struct WatchCaptureView: View {
    @ObservedObject var model: WatchModel
    let snapshot: WatchSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var kind: LedgerTransactionKind
    @State private var amount = ""
    @State private var account: UUID?
    @State private var category: UUID?
    @State private var occurredAt = Date()

    init(model: WatchModel, snapshot: WatchSnapshot, initialKind: LedgerTransactionKind) {
        self.model = model
        self.snapshot = snapshot
        _kind = State(initialValue: initialKind)
        _account = State(initialValue: WatchCaptureDefaults.account(in: snapshot))
        _category = State(initialValue: WatchCaptureDefaults.category(in: snapshot, kind: initialKind))
    }

    var body: some View {
        Group {
        if model.snapshot?.spaceID != snapshot.spaceID {
            Text("Open TBB on iPhone to refresh")
            Button("Refresh") { model.refresh() }
        } else if model.concealed {
            Button("Show amounts") { model.concealed = false }
        } else {
        Form {
            Button("Hide amounts") { model.concealed = true }
            Text(snapshot.spaceName)
            Picker("Type", selection: $kind) {
                Text("Expense").tag(LedgerTransactionKind.expense)
                Text("Income").tag(LedgerTransactionKind.income)
            }.onChange(of: kind) { _, value in
                category = WatchCaptureDefaults.category(in: snapshot, kind: value)
            }
            TextField("Amount", text: $amount)
            Text(snapshot.currencyCode)
            Picker("Account", selection: $account) {
                Text("Choose").tag(Optional<UUID>.none)
                ForEach(snapshot.accounts) { Text($0.name).tag(Optional($0.id)) }
            }
            if snapshot.accounts.isEmpty { Text("Add an account on iPhone first.").font(.caption) }
            Picker("Category", selection: $category) {
                Text("Choose").tag(Optional<UUID>.none)
                ForEach(snapshot.categories.filter { $0.kind == (kind == .expense ? .expense : .income) }) {
                    Text($0.name).tag(Optional($0.id))
                }
            }
            if !snapshot.categories.contains(where: { $0.kind == (kind == .expense ? .expense : .income) }) {
                Text("Add a matching category on iPhone first.").font(.caption)
            }
            DisclosureGroup("Date and time") {
                DatePicker("Date", selection: $occurredAt, displayedComponents: [.date, .hourAndMinute])
            }
            Button("Save") {
                if let account, let category, let value = parseMoney(amount, snapshot.currencyCode),
                   model.enqueue(kind: kind, amount: value, account: account, category: category, occurredAt: occurredAt) { dismiss() }
            }.disabled(account == nil || category == nil || parseMoney(amount, snapshot.currencyCode) == nil)
        }.privacySensitive()
        }
        }.navigationTitle("Add transaction")
    }
}

private func currencyDigits(_ code: String) -> Int16 {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    return Int16(formatter.maximumFractionDigits)
}

private func parseMoney(_ input: String, _ code: String) -> Int64? {
    WatchAmountParser.minorUnits(input, fractionDigits: Int(currencyDigits(code)),
                                 decimalSeparator: Locale.current.decimalSeparator ?? ".")
}

private func formatMoney(_ value: Int64, _ code: String) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    return formatter.string(from: NSDecimalNumber(value: value).multiplying(byPowerOf10: -currencyDigits(code))) ?? "••••"
}
