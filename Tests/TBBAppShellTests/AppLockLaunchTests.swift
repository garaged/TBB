#if canImport(SwiftUI) && canImport(CommonCrypto) && canImport(Security) && canImport(LocalAuthentication)
import Foundation
import Testing
import TBBAppShell
import TBBFoundation

private struct LaunchCredentialStore: AppLockCredentialStore {
    let configured: Bool
    let fails: Bool
    func loadPasswordRecord() throws -> PasswordCredentialRecord? {
        if fails { throw LaunchFailure.unavailable }
        return configured ? PasswordCredentialRecord(salt: Data([1]), verifier: Data([1]), iterations: 1) : nil
    }
    func savePasswordRecord(_ record: PasswordCredentialRecord) throws {}
    func removePasswordRecord() throws {}
    enum LaunchFailure: Error { case unavailable }
}

private struct LaunchAuthenticator: LocalAuthenticationClient {
    func authenticate(reason: String) async throws {}
}

@Test @MainActor func configuredLockAndCredentialFailureProtectColdLaunch() {
    let protected = AppLockController(store: LaunchCredentialStore(configured: true, fails: false), biometricClient: LaunchAuthenticator())
    #expect(protected.state == .locked)
    let unavailable = AppLockController(store: LaunchCredentialStore(configured: false, fails: true), biometricClient: LaunchAuthenticator())
    #expect(unavailable.state == .locked)
    let unconfigured = AppLockController(store: LaunchCredentialStore(configured: false, fails: false), biometricClient: LaunchAuthenticator())
    #expect(unconfigured.state == .unlocked)
}
#endif
