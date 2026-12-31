import Foundation
#if (os(iOS) || os(watchOS)) && canImport(WatchConnectivity)
import WatchConnectivity
#endif
#if canImport(os)
import os
private let watchMessageLog = Logger(subsystem: "org.garaged.TBB.watch", category: "watch-connection")
#endif

/// WatchConnectivity delivers callbacks on a background queue. Construct
/// these handlers outside any actor so Swift does not infer main-actor
/// isolation for a callback invoked by the framework.
public enum WatchMessageCallbacks {
    public nonisolated static func replyHandler(
        completion: @escaping @MainActor @Sendable (WatchPhoneReply) -> Void,
        failure: @escaping @MainActor @Sendable (WatchRefreshStatus, Int?) -> Void
    ) -> @Sendable ([String: Any]) -> Void {
        { @Sendable message in
            #if canImport(os)
            watchMessageLog.notice("Watch reply callback invoked.")
            #endif
            guard let data = message["payload"] as? Data,
                  let reply = try? JSONDecoder().decode(WatchPhoneReply.self, from: data) else {
                #if canImport(os)
                watchMessageLog.notice("Watch reply could not be decoded.")
                #endif
                Task { @MainActor in failure(.invalidResponse, nil) }
                return
            }
            #if canImport(os)
            watchMessageLog.notice("Watch reply decoded.")
            #endif
            Task { @MainActor in
                #if canImport(os)
                watchMessageLog.notice("Watch reply delivered to main actor.")
                #endif
                completion(reply)
            }
        }
    }

    public nonisolated static func errorHandler(
        failure: @escaping @MainActor @Sendable (WatchRefreshStatus, Int?) -> Void
    ) -> @Sendable (any Error) -> Void {
        { @Sendable error in
            #if (os(iOS) || os(watchOS)) && canImport(WatchConnectivity)
            let code = (error as? WCError)?.code.rawValue
            #else
            let code: Int? = nil
            #endif
            #if canImport(os)
            watchMessageLog.notice("WatchConnectivity error code: \(code ?? -1, privacy: .public)")
            #endif
            Task { @MainActor in failure(.transportFailure, code) }
        }
    }
}
