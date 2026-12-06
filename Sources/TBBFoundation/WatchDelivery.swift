import Foundation

/// Versioned request, always carrying the original capture identity and space.
public struct WatchCaptureRequest: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public let version: Int
    public let capture: WatchCapture

    public init(capture: WatchCapture) {
        self.version = Self.currentVersion
        self.capture = capture
    }
}

public enum WatchDeliveryResult: String, Codable, Equatable, Sendable {
    case committed
    case retryLater
    case rejected
}

public struct WatchCaptureReceipt: Codable, Equatable, Sendable {
    public let captureID: UUID
    public let spaceID: UUID
    public let result: WatchDeliveryResult

    public init(captureID: UUID, spaceID: UUID, result: WatchDeliveryResult) {
        self.captureID = captureID
        self.spaceID = spaceID
        self.result = result
    }
}

public enum WatchPhoneRequest: Codable, Equatable, Sendable {
    case snapshot
    case capture(WatchCaptureRequest)
}

public enum WatchPhoneReply: Codable, Equatable, Sendable {
    case snapshot(WatchSnapshot)
    case receipt(WatchCaptureReceipt)
    case unavailable
}

public enum WatchPendingStatus: String, Codable, Equatable, Sendable {
    case pending
    case needsAttention
}

public struct WatchPendingCapture: Codable, Equatable, Sendable, Identifiable {
    public let capture: WatchCapture
    public var status: WatchPendingStatus
    public var id: UUID { capture.id }
}

/// This value is changed on a copy, then persisted atomically before it is
/// published or transmitted. It must be stored using device data protection.
public struct WatchOutbox: Codable, Equatable, Sendable {
    public private(set) var entries: [WatchPendingCapture] = []

    public init() {}

    @discardableResult
    public mutating func enqueue(_ capture: WatchCapture) -> Bool {
        guard !entries.contains(where: { $0.id == capture.id }) else { return false }
        entries.append(.init(capture: capture, status: .pending))
        return true
    }

    /// Ignore stale, foreign and unknown receipts. A temporary failure keeps
    /// the original request; permanent rejection remains visible for review.
    @discardableResult
    public mutating func apply(_ receipt: WatchCaptureReceipt) -> Bool {
        guard let index = entries.firstIndex(where: {
            $0.id == receipt.captureID && $0.capture.spaceID == receipt.spaceID
        }) else { return false }
        switch receipt.result {
        case .committed:
            entries.remove(at: index)
        case .retryLater:
            // A delayed transient response must not hide a permanent rejection.
            break
        case .rejected:
            entries[index].status = .needsAttention
        }
        return true
    }

    public mutating func retry(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].status = .pending
    }

    public mutating func discard(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }
}
