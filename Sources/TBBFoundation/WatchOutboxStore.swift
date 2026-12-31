import Foundation

/// Stores queued captures before delivery. Callers surface all errors; an
/// unreadable file is never silently replaced by an empty queue.
@MainActor
public final class WatchOutboxStore {
    public private(set) var outbox: WatchOutbox
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            outbox = try JSONDecoder().decode(WatchOutbox.self, from: Data(contentsOf: fileURL))
        } else {
            outbox = WatchOutbox()
        }
    }

    @discardableResult
    public func enqueue(_ capture: WatchCapture) throws -> Bool {
        var next = outbox
        guard next.enqueue(capture) else { return false }
        try persist(next)
        return true
    }

    @discardableResult
    public func apply(_ receipt: WatchCaptureReceipt) throws -> Bool {
        var next = outbox
        guard next.apply(receipt) else { return false }
        try persist(next)
        return true
    }

    public func retry(_ id: UUID) throws {
        var next = outbox
        next.retry(id)
        try persist(next)
    }

    public func discard(_ id: UUID) throws {
        var next = outbox
        next.discard(id)
        try persist(next)
    }

    private func persist(_ next: WatchOutbox) throws {
        let data = try JSONEncoder().encode(next)
        #if os(iOS) || os(watchOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
        outbox = next
    }
}

/// Production delivery scheduling over the durable queue. Transport remains
/// outside this type so lost, duplicated, and delayed replies can be exercised.
@MainActor
public final class WatchPendingDelivery {
    private let store: WatchOutboxStore
    private var sending = Set<UUID>()

    public init(store: WatchOutboxStore) { self.store = store }

    public func beginBatch(limit: Int = 4) -> [WatchCapture] {
        guard limit > sending.count else { return [] }
        let captures = store.outbox.entries.filter { $0.status == .pending && !sending.contains($0.id) }
            .prefix(limit - sending.count).map(\.capture)
        for capture in captures { sending.insert(capture.id) }
        return captures
    }

    public func failed(_ id: UUID) { sending.remove(id) }

    @discardableResult
    public func complete(_ id: UUID, reply: WatchPhoneReply) throws -> WatchDeliveryResult? {
        guard sending.remove(id) != nil, case let .receipt(receipt) = reply,
              receipt.captureID == id, try store.apply(receipt) else { return nil }
        return receipt.result
    }
}
