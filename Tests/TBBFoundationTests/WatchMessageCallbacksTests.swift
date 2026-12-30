import Foundation
import Testing
@testable import TBBFoundation

@Test @MainActor func watchReplyCallbackAcceptsBackgroundDelivery() async throws {
    let data = try JSONEncoder().encode(WatchPhoneReply.phoneLocked)
    let received: WatchPhoneReply? = await withCheckedContinuation { continuation in
        let callback = WatchMessageCallbacks.replyHandler(
            completion: { continuation.resume(returning: $0) },
            failure: { _, _ in continuation.resume(returning: nil) }
        )
        DispatchQueue.global().async { callback(["payload": data]) }
    }
    #expect(received == .phoneLocked)
}

@Test @MainActor func watchMalformedReplyCallbackAcceptsBackgroundDelivery() async {
    let status: WatchRefreshStatus = await withCheckedContinuation { continuation in
        let callback = WatchMessageCallbacks.replyHandler(
            completion: { _ in continuation.resume(returning: .ready) },
            failure: { status, _ in continuation.resume(returning: status) }
        )
        DispatchQueue.global().async { callback([:]) }
    }
    #expect(status == .invalidResponse)
}

@Test @MainActor func watchErrorCallbackAcceptsBackgroundDelivery() async {
    let status: WatchRefreshStatus = await withCheckedContinuation { continuation in
        let callback = WatchMessageCallbacks.errorHandler(
            failure: { status, _ in continuation.resume(returning: status) }
        )
        DispatchQueue.global().async { callback(NSError(domain: "test", code: 1)) }
    }
    #expect(status == .transportFailure)
}
