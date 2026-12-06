# M6 Manual Acceptance — Backup and restore

## Required preflight

```bash
git fetch origin
git switch feature/m6-backup-restore
git pull --ff-only origin feature/m6-backup-restore
git rev-parse --short HEAD
git rev-parse HEAD
```

Compare the full SHA with the PR head before testing. Use disposable test data and retain independent copies.

Close the project in Xcode. Run these commands from the repository root after pulling and keep the environment block with the outcomes.

```bash
TBB_EXPECTED_BRANCH=feature/m6-backup-restore make test-evidence
make project && open TBB.xcodeproj
```

Build the TBB scheme. If Xcode reports a missing `BackupLedgerValidator` or `BackupPreview`, check **TBBFoundation → Build Phases → Compile Sources** for `BackupLedgerValidator.swift` and `BackupArchive.swift`. Both come from the generated project.

## Sharing a newly created budget

- On the owner device, create a named budget, add a test account and transaction, and invite the other Apple Account. Deliver the invitation through a link or the system share sheet.
- On the participant device, close TBB completely, open the invitation, accept it, and wait for iCloud import. Check the Household picker for the new budget and its test transaction. Record any acceptance or import message.
- Repeat with TBB already running and with an additional separate budget. Verify each appears independently and changes sync in both directions.
- Remove the participant from a shared budget while it is selected on the participant device. After import, verify the app selects the participant's private budget.
- Test an unavailable iCloud account or network during acceptance. Verify a visible error and reopen the invitation after recovery.

## Acceptance

- In Household, select an existing budget and choose **Create budget**. Create a third budget with a distinct name. Verify it is selected, starts private with the previous budget's currency and default categories, and leaves the original budgets unchanged. Add an account and transaction, select another budget and return, then export and restore the new budget. Verify it remains available after restarting the app.
- Cancel creation and try an empty or over-80-character name. Verify no additional budget is created. With iCloud configured, check that the new private budget appears on another device using the same Apple Account and that it can be shared with another account.

Open **Household**, use the budget picker, and choose **Export selected budget**. For import use **Household → Restore from a backup → Choose backup file → Preview backup → Create private copy**.

- Save an encrypted file in Files. On a fresh installation with a different Apple Account, download or transfer a local copy, go offline, and restore it. Verify dates, transaction notes, transfers, budget plans and record counts against the source.
- In preview, cancel and verify the number of spaces. Repeat and confirm twice with different copy names. Edit one restored copy and verify the other and the source.
- With a local password configured, background TBB during preview. Verify the lock screen appears on return and that unlocking requires starting a fresh restore.
- Set the app language to Spanish (Mexico), rebuild and relaunch. Check Overview, Dashboard, Budgets, Household, Security and backup/restore. Verify period names and dates, status and error messages, VoiceOver labels, local budget alert text and the Face ID permission prompt. Check warning, error, confirmation and success messages with VoiceOver and large text.
- Switch between English and Spanish and back. Verify account and budget names, amounts, transactions, shared spaces and backup contents are unchanged. Verify other regional Spanish locales and an unsupported language fallback.

- Export an encrypted private budget; restore it offline as a new private space. Verify account, category, transaction, budget, currency, and date parity on iPhone and iPad.
- Verify wrong password, changed file, truncated file, unsupported version, cancellation, and denied document access leave all existing spaces unchanged.
- Verify an explicitly unencrypted export warns that contents are readable and unauthenticated.
- Export a shared budget with the warning visible. Restore it as a separate private space; verify no participants or share permissions are recreated and existing shared data is untouched.
- Verify the local password and backup password can differ, and the backup remains readable after the local password changes.
- Test VoiceOver and privacy masking throughout export and restore.

Record branch, full SHA, device/OS, account role, network state, archive mode, and individual PASS/FAIL outcomes.

## Results

Max reported that the M6 manual tests passed on iPhone and iPad simulators signed into different Apple Accounts. The recorded checkout was `c584d76c796c97231094b724eac42cb11b667b39` with the reviewed localization catalog diff applied, subsequently committed as `818655223efa5c69bdd560d786ed3265a94ab6bf`. A newly created shared budget opened when the invitation was tapped from Notes on the receiving simulator.

Max later reported that all language checks passed after the translation review. The precise tested SHA and individual outcomes were not supplied. The simulator results do not establish physical-device acceptance. Physical-device and TestFlight validation is planned in M8.
