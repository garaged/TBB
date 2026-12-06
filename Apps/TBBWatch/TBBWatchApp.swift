import Combine
import Foundation
import SwiftUI
@preconcurrency import WatchConnectivity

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
    private var store: WatchOutboxStore?
    private var sending = Set<UUID>()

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

    func refresh() {
        request(.snapshot) { [weak self] reply in
            guard case let .snapshot(snapshot) = reply else { return }
            self?.snapshot = snapshot
        }
        sendPending()
    }

    func enqueue(kind: LedgerTransactionKind, amount: Int64, account: UUID, category: UUID) -> Bool {
        guard let snapshot, let store, amount > 0,
              let money = try? Money(minorUnits: amount, currencyCode: snapshot.currencyCode) else { return false }
        let capture = WatchCapture(spaceID: snapshot.spaceID, kind: kind, amount: money,
                                   accountID: account, categoryID: category, occurredAt: .now)
        do {
            guard try store.enqueue(capture) else { return false }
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
        guard WCSession.default.isReachable else { return }
        for entry in pending where entry.status == .pending && !sending.contains(entry.id) {
            sending.insert(entry.id)
            let capture = entry.capture
            request(.capture(.init(capture: capture))) { [weak self] reply in
                guard let self else { return }
                self.sending.remove(capture.id)
                guard case let .receipt(receipt) = reply else { return }
                do {
                    _ = try self.store?.apply(receipt)
                    self.pending = self.store?.outbox.entries ?? []
                    if receipt.result == .committed { self.refresh() }
                } catch { self.error = true }
            } failure: { [weak self] in self?.sending.remove(capture.id) }
        }
    }

    private func request(_ request: WatchPhoneRequest, completion: @escaping @MainActor (WatchPhoneReply) -> Void,
                         failure: @escaping @MainActor () -> Void = {}) {
        guard WCSession.isSupported(), WCSession.default.isReachable,
              let data = try? JSONEncoder().encode(request) else { failure(); return }
        WCSession.default.sendMessage(["payload": data], replyHandler: { message in
            guard let data = message["payload"] as? Data,
                  let reply = try? JSONDecoder().decode(WatchPhoneReply.self, from: data) else {
                Task { @MainActor in failure() }; return
            }
            Task { @MainActor in completion(reply) }
        }, errorHandler: { _ in Task { @MainActor in failure() } })
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor [weak self] in self?.refresh() }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.refresh() }
    }
}

struct WatchHome: View {
    @ObservedObject var model: WatchModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var discardID: UUID?
    var body: some View {
        NavigationStack {
            List {
                Button(model.concealed ? "Show amounts" : "Hide amounts") { model.concealed.toggle() }
                if let snapshot = model.snapshot {
                    Text(snapshot.spaceName).font(.headline)
                    HStack { Text("Updated"); Text(snapshot.generatedAt, style: .relative) }.font(.caption)
                    if !snapshot.isFresh(at: .now) { Text("Budget data may be out of date").font(.caption) }
                    if snapshot.budgets.isEmpty { Text("No budgets") }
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
                            Text(model.concealed ? "••••" : formatMoney(budget.remainingMinorUnits, snapshot.currencyCode))
                                .accessibilityLabel(model.concealed ? Text("Amount hidden") : Text(formatMoney(budget.remainingMinorUnits, snapshot.currencyCode)))
                        }
                    }
                    NavigationLink("Add transaction") { WatchCaptureView(model: model, snapshot: snapshot) }
                } else {
                    Text("Open TBB on iPhone to refresh")
                }
                Section("Pending") {
                    ForEach(model.pending) { entry in
                        VStack(alignment: .leading) {
                            Text(entry.status == .pending ? "Waiting for iPhone" : "Needs attention")
                            Text(model.concealed ? "••••" : formatMoney(entry.capture.amount.minorUnits, entry.capture.amount.currencyCode))
                                .accessibilityLabel(model.concealed ? Text("Amount hidden") : Text(formatMoney(entry.capture.amount.minorUnits, entry.capture.amount.currencyCode)))
                            Text(entry.capture.occurredAt, style: .date).font(.caption)
                            if entry.status == .needsAttention {
                                Button("Retry") { model.retry(entry.id) }
                                Button("Discard", role: .destructive) { discardID = entry.id }
                            }
                        }
                    }
                }
                Button("Refresh") { model.refresh() }
            }
            .privacySensitive()
            .navigationTitle("TBB")
            .onAppear { model.refresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { model.concealed = true; model.snapshot = nil }
                else { model.refresh() }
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
}

struct WatchCaptureView: View {
    @ObservedObject var model: WatchModel
    let snapshot: WatchSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var kind: LedgerTransactionKind = .expense
    @State private var amount = ""
    @State private var account: UUID?
    @State private var category: UUID?

    var body: some View {
        Group {
        if model.concealed {
            Button("Show amounts") { model.concealed = false }
        } else {
        Form {
            Text(snapshot.spaceName)
            Picker("Type", selection: $kind) {
                Text("Expense").tag(LedgerTransactionKind.expense)
                Text("Income").tag(LedgerTransactionKind.income)
            }.onChange(of: kind) { _, _ in category = nil }
            TextField("Amount", text: $amount)
            Text(snapshot.currencyCode)
            Picker("Account", selection: $account) {
                Text("Choose").tag(Optional<UUID>.none)
                ForEach(snapshot.accounts) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("Category", selection: $category) {
                Text("Choose").tag(Optional<UUID>.none)
                ForEach(snapshot.categories.filter { $0.kind == (kind == .expense ? .expense : .income) }) {
                    Text($0.name).tag(Optional($0.id))
                }
            }
            Button("Save") {
                if let account, let category, let value = parseMoney(amount, snapshot.currencyCode),
                   model.enqueue(kind: kind, amount: value, account: account, category: category) { dismiss() }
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
    guard let decimal = Decimal(string: input, locale: .current) else { return nil }
    let scaled = NSDecimalNumber(decimal: decimal).multiplying(byPowerOf10: currencyDigits(code))
    let rounded = scaled.rounding(accordingToBehavior: NSDecimalNumberHandler(roundingMode: .plain, scale: 0, raiseOnExactness: false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false))
    guard scaled.compare(rounded) == .orderedSame, scaled.compare(.zero) == .orderedDescending,
          scaled.compare(NSDecimalNumber(value: Int64.max)) != .orderedDescending else { return nil }
    return scaled.int64Value
}

private func formatMoney(_ value: Int64, _ code: String) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    return formatter.string(from: NSDecimalNumber(value: value).multiplying(byPowerOf10: -currencyDigits(code))) ?? "••••"
}
