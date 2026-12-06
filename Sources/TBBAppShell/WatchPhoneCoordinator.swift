#if os(iOS) && canImport(WatchConnectivity) && canImport(CommonCrypto) && canImport(Security) && canImport(LocalAuthentication)
import Combine
import Foundation
@preconcurrency import WatchConnectivity
import TBBFoundation

private final class WatchReplyHandler: @unchecked Sendable {
    let callback: ([String: Any]) -> Void
    init(_ callback: @escaping ([String: Any]) -> Void) { self.callback = callback }
}

@MainActor
final class WatchPhoneCoordinator: NSObject, ObservableObject {
    private weak var ledger: LedgerViewModel?
    private weak var lock: AppLockController?
    private var active = false

    func start(ledger: LedgerViewModel, lock: AppLockController) {
        self.ledger = ledger
        self.lock = lock
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func setActive(_ value: Bool) { active = value }

    private func respond(to data: Data) -> Data? {
        guard active, lock?.state == .unlocked, let ledger,
              let request = try? JSONDecoder().decode(WatchPhoneRequest.self, from: data) else {
            return try? JSONEncoder().encode(WatchPhoneReply.unavailable)
        }
        let reply: WatchPhoneReply
        switch request {
        case .snapshot:
            if let snapshot = ledger.watchSnapshot() {
                reply = .snapshot(snapshot)
            } else {
                reply = .unavailable
            }
        case let .capture(request):
            guard request.version == WatchCaptureRequest.currentVersion else {
                return try? JSONEncoder().encode(WatchPhoneReply.unavailable)
            }
            let capture = request.capture
            let result = ledger.recordWatchCapture(capture)
            reply = .receipt(.init(captureID: capture.id, spaceID: capture.spaceID, result: result))
        }
        return try? JSONEncoder().encode(reply)
    }
}

extension WatchPhoneCoordinator: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard let data = message["payload"] as? Data else { replyHandler([:]); return }
        let handler = WatchReplyHandler(replyHandler)
        Task { @MainActor [weak self] in
            guard let response = self?.respond(to: data) else { handler.callback([:]); return }
            handler.callback(["payload": response])
        }
    }
}
#endif
