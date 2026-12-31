import Foundation
import Testing
@testable import TBBFoundation

@Test func watchRefreshIgnoresOutdatedAndInactiveReplies() {
    var tracker = WatchRefreshTracker()
    #expect(!tracker.isRefreshing)
    #expect(tracker.canStartAutomatically(retryScheduled: false))
    #expect(!tracker.canStartAutomatically(retryScheduled: true))
    let first = tracker.begin()
    #expect(tracker.isRefreshing)
    #expect(!tracker.canStartAutomatically(retryScheduled: false))
    let second = tracker.begin()
    let acceptedOld = tracker.finish(first, status: .ready)
    #expect(!acceptedOld)
    #expect(tracker.status == .connecting)
    let acceptedSecond = tracker.finish(second, status: .unreachable)
    #expect(acceptedSecond)
    #expect(!tracker.isRefreshing)
    #expect(tracker.status == .unreachable)

    let third = tracker.begin()
    tracker.cancel()
    #expect(!tracker.isRefreshing)
    let acceptedAfterCancel = tracker.finish(third, status: .ready)
    #expect(!acceptedAfterCancel)
    #expect(tracker.status == .idle)
    tracker.stopAutomaticRetries()
    #expect(!tracker.canStartAutomatically(retryScheduled: false))
    tracker.allowAutomaticRetries()
    #expect(tracker.canStartAutomatically(retryScheduled: false))
}

@Test func watchRefreshRetriesTransientFailuresOnlyAndStops() {
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .unreachable, attempt: 0) == 1)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .unreachable, attempt: 1) == 2)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .phoneInactive, attempt: 2) == 4)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .transportFailure, attempt: 3) == nil)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .requestTimedOut, attempt: 0) == 1)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .phoneLocked, attempt: 0) == nil)
    #expect(WatchRefreshRetryPolicy.delaySeconds(after: .ready, attempt: 0) == nil)
}

@Test func watchPhoneUnavailableReasonsRoundTripWithoutFinancialData() throws {
    let reasons: [WatchPhoneReply] = [.phoneInactive, .phoneLocked, .noBudget, .invalidRequest, .unavailable]
    for reason in reasons {
        let data = try JSONEncoder().encode(reason)
        #expect(try JSONDecoder().decode(WatchPhoneReply.self, from: data) == reason)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("amount"))
        #expect(!json.contains("account"))
    }
}
