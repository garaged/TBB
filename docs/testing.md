# Testing and Verification Strategy

## Automated layers

1. **Specification:** registry links, required headings, traceability IDs.
2. **Domain:** unit and property tests for currency-safe money, ledger invariants, period navigation, budget projections, rollover, and thresholds.
3. **Persistence/sync:** schema migration, private/shared store isolation, offline replay, idempotence, currency/rate history, and conflict fixtures.
4. **Security:** Keychain access rules, lock lifecycle, backup cryptography vectors, redacted diagnostics, and amount-free local notifications.
5. **UI/accessibility:** VoiceOver labels, Dynamic Type, privacy masking, iPhone snapshots, iPad layouts, Watch flows.
6. **Performance:** operation-count and bounded-cache budgets, not flaky wall-clock simulator claims.
7. **Recovery:** export/import fixtures across supported format versions; malformed and wrong-password cases.

M7 adds a deterministic Watch delivery integration harness using the production outbox scheduler and phone router, plus iPhone/iPad simulator UI tests. Synthetic fixtures are debug-simulator-only and use in-memory Core Data; they do not access or replace user budgets. CI must run these tests before the shortened physical smoke. Simulator and simulated-transport results do not prove real WatchConnectivity, CloudKit permissions, or wrist-down privacy.

## Manual acceptance protocol

Every manual acceptance begins with the exact PR branch and commit preflight in the manual-testing protocol. A manual PASS is valid only when its report records a branch and full SHA matching the PR head.

## Required manual gates

- iPhone physical-device lock/unlock and Privacy Mode.
- iPad layout/keyboard/Dynamic Type.
- M2 ledger acceptance.
- M3 dashboard acceptance.
- M4 budget planning, full-balance rollover, amount-free local alerts, edit/delete, Privacy Mode, and iPad accessibility: docs/manual-testing/m4-budgets.md.
- Watch quick-capture and masked glance behavior.
- Two Apple Accounts sharing/accepting/revoking a household budget.
- Offline edit then reconciliation.
- Backup export and recovery cases.
- Multi-currency, localization, and budget-time-zone boundary checks.

## Localization matrix

Test en, en-US, es-MX, es-419, and an unsupported locale fallback. Validate long text, Dynamic Type, VoiceOver, reduced motion, high contrast, and no color-only meaning. No fatal localization assertions.
