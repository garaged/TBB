import Foundation
import Testing
@testable import TBBFoundation

@Test func watchOutboxRestoresAndIgnoresForeignReceipts() throws {
    let capture = WatchCapture(spaceID: UUID(), kind: .expense,
        amount: try Money(minorUnits: 500, currencyCode: "MXN"),
        accountID: UUID(), categoryID: UUID(), occurredAt: Date(timeIntervalSince1970: 1000))
    var outbox = WatchOutbox()
    let firstEnqueue = outbox.enqueue(capture)
    let duplicateEnqueue = outbox.enqueue(capture)
    #expect(firstEnqueue)
    #expect(!duplicateEnqueue)
    var restored = try JSONDecoder().decode(WatchOutbox.self, from: JSONEncoder().encode(outbox))
    #expect(restored == outbox)
    let foreign = restored.apply(.init(captureID: capture.id, spaceID: UUID(), result: .committed))
    #expect(!foreign)
    #expect(restored.entries.count == 1)
    let transient = restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .retryLater))
    #expect(transient)
    #expect(restored.entries.first?.status == .pending)
    let rejected = restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .rejected))
    #expect(rejected)
    #expect(restored.entries.first?.status == .needsAttention)
    restored.retry(capture.id)
    #expect(restored.entries.first?.capture == capture)
    let committed = restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .committed))
    #expect(committed)
    #expect(restored.entries.isEmpty)
    let duplicate = restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .committed))
    #expect(!duplicate)
}
