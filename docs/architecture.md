# Architecture

TBB is an Apple-native, local-first modular monolith implemented in Swift. iPhone is the primary interaction surface; iPad expands analysis and planning; Watch supports focused capture and safe glanceability.

## Storage decision

TBB uses Core Data backed by `NSPersistentCloudKitContainer`, with separate private and shared stores. SwiftUI is the UI layer; domain services and repositories remain independent of it.

M2 persists a versioned canonical `LedgerState` snapshot through Core Data. M4 extends that snapshot with budget plans; decoding an older snapshot defaults the missing collection to empty. M5 replaces the snapshot adapter with a space-scoped append-only mutation repository: it keeps a derived `LedgerState` projection for existing UI contracts while making synchronization idempotent and auditable.

Budget plans are deterministic projections over ledger transactions. They never manufacture transactions or change the ledger to represent a plan. Local notifications are a device-only presentation adapter: their identifiers and payloads contain no amounts, and they have no server or CloudKit dependency.

## Household-sharing boundary

A `BudgetSpace` is either private or shared. A shared space is one CloudKit shareable object graph: mutation log, accounts, transactions, categories, budget plans, and audit entries belong to that space. Cross-space relationships are forbidden.

```mermaid
flowchart TD
    A["Owner private space"] --> P["Private CloudKit store"]
    P --> S["Invite-only CloudKit share"]
    S --> H["Participant shared store"]
    A --> L["Local ledger projection"]
    H --> L
```

The CloudKit share is Apple-managed infrastructure, not a TBB service. There is no public financial-data database and no TBB identity provider. Each device keeps its own local lock and Privacy Mode state.

## Portable recovery

The Files interface moves one local ledger projection at a time. Encoding, file reads, password derivation, authentication and snapshot validation run outside the UI actor. The restored space receives a new identity at commit. Ledger record IDs stay stable inside that space so account, category and transaction references survive recovery.

```mermaid
flowchart TD
    F["Selected file"] --> H{"Protection mode"}
    H -->|Encrypted| A["Verify GCM tag with password"]
    H -->|Unencrypted| C["Warn and check digest"]
    A --> V["Validate ledger and preview"]
    C --> V
    V -->|Cancel| D["Discard preview"]
    V -->|Confirm| S["Save to private store"]
    S -->|Success| P["Select new private budget"]
    S -->|Failure| R["Roll back insertion"]
```

## Watch companion

The phone remains the ledger and CloudKit authority. A Watch capture receives a stable UUID and its original budget-space UUID. The Watch persists pending requests with complete file protection before attempting interactive WatchConnectivity delivery. The phone checks its active scene and local lock, checks the target space's write permission, validates through the existing ledger projector, and saves the transaction and its retry receipt as one space mutation. A duplicate receipt remains recognizable after edits or deletion. A committed acknowledgement removes the Watch request only after the updated queue is saved. Rejections remain visible until retried or explicitly discarded.

The Watch fetches a minimal snapshot of the selected phone budget while the phone is open and unlocked. It contains account and category choices and budget projections, but no transaction history, notes, credentials, or account balances. The snapshot is held in memory and cleared when the Watch app becomes inactive; amounts are concealed by default and again on backgrounding. Snapshot age and period boundaries determine whether a budget is stale. The Watch never changes the phone's local Privacy Mode or household permissions.

Delivery currently depends on both apps being reachable and the iPhone app being foreground and unlocked. Pending captures remain queued through interruption, but background delivery is not guaranteed; open both apps and refresh after reconnection.

## Module rules

| Module | May depend on | Must not depend on |
|---|---|---|
| Domain | Foundation | SwiftUI, Core Data, CloudKit, platform UI |
| Application | Domain, contracts | concrete UI |
| Persistence | Domain contracts, Core Data/CloudKit | SwiftUI |
| Platform UI | Application, design system | persistence implementation |
| Security | contracts, Security/LocalAuthentication | feature views |
| Backup | Domain contracts, CryptoKit | UI implementations |

## Performance rules

- Use aggregate projections and bounded caches for dashboard cards; do not load the full ledger to render a card.
- Recompute only affected periods after mutation.
- Background work is cancellable and observable.
- Long-session memory, cold launch, and dashboard-render operation budgets are tested with deterministic fixtures.
