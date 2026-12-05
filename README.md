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

The generated app target supports iPhone and iPad. The watchOS companion target is added with the Watch milestone, after the ledger and privacy-safe glance contracts exist.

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
