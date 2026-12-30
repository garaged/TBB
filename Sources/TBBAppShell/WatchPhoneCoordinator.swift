#if os(iOS) && canImport(WatchConnectivity) && canImport(CommonCrypto) && canImport(Security) && canImport(LocalAuthentication)
import Combine
import Foundation
import os
@preconcurrency import WatchConnectivity
import TBBFoundation

private let watchPhoneLog = Logger(subsystem: "org.garaged.TBB", category: "watch-connection")

private func logWatchSessionState(_ session: WCSession) {
    guard session.activationState == .activated else { return }
    let paired = session.isPaired
    let installed = session.isWatchAppInstalled
    let reachable = session.isReachable
    watchPhoneLog.notice("Watch session state: paired=\(paired, privacy: .public), installed=\(installed, privacy: .public), reachable=\(reachable, privacy: .public)")
}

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
        guard WCSession.isSupported() else {
            watchPhoneLog.notice("WatchConnectivity is not supported.")
            return
        }
        watchPhoneLog.notice("Activating WatchConnectivity session.")
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func setActive(_ value: Bool) {
        active = value
        watchPhoneLog.notice("Phone scene active: \(value, privacy: .public)")
    }

    private func respond(to data: Data) -> Data? {
        guard active else {
            watchPhoneLog.notice("Watch request declined: phone scene inactive.")
            return try? JSONEncoder().encode(WatchPhoneReply.phoneInactive)
        }
        guard lock?.state == .unlocked else {
            watchPhoneLog.notice("Watch request declined: phone app locked.")
            return try? JSONEncoder().encode(WatchPhoneReply.phoneLocked)
        }
        guard let ledger else {
            watchPhoneLog.notice("Watch request declined: ledger unavailable.")
            return try? JSONEncoder().encode(WatchPhoneReply.unavailable)
        }
        guard let request = try? JSONDecoder().decode(WatchPhoneRequest.self, from: data) else {
            watchPhoneLog.notice("Watch request could not be decoded.")
            return try? JSONEncoder().encode(WatchPhoneReply.invalidRequest)
        }
        let reply: WatchPhoneReply
        switch request {
        case .snapshot:
            if let snapshot = ledger.watchSnapshot() {
                reply = .snapshot(snapshot)
                watchPhoneLog.notice("Watch snapshot prepared.")
            } else {
                reply = .noBudget
                watchPhoneLog.notice("Watch snapshot unavailable.")
            }
        case let .capture(request):
            guard request.version == WatchCaptureRequest.currentVersion else {
                return try? JSONEncoder().encode(WatchPhoneReply.invalidRequest)
            }
            let capture = request.capture
            let result = ledger.recordWatchCapture(capture)
            reply = .receipt(.init(captureID: capture.id, spaceID: capture.spaceID, result: result))
        }
        return try? JSONEncoder().encode(reply)
    }
}

extension WatchPhoneCoordinator: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let succeeded = activationState == .activated && error == nil
        watchPhoneLog.notice("Watch session activated: \(succeeded, privacy: .public)")
        if succeeded { logWatchSessionState(session) }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { logWatchSessionState(session) }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { logWatchSessionState(session) }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        watchPhoneLog.notice("Watch message received.")
        #if DEBUG && targetEnvironment(simulator)
        if message["rawDiagnosticPing"] as? Bool == true {
            watchPhoneLog.notice("Raw simulator reply probe received.")
            replyHandler(["ok": true])
            watchPhoneLog.notice("Raw simulator reply handler returned.")
            let reachable = session.isReachable
            watchPhoneLog.notice("Simulator direct-message reachability: \(reachable, privacy: .public)")
            if reachable {
                session.sendMessage(["directDiagnosticPing": true], replyHandler: nil, errorHandler: nil)
                watchPhoneLog.notice("Simulator direct phone message sent.")
            }
            return
        }
        if message["diagnosticPing"] as? Bool == true {
            watchPhoneLog.notice("Simulator reply probe received.")
            if let data = try? JSONEncoder().encode(WatchPhoneReply.phoneLocked) {
                replyHandler(["payload": data])
            } else {
                replyHandler([:])
            }
            watchPhoneLog.notice("Simulator reply probe handler returned.")
            return
        }
        #endif
        guard let data = message["payload"] as? Data else {
            watchPhoneLog.notice("Watch message had no valid payload.")
            replyHandler([:])
            return
        }
        let handler = WatchReplyHandler(replyHandler)
        Task { @MainActor [weak self] in
            guard let response = self?.respond(to: data) else {
                watchPhoneLog.notice("Watch response unavailable.")
                handler.callback([:])
                return
            }
            watchPhoneLog.notice("Sending Watch response.")
            handler.callback(["payload": response])
            watchPhoneLog.notice("Watch response handler returned.")
        }
    }
}
#endif

