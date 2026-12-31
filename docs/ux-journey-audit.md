# TBB journey audit

This source-based review examines complete tasks and recovery paths without collecting analytics or real financial data. It is not a substitute for device or accessibility testing. Findings below identify current behavior and follow-up work; they do not imply that an unimplemented feature exists.

| Journey | What the user needs | Finding and follow-up |
|---|---|---|
| Set up and manage accounts | Add an account, correct mistakes, stop using one, retain history | Account edit, archive and deletion of unused accounts are being added. Verify sync, restore, deletion markers and pending Watch captures on devices. |
| Record and correct activity | Add, edit or delete a transaction and understand failure | Delete is being added to transaction details. The existing add/edit forms dismiss after invoking a void save callback; a persistence failure can require re-entry. Follow up with a save result that keeps the form and input open on failure. |
| Create and correct budgets | Choose categories, add or update a plan and understand results | Budget entry also dismisses after a void save callback. Follow up with a visible, non-destructive error and retained input. |
| Manage categories | Create and then correct or retire categories | Creation exists. Rename, archive and deletion are not exposed; design their history and shared-data behavior before implementing. |
| Use Watch offline | Capture, understand pending status, recover from a rejected destination | The queue survives interruption and exposes retry/discard. A rejected capture cannot currently be reassigned to a different account or category from the Watch. Evaluate an explicit recovery flow that retains the original capture identity and never redirects silently. |
| Share and recover | Know the active household, permissions and effects of backup | Sharing, permission errors and restore-as-private-copy exist. Verify two-device offline conflicts and permission changes, including account status and pending captures, on real devices. |
| Privacy and accessibility | Hide values without losing context; complete every flow | Review hidden amounts and VoiceOver, large text, reduced motion, localization and small screens, including all dialogs and recovery states. |

Repeat this audit whenever a milestone changes a journey: entry, successful completion, edit, removal, cancellation, invalid input, storage failure, offline use, synchronization, recovery, localization and accessibility. Document discovered gaps and use focused automated tests plus manual checks for the affected flows.
