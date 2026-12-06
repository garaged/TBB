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
