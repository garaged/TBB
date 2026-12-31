#if canImport(CoreData)
import Foundation
import Testing
@testable import TBBFoundation

/// Exercises the production queue scheduler, wire router and ledger storage;
/// only transport is simulated. It is not a WatchConnectivity or iCloud test.
@MainActor
private final class DeliveryIntegrationFixture {
    let directory: URL
    let url: URL
    let phone: CoreDataLedgerStore
    let space: StoredBudgetSpace
    let other: StoredBudgetSpace
    let account: LedgerAccount
    let category: LedgerCategory
    let capture: WatchCapture
    var queue: WatchOutboxStore
    var delivery: WatchPendingDelivery

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("queue.json")
        phone = try CoreDataLedgerStore(inMemory: true)
        space = try phone.defaultBudgetSpace(baseCurrencyCode: "MXN")
        let created = try phone.createPrivateBudget(name: "Other", baseCurrencyCode: "MXN")
        other = StoredBudgetSpace(id: created.id, name: "Other", scope: .privateSpace, role: .owner)
        account = try LedgerAccount(name: "Wallet", kind: .cash, currencyCode: "MXN")
        category = LedgerCategory(name: "Food", kind: .expense)
        var state = try phone.load(spaceID: space.id)
        try state.addAccount(account); try state.addCategory(category)
        try phone.save(state, in: space.id)
        capture = WatchCapture(spaceID: space.id, kind: .expense, amount: try Money(minorUnits: 425, currencyCode: "MXN"),
                               accountID: account.id, categoryID: category.id, occurredAt: Date(timeIntervalSince1970: 1000))
        queue = try WatchOutboxStore(fileURL: url)
        delivery = WatchPendingDelivery(store: queue)
    }

    func restartWatch() throws {
        queue = try WatchOutboxStore(fileURL: url)
        delivery = WatchPendingDelivery(store: queue)
    }

    func response(_ capture: WatchCapture, active: Bool = true, unlocked: Bool = true) throws -> WatchPhoneReply {
        let data = try JSONEncoder().encode(WatchPhoneRequest.capture(.init(capture: capture)))
        let response = WatchPhoneRequestRouter.respond(to: data, active: active, unlocked: unlocked, available: true,
            snapshot: { nil }, capture: { [phone = self.phone] item in
                do {
                    switch try phone.recordWatchCapture(item) {
                    case .accepted, .alreadyProcessed: return .committed
                    case .wrongSpace, .notWritable, .invalid, .identityConflict: return .rejected
                    }
                } catch LedgerPersistenceError.unknownBudgetSpace { return .rejected }
                catch { return .retryLater }
            })
        let bytes = try #require(response)
        return try JSONDecoder().decode(WatchPhoneReply.self, from: bytes)
    }

    func cleanup() { try? FileManager.default.removeItem(at: directory) }
}

@Test @MainActor func deliverySurvivesOfflineRestartAndLostAcknowledgementWithoutChangingSpace() throws {
    let f = try DeliveryIntegrationFixture(); defer { f.cleanup() }
    #expect(try f.queue.enqueue(f.capture))
    #if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
    let beforeDelivery = try f.phone.load(spaceID: f.space.id)
    let archive = try BackupArchive.encode(name: "Home", ledger: beforeDelivery, password: "test")
    #expect(try BackupArchive.preflight(archive, password: "test").ledger.transactions.isEmpty)
    #endif
    #expect(f.delivery.beginBatch() == [f.capture])
    f.delivery.failed(f.capture.id) // disconnected before phone received it
    try f.restartWatch()
    #expect(f.delivery.beginBatch() == [f.capture])
    let first = try f.response(f.capture) // phone commits, acknowledgement is lost
    guard case let .receipt(receipt) = first else { Issue.record("Expected receipt"); return }
    #expect(receipt.result == .committed)
    try f.restartWatch()
    #expect(f.delivery.beginBatch() == [f.capture])
    let retry = try f.response(f.capture)
    #expect(try f.delivery.complete(f.capture.id, reply: retry) == .committed)
    #expect(try WatchOutboxStore(fileURL: f.url).outbox.entries.isEmpty)
    #expect(try f.phone.load(spaceID: f.space.id).transactions.map(\.id) == [f.capture.id])
    #expect(try f.phone.load(spaceID: f.other.id).transactions.isEmpty)
    #expect(try f.delivery.complete(f.capture.id, reply: retry) == nil)
}

