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
    case phoneInactive
    case phoneLocked
    case noBudget
    case invalidRequest
}

/// Shared phone-side request routing; callers supply the real ledger boundary.
/// Scene and lock checks happen before parsing or accessing financial data.
@MainActor
public enum WatchPhoneRequestRouter {
    public static func respond(to data: Data, active: Bool, unlocked: Bool, available: Bool,
                               snapshot: () -> WatchSnapshot?,
                               capture: (WatchCapture) -> WatchDeliveryResult) -> Data? {
        let reply: WatchPhoneReply
        if !active {
            reply = .phoneInactive
        } else if !unlocked {
            reply = .phoneLocked
        } else if !available {
            reply = .unavailable
        } else if let request = try? JSONDecoder().decode(WatchPhoneRequest.self, from: data) {
            switch request {
            case .snapshot:
                if let value = snapshot() { reply = .snapshot(value) } else { reply = .noBudget }
            case let .capture(request):
                if request.version == WatchCaptureRequest.currentVersion {
                    let item = request.capture
                    reply = .receipt(.init(captureID: item.id, spaceID: item.spaceID, result: capture(item)))
                } else {
                    reply = .invalidRequest
                }
            }
        } else {
            reply = .invalidRequest
        }
        return try? JSONEncoder().encode(reply)
    }
}

public enum WatchRefreshStatus: Equatable, Sendable {
    case idle, connecting, activating, activationFailure, unsupported, unreachable, watchInactive
    case phoneInactive, phoneLocked, phoneUnavailable, noBudget, invalidResponse, transportFailure, requestTimedOut, ready
}

/// Tracks the latest refresh so late replies cannot restore a snapshot after
/// a newer request or after the Watch view has become inactive.
public struct WatchRefreshTracker: Sendable {
    public private(set) var status: WatchRefreshStatus = .idle
    private var currentID: UUID?
    public var isRefreshing: Bool { currentID != nil }
    public private(set) var automaticRetriesExhausted = false
    public func canStartAutomatically(retryScheduled: Bool) -> Bool {
        !isRefreshing && !automaticRetriesExhausted && !retryScheduled
    }

    public init() {}

    public mutating func begin() -> UUID {
        let id = UUID()
        currentID = id
        status = .connecting
        return id
    }

    @discardableResult
    public mutating func finish(_ id: UUID, status: WatchRefreshStatus) -> Bool {
        guard currentID == id else { return false }
        currentID = nil
        self.status = status
        return true
    }

    public mutating func cancel() {
        currentID = nil
        status = .idle
    }

    public mutating func stopAutomaticRetries() { automaticRetriesExhausted = true }
    public mutating func allowAutomaticRetries() { automaticRetriesExhausted = false }
}

public enum WatchRefreshRetryPolicy {
    /// A short bounded retry handles session activation and reachability races
    /// without continuously waking either device.
    public static func delaySeconds(after status: WatchRefreshStatus, attempt: Int) -> UInt64? {
        guard (0..<3).contains(attempt) else { return nil }
        switch status {
        case .activating, .unreachable, .phoneInactive, .phoneUnavailable, .transportFailure, .requestTimedOut:
            return UInt64(1 << attempt)
        default:
            return nil
        }
    }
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
