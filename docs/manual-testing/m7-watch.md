# M7 — Paired-device acceptance

## Required preflight

Wait for the current PR's CI to pass, including the Watch delivery integration tests, iPhone and iPad simulator UI tests, and both app builds. Then check out the candidate:

```bash
git fetch origin
git switch feature/m7-apple-watch
git pull --ff-only origin feature/m7-apple-watch
git rev-parse HEAD
```

Confirm the full SHA matches [PR #8](https://github.com/garaged/TBB/pull/8). Close Xcode, run `make project && open TBB.xcodeproj`, and run both TBB on the physical iPhone and TBBWatch on its paired Apple Watch. Update all household devices before using account archive or removal. Record the SHA, device models, OS versions and pass/fail for each check; do not record financial values or account identifiers.

## Physical smoke

1. With the phone app open, unlocked and a budget selected, refresh Watch, record one expense, and confirm it appears once on the phone. Disconnect after loading data, save another capture, reconnect and confirm it arrives once. Verify the Watch stays responsive and accurately describes pending and saved states.
2. Hide amounts and check the Watch screen, VoiceOver, wrist-down and app-switcher snapshots. Background and reopen the Watch app; confirm amounts remain concealed. With a local phone lock configured, verify locked or inactive phone requests cannot reveal data or commit a capture.
3. Check expense/income entry, the account choice and budget glance for readable layout and usable VoiceOver on the physical Watch. Spot-check large text and the iPhone guide in English and Spanish.
4. With two Apple Accounts, perform one real household share/permission or revocation check and confirm access does not leak across spaces. Export and restore one encrypted backup through Files as a separate private copy. Pending Watch captures must not appear as committed in the backup.

The [expanded checklist](m7-watch-expanded.md) remains available for failures and for changes affecting Watch transport, privacy, sharing or storage. The simulated transport and simulator UI tests do not replace the real-system checks above. Earlier simulator or physical passes apply only to the tested SHA and reported scenarios; this candidate remains pending until the smoke is reported.
