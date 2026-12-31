# Traceability

| Intent / invariant | ADR | Specification | Planned evidence |
|---|---|---|---|
| No TBB financial-data backend | ADR-0001 | TBB-SHR-001 | architecture + sharing acceptance |
| Private/shared budget isolation | ADR-0001 | TBB-SHR-001 | persistence isolation tests |
| Privacy masking is global/local | — | TBB-SEC-001 | UI/accessibility tests |
| Deterministic financial values | — | TBB-DAT-001, TBB-CUR-001 | property tests |
| Ledger rejects invalid mutations | — | TBB-DAT-001 | ledger unit tests |
| Account management and safe transaction removal | — | TBB-DAT-001, TBB-SHR-001, TBB-WAT-001 | LedgerTests, BudgetSpaceTests, CoreDataLedgerStoreTests, WatchCaptureTests, TBBUITests on iPhone/iPad; [device checklist](manual-testing/m7-watch.md) |
| Independent category plans and category creation | — | TBB-BUD-001 | BudgetTests, BudgetSpaceTests, BackupLedgerValidationTests, CoreDataLedgerStoreTests, WatchSnapshotTests; [device checklist](manual-testing/m4-budgets.md) |
| Currency/rate history never changes silently | — | TBB-CUR-001 | multi-currency fixtures |
| Localization changes presentation, not meaning | — | TBB-I18N-001 | catalog and format-placeholder checks, localized device acceptance, locale/time-zone/UI tests |
| Recoverable encrypted backups | — | TBB-BKP-001 | BackupArchiveTests (v1/v2 fixtures, tamper, bounds), BackupLedgerValidationTests, BackupRestoreStoreTests (rollback and isolation), [device checklist](manual-testing/m6-backup-restore.md) |
| Watch capture and privacy-safe glance | — | TBB-WAT-001, TBB-SEC-001, TBB-SHR-001 | WatchDeliveryIntegrationTests, WatchCaptureTests, WatchCaptureStoreTests, WatchDeliveryTests, WatchRefreshTests, WatchMessageCallbacksTests, WatchOutboxStoreTests, WatchSnapshotTests, WatchAmountParserTests; [paired-device acceptance](manual-testing/m7-watch.md) |
| Discoverable basic and advanced workflows | — | TBB-GUIDE-001 | localization and app builds; [device checklist](manual-testing/m7-watch.md); [user guide](user-guide.md) |
| Quality before merge | — | TBB-FND-001 | CI + PR evidence |
