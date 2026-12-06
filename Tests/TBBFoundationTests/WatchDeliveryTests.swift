import Foundation
import Testing
@testable import TBBFoundation

@Test func watchOutboxRestoresAndIgnoresForeignReceipts() throws {
    let capture = WatchCapture(spaceID: UUID(), kind: .expense,
        amount: try Money(minorUnits: 500, currencyCode: "MXN"),
        accountID: UUID(), categoryID: UUID(), occurredAt: Date(timeIntervalSince1970: 1000))
    var outbox = WatchOutbox()
    #expect(outbox.enqueue(capture))
    #expect(!outbox.enqueue(capture))
    var restored = try JSONDecoder().decode(WatchOutbox.self, from: JSONEncoder().encode(outbox))
    #expect(restored == outbox)
    #expect(!restored.apply(.init(captureID: capture.id, spaceID: UUID(), result: .committed)))
    #expect(restored.entries.count == 1)
    #expect(restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .retryLater)))
    #expect(restored.entries.first?.status == .pending)
    #expect(restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .rejected)))
    #expect(restored.entries.first?.status == .needsAttention)
    restored.retry(capture.id)
    #expect(restored.entries.first?.capture == capture)
    #expect(restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .committed)))
    #expect(restored.entries.isEmpty)
    #expect(!restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .committed)))
}
