# TBB-DAT-001 — Deterministic ledger and money model

## Intent

Record the financial facts a person enters with exact arithmetic, understandable rules, and no hidden conversion or recalculation.

## Acceptance criteria

- Given an account, when its opening balance and recorded transactions are unchanged, then TBB always derives the same balance from integer minor units.
- Given an expense, when it is recorded, then the selected account decreases by the positive entered amount and the category must be an expense category.
- Given income, when it is recorded, then the selected account increases by the positive entered amount and the category must be an income category.
- Given a same-currency transfer, when it is recorded, then the source decreases and destination increases by exactly the same minor-unit amount.
- Given an invalid currency, zero/negative amount, unknown account/category, wrong category kind, or self-transfer, when a mutation is requested, then no transaction is added and TBB returns a recoverable validation error.
- Given an account or transaction with a currency, when the device locale changes, then stored amount and ISO currency stay unchanged.
- Given a person chooses a date and time while recording a transaction, when it is saved, then the exact selected occurrence timestamp is retained and determines its dashboard period.
- Given a person edits a transaction, when valid replacement details are saved, then its stable identity is retained and balances and dashboard periods derive only from the replacement.
- Given a transaction edit is invalid, when validation fails, then the original transaction and all derived balances remain unchanged.
- Given a person deletes a transaction and confirms the destructive action, then it is removed and affected balances and dashboard periods are recalculated.
- Transaction details expose a labeled delete action with confirmation; cancelling preserves the transaction, and a persistence failure keeps the editor open.
- Given an account, a person can change its name, type and opening balance without changing its identity, currency or transactions. The UI explains that changing the opening balance recalculates its balance and totals. Duplicate names and invalid saves leave the previous account unchanged.
- A person may archive and later restore an account. Archived accounts retain their historical transactions and balances and contribute to totals, but are excluded from new phone and Watch transaction choices. Existing transactions can still be edited without changing their archived account.
- A person may delete only an account with no transaction references, including transfer destinations. Confirm the action; deleted accounts no longer appear in the account list or contribute to totals. A retained deletion marker protects offline synchronization and pending Watch captures, so backups and shared history may retain the record. Pending captures aimed at an archived or deleted account remain visible and are rejected rather than redirected. The user can explicitly restore a removed account before retrying; a fresh recovery identity prevents stale account edits from undoing removal.
- Concurrent offline activity must not silently lose a transaction: if a transaction for an account arrives after its deletion marker, the account returns as archived to preserve the transaction and its history. Earlier clients ignore the new account status fields, so every household device must be updated before using archive or deletion.

## M2 scope boundary

M2 supports exact single-currency account operations. Multi-currency account transfers and historical exchange-rate application are specified by TBB-CUR-001 and are introduced only with their full conversion/audit model.
