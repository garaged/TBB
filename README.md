# Thy Budget Buddy (TBB)

A private, local-first and FLOSS budget companion for iPhone, iPad, and Apple Watch.

TBB makes day-to-day budgeting quick, keeps sensitive amounts private on demand, and lets a household share only the budgets it chooses—without a TBB-operated server.

## Principles

- **Private by default.** Financial data stays in the person's iCloud private database or an explicitly invited household share.
- **Fast in public.** A persistent Privacy Mode masks all monetary values immediately.
- **Useful in seconds.** Recording a transaction must be frictionless; dashboards explain the result.
- **No rent-seeking.** TBB has no paid tier, ads, trackers, or feature gates. Support is voluntary.
- **Built to last.** Versioned exports, restore validation, deterministic calculations, and migration evidence are product requirements.

## Development

The foundation is a strict-concurrency Swift package plus a reproducible universal iPhone/iPad app project:

```bash
swift test
make ci
brew install xcodegen
make project
open TBB.xcodeproj
```

After switching branches or pulling updates, close the project in Xcode and run `make project && open TBB.xcodeproj`. Git ignores the generated project, so an older copy can omit newly added Swift files from the build. The command also renders the app icon from `IconSource.svg`.

The generated project includes the iPhone/iPad app and its watchOS companion. The project command adjusts the generated Watch embed phase for modern Xcode.

## Apple Watch

Open TBB on the paired iPhone, unlock it, select a budget with accounts and categories, and open TBB on the Watch. Tap **Refresh** to load the selected budget and current budget progress. Amounts start hidden; use **Show amounts** when it is safe to reveal them.

Choose **Add transaction** to capture an expense or income. A capture is saved in a protected Watch queue first and remains pending until the iPhone confirms that it has committed the transaction. Use a Watch passcode to protect the queue. Pending entries are local to the Watch and excluded from backups, so send them before removing the app or resetting the Watch. Open the iPhone app and refresh on the Watch after reconnecting. Rejected captures remain visible under **Needs attention**, where they can be retried or discarded after confirmation. A queued capture retains the budget selected when it was created.

The Watch uses the last snapshot held by the open Watch app to prepare a capture. After the app is backgrounded it clears the snapshot; open the unlocked iPhone app and refresh again. Watch privacy is local to the Watch. This preview does not provide complications or notifications.

To test with simulators, pair an iPhone and Apple Watch simulator, run **TBB** on the iPhone first, and then run the **TBBWatch** scheme on the paired Watch simulator. Keep TBB open and unlocked on the iPhone when refreshing or synchronizing from Watch. Simulator testing supplements the physical-device acceptance in the [M7 checklist](docs/manual-testing/m7-watch.md).

## Versioning and TestFlight

The app version and build number are defined in `project.yml` as `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`. Regenerating the project preserves both values. Increase the build number before uploading another build of the same version. Confirm the next number in App Store Connect, since it may already contain builds uploaded from another checkout.

The first candidate is 0.1.0 (1). TestFlight uses the CloudKit production environment, so sharing requires the production schema to be deployed separately after reviewing the development schema. The deployment is additive and production fields cannot be removed. Apple also asks about encryption export compliance for the password-encrypted backups. See [iCloud setup](docs/icloud-setup.md) and [Apple's export compliance guidance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).

## Create a budget

Open **Household → Create budget**, enter a name and choose **Create**. The new private budget uses the current budget's currency. Select it in Household to add accounts and transactions, share it, or export it.

## Back up or recover a budget

On iPhone or iPad, open **Household**, select a budget, then tap **Export selected budget**. TBB exports the data currently available on this device. Save the file in Files, on iCloud Drive or with another document provider. Keep the backup password somewhere you can recover it. You can use a different password from your TBB lock.

To recover, open **Household → Restore from a backup**, choose the file, and enter its password if prompted. Review the currency and record counts, give the copy a name and tap **Create private copy**. An offline restore works with a file already downloaded to the device. You can export a shared budget you can read. A restored copy belongs to the person restoring it and starts with its own sharing settings.

## License

TBB is licensed under the [Mozilla Public License 2.0](LICENSE) (MPL-2.0).

## Supporting TBB

TBB will offer optional support links in the app and repository. They will never unlock, restrict, or prioritize product features. GitHub Sponsors is configured where available; the Patreon destination will be added when published.

## Documentation

- [Product intent](docs/intent.md)
- [Architecture](docs/architecture.md)
- [Threat model](docs/threat-model.md)
- [Specifications](docs/specs/registry.md)
- [Testing strategy](docs/testing.md)
- [Roadmap](docs/roadmap.md)
- [Contributing](CONTRIBUTING.md)
