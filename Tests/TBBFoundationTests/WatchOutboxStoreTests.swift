import Foundation
import Testing
@testable import TBBFoundation

@Test @MainActor func outboxPersistsBeforePublishingAndSurvivesRelaunch() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("outbox.json")
    let capture = WatchCapture(spaceID: UUID(), kind: .expense, amount: try Money(minorUnits: 10, currencyCode: "MXN"),
                               accountID: UUID(), categoryID: UUID(), occurredAt: .now)
    let store = try WatchOutboxStore(fileURL: url)
    let inserted = try store.enqueue(capture)
    #expect(inserted)
    let restored = try WatchOutboxStore(fileURL: url)
    #expect(restored.outbox.entries.first?.capture == capture)
    let applied = try restored.apply(.init(captureID: capture.id, spaceID: capture.spaceID, result: .committed))
    #expect(applied)
    #expect(try WatchOutboxStore(fileURL: url).outbox.entries.isEmpty)
}

@Test @MainActor func outboxDoesNotLoseDataOnWriteOrDecodeFailure() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = directory.appendingPathComponent("outbox.json")
    let store = try WatchOutboxStore(fileURL: url)
    let capture = WatchCapture(spaceID: UUID(), kind: .expense, amount: try Money(minorUnits: 10, currencyCode: "MXN"),
                               accountID: UUID(), categoryID: UUID(), occurredAt: .now)
    #expect(throws: (any Error).self) { try store.enqueue(capture) }
    #expect(store.outbox.entries.isEmpty)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("invalid".utf8).write(to: url)
    #expect(throws: (any Error).self) { try WatchOutboxStore(fileURL: url) }
    #expect(try Data(contentsOf: url) == Data("invalid".utf8))
}
