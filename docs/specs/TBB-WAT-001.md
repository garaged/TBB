# TBB-WAT-001 — Apple Watch companion

## Intent

Record a transaction quickly and inspect the selected budget's current status on Apple Watch while preserving the ledger, household, recovery, and privacy guarantees of TBB.

## Acceptance criteria

- The iPhone build embeds the Watch companion in its Watch content directory, with matching companion identifiers; an independently installed Watch app must register with the paired iPhone before synchronization is accepted.
- The Watch app is an iPhone companion, not a Watch-only or independently installed product. A temporarily unreachable iPhone does not discard pending captures.
- The Watch app presents a focused expense or income capture flow with an explicit budget space, account, category, positive amount, currency and occurrence time. It uses integer minor units and the ledger's existing validation rules. No transaction is reported as saved until its state is accurately described to the user.
- When a snapshot is available, expense and income actions precede the budget list. Each opens its corresponding capture kind. A sole eligible account or category is preselected and remains visible and editable; when there are multiple eligible choices the person must choose. Changing kind resets the category to the sole matching choice or no choice. The current occurrence time is retained by default and can be changed.
- Connection, stale data, pending delivery, and needs-attention information remain accessible without relying on color. A missing account or category directs the person to set it up on the phone; no implicit choice crosses budget spaces.
- Capture and synchronization preserve the originally selected space and stable transaction identity. Retries, repeated delivery and interrupted acknowledgements must not create duplicates, overwrite unrelated transactions, or resurrect deleted transactions. Invalid, inaccessible, removed or read-only destinations are rejected visibly and recoverably; a transaction is never redirected into a different space.
- The Watch explains whether a capture is pending, confirmed or needs attention. Offline behavior and delivery after relaunch are explicitly tested; no queued capture may disappear silently. The phone remains the authority for ledger and CloudKit operations, and shared-space writes use the existing permission and mutation contracts.
- Today's status uses the existing budget projection for the relevant active period and the same currency, rollover and time-zone rules as the phone. The Watch labels the budget and last-update date and time without a constantly changing age counter, and distinguishes missing, stale and unavailable data from a zero balance. No implicit aggregation across budget spaces or incompatible currencies is allowed.
- Privacy Mode masks every displayed money amount, including accessibility output and any glance surface. Privacy is a device-local presentation setting and never changes shared records. Financial content is unavailable when the applicable local protection is locked. Background snapshots and any complication or notification must not leak monetary values.
- The Watch does not cache or expose financial information beyond what its capture and glance flows require. Secrets, account numbers, amounts and notes are excluded from diagnostic logs and error reports.
- Account names are available as capture choices, while account balances remain on iPhone and are not added to the Watch snapshot. Archived and deleted accounts are excluded from new Watch choices; stale pending captures remain recoverable through needs-attention status.
- Watch controls have meaningful VoiceOver labels and values, readable Dynamic Type, adequate contrast and non-color-only status indicators. Core flows work in English and Spanish without changing stored values.
- The Watch app uses a recognizable TBB icon adapted to the circular Watch presentation.
- Existing phone and iPad capture, CloudKit sharing and portable backup/restore remain functional. Pending Watch operations are not represented as committed ledger transactions in a backup.

## Verification design

- A deterministic integration harness exercises the production Watch outbox delivery scheduler and phone request router with a simulated transport, real temporary outbox files, and a real in-memory Core Data store. Cover lost acknowledgements, offline restart, duplicate delivery, original-space routing, lock/inactive behavior, rejected account recovery, and confirmed delivery. This does not claim to test Apple WatchConnectivity or live CloudKit.
- iPhone and iPad simulator UI tests use isolated in-memory data only in debug simulator builds. CI runs account, transaction and privacy flows on both device classes; release and physical-device builds cannot enable the fixture.
- Domain tests cover validation, exact minor units, current budget projections, period boundaries, currencies and privacy-safe accessibility output.
- Capture default tests cover zero, one and multiple choices for each kind and do not select an ineligible category.
- Delivery tests exercise duplicate messages, lost acknowledgements, app termination, retry, offline/reconnect, conflicting edits and deletions, rejected writes, selected-space changes and revoked sharing. Assertions cover both projection and durable state.
- Integration checks build the embedded Watch target and companion app and retain the existing iOS build, localization, sharing entitlement and backup gates.
- A concise physical-device smoke checks real pairing and transport, one reconnect, privacy/lock and Watch legibility, and one real iCloud permission and backup/restore workflow. Expanded physical coverage remains required for relevant changes in sharing, privacy, storage or transport. Record the exact tested PR head and device/OS details.

## Status

Implementation is in progress on the M7 draft PR. The current delivery requires both apps to be reachable and the iPhone app to be foreground and unlocked. CI and paired-device acceptance on the final commit remain required.