@Test @MainActor func deliveryIgnoresMismatchedReceiptsAndRespectsBatchLimit() throws {
    let f = try DeliveryIntegrationFixture(); defer { f.cleanup() }
    let other = WatchCapture(spaceID: f.capture.spaceID, kind: .expense, amount: f.capture.amount,
                             accountID: f.capture.accountID, categoryID: f.capture.categoryID, occurredAt: f.capture.occurredAt)
    #expect(try f.queue.enqueue(f.capture)); #expect(try f.queue.enqueue(other))
    #expect(f.delivery.beginBatch(limit: 1) == [f.capture])
    #expect(f.delivery.beginBatch(limit: 1).isEmpty)
    let wrong = WatchPhoneReply.receipt(.init(captureID: other.id, spaceID: other.spaceID, result: .committed))
    #expect(try f.delivery.complete(f.capture.id, reply: wrong) == nil)
    #expect(f.queue.outbox.entries.count == 2)
    #expect(f.delivery.beginBatch(limit: 1) == [f.capture])
}

@Test @MainActor func deliveryRetainsRejectedCaptureAndRetriesAfterAccountRecovery() throws {
    let f = try DeliveryIntegrationFixture(); defer { f.cleanup() }
    #expect(try f.queue.enqueue(f.capture))
    #expect(f.delivery.beginBatch() == [f.capture])
    #expect(try f.response(f.capture, active: false) == .phoneInactive)
    #expect(try f.delivery.complete(f.capture.id, reply: .phoneLocked) == nil)
    #expect(f.queue.outbox.entries.first?.status == .pending)
    #expect(f.delivery.beginBatch() == [f.capture])
    let deleted = try LedgerAccount(id: f.account.id, name: f.account.name, kind: f.account.kind,
                                    currencyCode: f.account.currencyCode, isDeleted: true)
    _ = try f.phone.updateAccount(deleted, in: f.space.id)
    #expect(try f.delivery.complete(f.capture.id, reply: f.response(f.capture)) == .rejected)
    try f.restartWatch()
    #expect(f.queue.outbox.entries.first?.status == .needsAttention)
    #expect(f.delivery.beginBatch().isEmpty)
    let restored = try LedgerAccount(id: f.account.id, name: f.account.name, kind: f.account.kind,
                                     currencyCode: f.account.currencyCode, recoveryToken: UUID())
    _ = try f.phone.updateAccount(restored, in: f.space.id)
    try f.queue.retry(f.capture.id)
    #expect(f.delivery.beginBatch() == [f.capture])
    #expect(try f.delivery.complete(f.capture.id, reply: f.response(f.capture)) == .committed)
    #expect(try f.phone.load(spaceID: f.space.id).transactions.map(\.id) == [f.capture.id])
}

@Test @MainActor func phoneRouterDoesNotTouchLedgerWhenLockedOrInactive() throws {
    let f = try DeliveryIntegrationFixture(); defer { f.cleanup() }
    #expect(try f.response(f.capture, unlocked: false) == .phoneLocked)
    #expect(try f.response(f.capture, active: false) == .phoneInactive)
    #expect(try f.phone.load(spaceID: f.space.id).transactions.isEmpty)
    var accesses = 0
    let data = try JSONEncoder().encode(WatchPhoneRequest.snapshot)
    let routed = WatchPhoneRequestRouter.respond(to: data, active: true, unlocked: false, available: true,
        snapshot: { accesses += 1; return nil }, capture: { _ in accesses += 1; return .committed })
    let reply = try #require(routed)
    #expect(try JSONDecoder().decode(WatchPhoneReply.self, from: reply) == .phoneLocked)
    #expect(accesses == 0)
}
#endif
