# M7 — Expanded Watch regression checklist

Use this matrix to investigate a failure or for targeted regression after changes to transport, privacy, sharing or storage. The routine paired-device gate is [the physical smoke](m7-watch.md).

Do not start acceptance until PR #8's latest CI is green and the maintainer identifies a candidate. Begin with the required exact-head preflight:

```bash
git fetch origin
git switch feature/m7-apple-watch
git pull --ff-only origin feature/m7-apple-watch
git rev-parse --short HEAD
git rev-parse HEAD
```

Compare the full SHA with [PR #8](https://github.com/garaged/TBB/pull/8); stop if they differ. Close Xcode, run `make project && open TBB.xcodeproj`, and install the phone and embedded Watch app on a paired physical iPhone and Apple Watch. Record both device models, OS versions, branch, full SHA, iCloud accounts, network conditions, and every result as pass/fail/not tested. Do not record real financial values in evidence.

## Simulator setup (optional)

Simulator checks help find problems before physical acceptance; they do not replace it. Pair an iPhone and Apple Watch simulator in Xcode. First run the **TBB** scheme on the iPhone simulator and leave the app open and unlocked. Then select the **TBBWatch** scheme, select the paired Apple Watch simulator as its run destination, and run it separately. The iPhone scheme builds an embedded Watch app, but that build alone has not been verified to install it automatically on the paired simulator. On Watch, tap **Refresh**. If installation or launch fails, preserve the exact Xcode error and the simulator models, OS versions, scheme, and commit SHA.

If refresh does not show a budget, keep the paired iPhone app open and unlocked, tap **Refresh**, and scroll below the button to read the connection status. Allow a few seconds for bounded retries. Record the exact status and any displayed WatchConnectivity error code; do not include financial values. The app distinguishes its own request timeout from a WatchConnectivity error and stops automatic retries after the bounded retry limit. The iPhone writes only redacted connection events to subsystem `org.garaged.TBB`, category `watch-connection`. Rebuild and run both the iPhone and Watch apps from the same PR head before retesting, since the connection protocol may change between builds.

For a simulator connection failure, collect both devices' `watch-connection` logs during the same refresh attempt. The Watch uses subsystem `org.garaged.TBB.watch`; the iPhone uses `org.garaged.TBB`. The events distinguish a received message, invocation and return of the iPhone reply handler, Watch reply decoding and main-actor delivery, and whether the refresh is still current. They deliberately exclude payloads and financial details. A handler returning does not confirm that the other device received its reply.

Debug simulator builds also send two small, nonfinancial reply probes per Watch app launch. Both are answered synchronously on the phone delegate queue; one uses the normal callback factory and the other uses a separate nonisolated callback. If reachable, the phone also sends a direct nonfinancial message to the Watch. Compare their events with the regular snapshot response. These probes are only diagnostic and are excluded from physical-device and release builds.

## Physical-device checklist

Also run the category creation and same-category plan checks in [M4 acceptance](m4-budgets.md) using this M7 branch and the exact PR #8 head. Upgrade both household devices before those checks, because older builds reject multiple plans for the same category and cadence.

UX and guide checks on this exact head:

- In Overview, edit an account name, type and opening balance; verify identity, balances and history. Archive and restore an account, verify new iPhone and Watch transaction pickers exclude it, and edit an old transaction without changing its account. Delete an unused account after cancelling once; verify accounts referenced as transfer source or destination cannot be deleted. Verify archived balances stay in totals and deleted balances do not. Check duplicate names, concealed values, English and Spanish.
- With a queued Watch capture and an offline household participant, archive or delete the referenced account, reconnect and verify rejected captures remain visible and offline transactions are never lost or sent to another account. Restore the removed account and retry the capture; verify it commits exactly once. Verify replay, two-device sync and backup restore preserve account status; update both household devices first.
- Open an activity, cancel deletion once, then confirm deletion from its detail screen. Verify dismissal, balance and dashboard recalculation, and household propagation. Check a failed save leaves the activity visible and usable.

- Confirm expense and income actions are visible before the budget rows, select the correct initial kind, and remain usable on small and large Watch sizes and with large text. With exactly one eligible account and category, verify they are visible and preselected; with multiple choices verify no arbitrary choice is made. Change kind and verify the category is updated for that kind. Check missing-account and missing-category guidance.
- Verify the default date/time and edit it when needed. Check that the pending list distinguishes captures, no capture is described as saved until confirmed, offline retry and discard still work, and amount masking also applies to VoiceOver and background snapshots.
- On iPhone and iPad, open **How to use TBB** from Overview. Follow the short basic workflow and each advanced section, verifying accuracy, navigation, VoiceOver, Dynamic Type, English and Spanish. Recheck household sharing, encrypted backup and restore, and local lock against the guide.

1. Confirm TBB appears in the iPhone's Watch app and the activated TBB iPhone session reports the Watch app installed. With an unlocked foreground phone, select a private budget containing an account, an expense category, an income category, and budget plans. Refresh on Watch. Verify the selected budget name, last-update date and time, budget status and amounts against the iPhone for the same period. Leave the screen visible for at least one minute and verify the timestamp stays unchanged until a new refresh; check that the stale-data warning still appears when appropriate.
2. Record an expense and an income from Watch. Check account, category, exact amount, occurrence date and space on iPhone. Confirm each is recorded once and its pending status clears only after confirmation.
3. Disconnect the phone after loading Watch data, save a capture, and verify the Watch reports it pending. Confirm the Watch app remains responsive to scrolling and taps when connectivity fails. Restart the Watch app; reconnect and refresh. Verify the capture is retained and appears exactly once on iPhone. Repeat with connectivity interrupted during acknowledgement.
4. Change the phone's selected budget after entering a Watch capture. Verify it remains associated with its original space. Repeat with a writable household space and with access removed or read-only; the latter must not write to another budget.
5. Hide amounts on Watch; inspect budgets, pending captures, VoiceOver, wrist-down and app-switcher snapshots. Background and reopen the app; verify amounts remain concealed until explicitly shown. With a phone password configured, force-quit and relaunch the iPhone app and verify it starts locked. Verify Watch requests do not reveal or commit data until the phone is unlocked.
6. Verify pending, rejected and stale states are understandable. Test confirmation before discarding a rejected capture. Confirm no financial values appear in notifications or diagnostics.
7. Exercise VoiceOver, the largest practical text size, reduced motion, English and Spanish. Check the smallest supported Watch screen for clipping or unreachable controls. Verify the Watch home screen shows the TBB icon and its design is recognizable within the circular mask.
8. Repeat core iPhone/iPad ledger, privacy, household sharing and backup/restore checks. Confirm a pending Watch capture does not appear in a backup as committed.

Record results only for cases actually exercised, together with the tested SHA and devices.
