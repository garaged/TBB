#if canImport(CoreData)
@preconcurrency import CoreData
#if canImport(CloudKit)
import CloudKit
#endif
import Foundation

public enum LedgerPersistenceError: Error, Equatable, Sendable {
    case unreadableSnapshot
    case unknownBudgetSpace
    case sharingUnavailable
    case cloudContainerUnavailable
    case privateCloudStoreUnavailable
    case invalidBudgetSpaceName
    case budgetSpaceRenameNotAllowed
    case unsavedChanges
    case budgetSpaceNotWritable
}

public struct StoredBudgetSpace: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let scope: BudgetSpaceScope
    public let role: BudgetSpaceRole

    public init(id: UUID, name: String, scope: BudgetSpaceScope, role: BudgetSpaceRole) {
        self.id = id
        self.name = name
        self.scope = scope
        self.role = role
    }
}

#if canImport(CloudKit)
public struct CloudKitShareSession {
    public let share: CKShare
    public let container: CKContainer

    public init(share: CKShare, container: CKContainer) {
        self.share = share
        self.container = container
    }
}
#endif

@MainActor
public final class CoreDataLedgerStore {
    private let container: NSPersistentContainer
    private let inMemoryOrigin: UUID?
    private let legacyStore: NSPersistentStore?
    private let privateStore: NSPersistentStore?
    #if canImport(CloudKit)
    private let sharedStore: NSPersistentStore?
    #endif

    private let legacySnapshotKey = "primary-ledger"
    private let defaultSpaceName = "Personal"

    public init(inMemory: Bool = false) throws {
        inMemoryOrigin = inMemory ? UUID() : nil
        let model = Self.makeModel()
        let cloud = !inMemory ? Self.makeCloudContainer(model: model) : nil

        if let cloud {
            do {
                try Self.load(cloud)
                container = cloud
            } catch {
                #if DEBUG
                print("TBB CloudKit store load failed; using local-only storage: \(error)")
                #endif
                let local = Self.makeLocalContainer(model: model, inMemory: inMemory)
                try Self.load(local)
                container = local
            }
        } else {
            let local = Self.makeLocalContainer(model: model, inMemory: inMemory)
            try Self.load(local)
            container = local
        }

        container.viewContext.mergePolicy = NSMergeByPropertyStoreTrumpMergePolicy
        container.viewContext.automaticallyMergesChangesFromParent = true

        let stores = container.persistentStoreCoordinator.persistentStores
        legacyStore = stores.first(where: { $0.configurationName == "Legacy" })
        privateStore = stores.first(where: {
            $0.url?.lastPathComponent.hasSuffix("TBBHousehold-private.sqlite") == true
        })
        #if canImport(CloudKit)
        sharedStore = stores.first(where: {
            $0.url?.lastPathComponent.hasSuffix("TBBHousehold-shared.sqlite") == true
        })
        #endif

        #if DEBUG
        let loadedStores = stores.map {
            "\($0.configurationName) @ \($0.url?.lastPathComponent ?? "unknown")"
        }.joined(separator: ", ")
        print("TBB persistent stores: \(loadedStores)")
        #endif
    }

    public func load(baseCurrencyCode: String) throws -> LedgerState {
        let space = try defaultSpace(baseCurrencyCode: baseCurrencyCode)
        return try load(spaceID: requiredSpaceID(space))
    }

    public func load(spaceID: UUID) throws -> LedgerState {
        let space = try managedSpace(id: spaceID)
        return try projection(for: space).state
    }

    /// Refreshes this device's cached Core Data objects, without forcing an iCloud sync.
    public func refreshLocalView() throws {
        guard !container.viewContext.hasChanges else { throw LedgerPersistenceError.unsavedChanges }
        container.viewContext.refreshAllObjects()
    }

    public func budgetSpaces(baseCurrencyCode: String) throws -> [StoredBudgetSpace] {
        _ = try defaultSpace(baseCurrencyCode: baseCurrencyCode)
        let request = NSFetchRequest<NSManagedObject>(entityName: "BudgetSpace")
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        let spaces = try container.viewContext.fetch(request)
        return spaces.compactMap(storedSpace)
    }

    public func defaultBudgetSpace(baseCurrencyCode: String) throws -> StoredBudgetSpace {
        storedSpace(try defaultSpace(baseCurrencyCode: baseCurrencyCode))!
    }

    /// Creates an empty private budget in the selected base currency.
    public func createPrivateBudget(name: String, baseCurrencyCode: String) throws -> (id: UUID, state: LedgerState) {
        var state = try LedgerState(baseCurrencyCode: baseCurrencyCode)
        try state.addCategory(.init(name: "General", kind: .expense))
        try state.addCategory(.init(name: "Income", kind: .income))
        let id = try restorePrivateCopy(state, name: name)
        return (id, state)
    }

    /// Creates an independent private space in a single store transaction.
    /// Call only after archive authentication and explicit restore confirmation.
    public func restorePrivateCopy(_ state: LedgerState, name: String) throws -> UUID {
        let validated = try BackupLedgerValidator.validate(state)
        return try insertPrivateCopy(JSONEncoder().encode(validated), name: name)
    }

    #if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
    public func restorePrivateCopy(_ preview: BackupPreview, name: String) throws -> UUID {
        try insertPrivateCopy(preview.storePayload, name: name)
    }
    #endif

    func insertPrivateCopy(_ payload: Data, name: String,
                           save: @Sendable (NSManagedObjectContext) throws -> Void = { try $0.save() }) throws -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else {
            throw LedgerPersistenceError.invalidBudgetSpaceName
        }
        guard let privateStore else { throw LedgerPersistenceError.privateCloudStoreUnavailable }
        let id = UUID()
        let context = container.newBackgroundContext()
        try context.performAndWait {
            let space = NSEntityDescription.insertNewObject(forEntityName: "BudgetSpace", into: context)
            context.assign(space, to: privateStore)
            space.setValue(id, forKey: "spaceID")
            space.setValue(trimmed, forKey: "name")
            space.setValue(BudgetSpaceScope.privateSpace.rawValue, forKey: "scope")
            space.setValue(payload, forKey: "initialState")
            space.setValue(Int64(0), forKey: "logicalClock")
            space.setValue(Date.now, forKey: "createdAt")
            do {
                try save(context)
            } catch {
                context.rollback()
                throw error
            }
        }
        return id
    }

    public func renameBudgetSpace(id: UUID, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else {
            throw LedgerPersistenceError.invalidBudgetSpaceName
        }
        let space = try managedSpace(id: id)
        guard space.objectID.persistentStore == privateStore else {
            throw LedgerPersistenceError.budgetSpaceRenameNotAllowed
        }
        space.setValue(trimmed, forKey: "name")
        try container.viewContext.save()
    }

    /// Stores the capture and its retry receipt as one mutation in one save.
    /// A receipt remains in the log after the transaction is edited or deleted.
    public func recordWatchCapture(_ capture: WatchCapture) throws -> WatchCaptureDecision {
        let context = container.viewContext
        guard !context.hasChanges else { throw LedgerPersistenceError.unsavedChanges }
        let space = try managedSpace(id: capture.spaceID)
        guard let stored = storedSpace(space) else { throw LedgerPersistenceError.unknownBudgetSpace }
        let domainSpace = BudgetSpace(id: stored.id, name: stored.name, scope: stored.scope, role: stored.role)
        var canWrite = true
        #if canImport(CloudKit)
        if let cloud = container as? NSPersistentCloudKitContainer {
            canWrite = cloud.canUpdateRecord(forManagedObjectWith: space.objectID)
        }
        #endif
        guard canWrite else { return .notWritable }

        let objects = (space.value(forKey: "mutations") as? Set<NSManagedObject>) ?? []
        if let receipt = objects.first(where: { ($0.value(forKey: "mutationID") as? UUID) == capture.id }) {
            guard let data = receipt.value(forKey: "payload") as? Data,
                  let payload = try? JSONDecoder().decode(BudgetSpaceMutationPayload.self, from: data),
                  case let .upsertTransaction(transaction) = payload,
                  transaction.id == capture.id,
                  transaction.kind == capture.kind, transaction.amount == capture.amount,
                  transaction.accountID == capture.accountID, transaction.categoryID == capture.categoryID,
                  transaction.occurredAt == capture.occurredAt,
                  transaction.counterpartyAccountID == nil, transaction.note.isEmpty else {
                return .identityConflict
            }
            return .alreadyProcessed
        }

        // A prior phone or household transaction can have been deleted, so
        // its identity may no longer occur in the current projection. Never
        // acknowledge a capture that the projector would ignore as a tombstone.
        for object in objects {
            guard let data = object.value(forKey: "payload") as? Data,
                  let payload = try? JSONDecoder().decode(BudgetSpaceMutationPayload.self, from: data) else {
                throw LedgerPersistenceError.unreadableSnapshot
            }
            switch payload {
            case let .upsertTransaction(transaction) where transaction.id == capture.id:
                return .identityConflict
            case let .deleteTransaction(id) where id == capture.id:
                return .identityConflict
            default:
                break
            }
        }

        let current = try projection(for: space).state
        let decision = WatchCaptureValidator.evaluate(capture, in: domainSpace, state: current,
                                                       canWrite: true, processedCaptureIDs: [])
        guard case let .accepted(transaction) = decision else { return decision }
        let payload = try JSONEncoder().encode(BudgetSpaceMutationPayload.upsertTransaction(transaction))
        let timestamp = Int64(Date.now.timeIntervalSince1970 * 1_000)
        let sequence = Int64(space.value(forKey: "logicalClock") as? Int64 ?? 0) + 1
        let object = NSEntityDescription.insertNewObject(forEntityName: "BudgetMutation", into: context)
        object.setValue(capture.id, forKey: "mutationID")
        object.setValue(timestamp + sequence, forKey: "logicalTimestamp")
        object.setValue(inMemoryOrigin ?? Self.originDeviceID(), forKey: "originDeviceID")
        object.setValue(payload, forKey: "payload")
        object.setValue(Date.now, forKey: "createdAt")
        if let store = space.objectID.persistentStore { context.assign(object, to: store) }
        object.setValue(space, forKey: "space")
        space.setValue(sequence, forKey: "logicalClock")
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return decision
    }

    public func save(_ state: LedgerState) throws {
        let space = try defaultSpace(baseCurrencyCode: state.baseCurrencyCode)
        try save(state, in: try requiredSpaceID(space))
    }

    /// Save a new category without leaving pending mutations after a failed save.
    public func saveCategoryChange(_ state: LedgerState, in spaceID: UUID) throws {
        guard !container.viewContext.hasChanges else { throw LedgerPersistenceError.unsavedChanges }
        let space = try managedSpace(id: spaceID)
        #if canImport(CloudKit)
        if let cloud = container as? NSPersistentCloudKitContainer,
           !cloud.canUpdateRecord(forManagedObjectWith: space.objectID) {
            throw LedgerPersistenceError.budgetSpaceNotWritable
        }
        #endif
        do {
            try save(state, in: spaceID)
        } catch {
            container.viewContext.rollback()
            throw error
        }
    }

    /// Re-read the selected space before applying an account change.
    public func updateAccount(_ account: LedgerAccount, in spaceID: UUID) throws -> LedgerState {
        guard !container.viewContext.hasChanges else { throw LedgerPersistenceError.unsavedChanges }
        let space = try managedSpace(id: spaceID)
        var current = try projection(for: space).state
        try current.updateAccount(account)
        try saveCategoryChange(current, in: spaceID)
        return current
    }

    public func deleteTransaction(id: UUID, in spaceID: UUID) throws -> LedgerState {
        guard !container.viewContext.hasChanges else { throw LedgerPersistenceError.unsavedChanges }
        let space = try managedSpace(id: spaceID)
        var current = try projection(for: space).state
        try current.deleteTransaction(id: id)
        try saveCategoryChange(current, in: spaceID)
        return current
    }

    public func save(_ state: LedgerState, in spaceID: UUID) throws {
        let space = try managedSpace(id: spaceID)
        let current = try projection(for: space).state
        let timestamp = Int64(Date.now.timeIntervalSince1970 * 1_000)
        let origin = inMemoryOrigin ?? Self.originDeviceID()
        var sequence = Int64(space.value(forKey: "logicalClock") as? Int64 ?? 0)

        for payload in mutations(from: current, to: state) {
            sequence += 1
            let mutation = NSEntityDescription.insertNewObject(forEntityName: "BudgetMutation", into: container.viewContext)
            mutation.setValue(UUID(), forKey: "mutationID")
            mutation.setValue(timestamp + sequence, forKey: "logicalTimestamp")
            mutation.setValue(origin, forKey: "originDeviceID")
            mutation.setValue(try JSONEncoder().encode(payload), forKey: "payload")
            mutation.setValue(Date.now, forKey: "createdAt")
            if let persistentStore = space.objectID.persistentStore {
                container.viewContext.assign(mutation, to: persistentStore)
            }
            mutation.setValue(space, forKey: "space")
        }

        space.setValue(sequence, forKey: "logicalClock")
        try container.viewContext.save()
    }

    #if canImport(CloudKit)
    public func createOrFetchShare(for spaceID: UUID) async throws -> CloudKitShareSession {
        guard let cloud = container as? NSPersistentCloudKitContainer else {
            throw LedgerPersistenceError.cloudContainerUnavailable
        }
        guard privateStore != nil else {
            throw LedgerPersistenceError.privateCloudStoreUnavailable
        }

        #if DEBUG
        try initializeDevelopmentSchemaIfNeeded(using: cloud)
        #endif

        let space = try managedSpace(id: spaceID)
        let existing = try cloud.fetchShares(matching: [space.objectID])[space.objectID]

        let session: CloudKitShareSession = try await withCheckedThrowingContinuation { continuation in
            cloud.share([space], to: existing) { _, share, cloudKitContainer, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let share, let cloudKitContainer else {
                    continuation.resume(throwing: LedgerPersistenceError.sharingUnavailable)
                    return
                }
                continuation.resume(returning: .init(share: share, container: cloudKitContainer))
            }
        }

        space.setValue(BudgetSpaceScope.shared.rawValue, forKey: "scope")
        try container.viewContext.save()
        return session
    }

    public func accept(_ metadata: CKShare.Metadata) async throws {
        guard let cloud = container as? NSPersistentCloudKitContainer else {
            throw LedgerPersistenceError.cloudContainerUnavailable
        }
        guard let sharedStore else { throw LedgerPersistenceError.sharingUnavailable }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            cloud.acceptShareInvitations(from: [metadata], into: sharedStore) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// Only act on notifications from this store's CloudKit container.
    public func ownsCloudEvent(from object: Any?) -> Bool {
        guard let cloud = container as? NSPersistentCloudKitContainer,
              let source = object as AnyObject? else { return false }
        return source === cloud
    }
    #endif

    private func defaultSpace(baseCurrencyCode: String) throws -> NSManagedObject {
        let request = NSFetchRequest<NSManagedObject>(entityName: "BudgetSpace")
        request.fetchLimit = 1
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        request.affectedStores = privateStore.map { [$0] }

        if let existing = try container.viewContext.fetch(request).first {
            return existing
        }

        let initialState = try migratedLegacyState(baseCurrencyCode: baseCurrencyCode)
        let space = NSEntityDescription.insertNewObject(forEntityName: "BudgetSpace", into: container.viewContext)
        space.setValue(UUID(), forKey: "spaceID")
        space.setValue(defaultSpaceName, forKey: "name")
        space.setValue(BudgetSpaceScope.privateSpace.rawValue, forKey: "scope")
        space.setValue(try JSONEncoder().encode(initialState), forKey: "initialState")
        space.setValue(Int64(0), forKey: "logicalClock")
        space.setValue(Date.now, forKey: "createdAt")
        if let privateStore {
            container.viewContext.assign(space, to: privateStore)
        }
        try container.viewContext.save()
        return space
    }

    private func migratedLegacyState(baseCurrencyCode: String) throws -> LedgerState {
        guard let legacyStore else { return try LedgerState(baseCurrencyCode: baseCurrencyCode) }

        let request = NSFetchRequest<NSManagedObject>(entityName: "LedgerSnapshot")
        request.predicate = NSPredicate(format: "key == %@", legacySnapshotKey)
        request.fetchLimit = 1
        request.affectedStores = [legacyStore]

        guard let object = try container.viewContext.fetch(request).first else {
            return try LedgerState(baseCurrencyCode: baseCurrencyCode)
        }
        guard let payload = object.value(forKey: "payload") as? Data,
              let state = try? JSONDecoder().decode(LedgerState.self, from: payload) else {
            throw LedgerPersistenceError.unreadableSnapshot
        }
        return state
    }

    private func managedSpace(id: UUID) throws -> NSManagedObject {
        let request = NSFetchRequest<NSManagedObject>(entityName: "BudgetSpace")
        request.predicate = NSPredicate(format: "spaceID == %@", id as CVarArg)
        request.fetchLimit = 1
        guard let space = try container.viewContext.fetch(request).first else {
            throw LedgerPersistenceError.unknownBudgetSpace
        }
        return space
    }

    private func projection(for space: NSManagedObject) throws -> BudgetSpaceProjection {
        guard let stateData = space.value(forKey: "initialState") as? Data,
              let initialState = try? JSONDecoder().decode(LedgerState.self, from: stateData) else {
            throw LedgerPersistenceError.unreadableSnapshot
        }
        guard let spaceID = space.value(forKey: "spaceID") as? UUID else {
            throw LedgerPersistenceError.unknownBudgetSpace
        }

        let mutationObjects = (space.value(forKey: "mutations") as? Set<NSManagedObject>) ?? []
        let mutations = mutationObjects.compactMap { object -> BudgetSpaceMutation? in
            guard let mutationID = object.value(forKey: "mutationID") as? UUID,
                  let logicalTimestamp = object.value(forKey: "logicalTimestamp") as? Int64,
                  let originDeviceID = object.value(forKey: "originDeviceID") as? UUID,
                  let payloadData = object.value(forKey: "payload") as? Data,
                  let payload = try? JSONDecoder().decode(BudgetSpaceMutationPayload.self, from: payloadData) else {
                return nil
            }
            return .init(
                id: mutationID,
                spaceID: spaceID,
                logicalTimestamp: logicalTimestamp,
                originDeviceID: originDeviceID,
                payload: payload
            )
        }

        let stored = storedSpace(space)
        guard let stored else { throw LedgerPersistenceError.unknownBudgetSpace }
        return BudgetSpaceProjector.rebuild(
            space: .init(id: stored.id, name: stored.name, scope: stored.scope, role: stored.role),
            baseState: initialState,
            mutations: mutations
        )
    }

    private func storedSpace(_ space: NSManagedObject) -> StoredBudgetSpace? {
        guard let id = space.value(forKey: "spaceID") as? UUID,
              let name = space.value(forKey: "name") as? String,
              let rawScope = space.value(forKey: "scope") as? String,
              let scope = BudgetSpaceScope(rawValue: rawScope) else { return nil }

        let role: BudgetSpaceRole
        #if canImport(CloudKit)
        role = space.objectID.persistentStore == sharedStore ? .participant : .owner
        #else
        role = .owner
        #endif
        return .init(id: id, name: name, scope: scope, role: role)
    }

    private func requiredSpaceID(_ space: NSManagedObject) throws -> UUID {
        guard let id = space.value(forKey: "spaceID") as? UUID else {
            throw LedgerPersistenceError.unknownBudgetSpace
        }
        return id
    }

    private func mutations(from old: LedgerState, to new: LedgerState) -> [BudgetSpaceMutationPayload] {
        var result: [BudgetSpaceMutationPayload] = []

        appendUpserts(old.accounts, new.accounts, payload: BudgetSpaceMutationPayload.upsertAccount, to: &result)
        appendUpserts(old.categories, new.categories, payload: BudgetSpaceMutationPayload.upsertCategory, to: &result)
        appendUpserts(old.transactions, new.transactions, payload: BudgetSpaceMutationPayload.upsertTransaction, to: &result)
        appendUpserts(old.budgets, new.budgets, payload: BudgetSpaceMutationPayload.upsertBudget, to: &result)

        for transaction in old.transactions where !new.transactions.contains(where: { $0.id == transaction.id }) {
            result.append(.deleteTransaction(transaction.id))
        }
        for budget in old.budgets where !new.budgets.contains(where: { $0.id == budget.id }) {
            result.append(.deleteBudget(budget.id))
        }
        return result
    }

    private func appendUpserts<T: Identifiable & Equatable>(
        _ old: [T],
        _ new: [T],
        payload: (T) -> BudgetSpaceMutationPayload,
        to result: inout [BudgetSpaceMutationPayload]
    ) where T.ID == UUID {
        for value in new where old.first(where: { $0.id == value.id }) != value {
            result.append(payload(value))
        }
    }

    private static func originDeviceID() -> UUID {
        let key = "TBB.household.origin-device-id"
        if let raw = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }

    #if DEBUG
    private func initializeDevelopmentSchemaIfNeeded(using cloud: NSPersistentCloudKitContainer) throws {
        let schemaVersion = 1
        let preferenceKey = "TBB.CloudKit.development-schema-version"

        guard UserDefaults.standard.integer(forKey: preferenceKey) < schemaVersion else { return }
        try cloud.initializeCloudKitSchema(options: [])
        UserDefaults.standard.set(schemaVersion, forKey: preferenceKey)
    }
    #endif

    private static func load(_ container: NSPersistentContainer) throws {
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
    }

    private static func makeCloudContainer(model: NSManagedObjectModel) -> NSPersistentCloudKitContainer {
        let container = NSPersistentCloudKitContainer(name: "TBBLedger", managedObjectModel: model)
        let legacy = description(
            url: persistentURL(named: "TBBLedger.sqlite"),
            configuration: "Legacy",
            options: nil
        )
        let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: CloudKitConfiguration.containerIdentifier)
        privateOptions.databaseScope = .private
        let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: CloudKitConfiguration.containerIdentifier)
        sharedOptions.databaseScope = .shared
        let privateStore = description(
            url: persistentURL(named: "TBBHousehold-private.sqlite"),
            configuration: "CloudLedger",
            options: privateOptions
        )
        let sharedStore = description(
            url: persistentURL(named: "TBBHousehold-shared.sqlite"),
            configuration: "CloudLedger",
            options: sharedOptions
        )
        container.persistentStoreDescriptions = [legacy, privateStore, sharedStore]
        return container
    }

    private static func makeLocalContainer(model: NSManagedObjectModel, inMemory: Bool) -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "TBBLedger", managedObjectModel: model)
        let legacy = description(
            url: inMemory ? transientURL(named: "TBBLedger.sqlite") : persistentURL(named: "TBBLedger.sqlite"),
            configuration: "Legacy",
            options: nil,
            inMemory: inMemory
        )
        let privateStore = description(
            url: inMemory ? transientURL(named: "TBBHousehold-private.sqlite") : persistentURL(named: "TBBHousehold-private.sqlite"),
            configuration: "CloudLedger",
            options: nil,
            inMemory: inMemory
        )
        container.persistentStoreDescriptions = [legacy, privateStore]
        return container
    }

    private static func description(
        url: URL?,
        configuration: String,
        options: NSPersistentCloudKitContainerOptions?,
        inMemory: Bool = false
    ) -> NSPersistentStoreDescription {
        let description = NSPersistentStoreDescription()
        description.configuration = configuration
        if inMemory { description.type = NSInMemoryStoreType }
        description.url = url
        if options != nil {
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        }
        description.cloudKitContainerOptions = options
        return description
    }

    private static func persistentURL(named name: String) -> URL {
        NSPersistentContainer.defaultDirectoryURL().appendingPathComponent(name)
    }

    private static func transientURL(named name: String) -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(UUID().uuidString)-\(name)")
    }

    static func makeModel() -> NSManagedObjectModel {
        let key = attribute(name: "key", type: .stringAttributeType)
        let payload = attribute(name: "payload", type: .binaryDataAttributeType)
        payload.allowsExternalBinaryDataStorage = true
        let updatedAt = attribute(name: "updatedAt", type: .dateAttributeType)

        let legacy = NSEntityDescription()
        legacy.name = "LedgerSnapshot"
        legacy.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        legacy.properties = [key, payload, updatedAt]
        legacy.uniquenessConstraints = [["key"]]

        let spaceID = attribute(name: "spaceID", type: .UUIDAttributeType, optional: true)
        let name = attribute(name: "name", type: .stringAttributeType, optional: true)
        let scope = attribute(name: "scope", type: .stringAttributeType, optional: true)
        let initialState = attribute(name: "initialState", type: .binaryDataAttributeType, optional: true)
        initialState.allowsExternalBinaryDataStorage = true
        let logicalClock = attribute(name: "logicalClock", type: .integer64AttributeType, optional: true)
        let createdAt = attribute(name: "createdAt", type: .dateAttributeType, optional: true)

        let space = NSEntityDescription()
        space.name = "BudgetSpace"
        space.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        space.properties = [spaceID, name, scope, initialState, logicalClock, createdAt]

        let mutationID = attribute(name: "mutationID", type: .UUIDAttributeType, optional: true)
        let logicalTimestamp = attribute(name: "logicalTimestamp", type: .integer64AttributeType, optional: true)
        let originDeviceID = attribute(name: "originDeviceID", type: .UUIDAttributeType, optional: true)
        let mutationPayload = attribute(name: "payload", type: .binaryDataAttributeType, optional: true)
        mutationPayload.allowsExternalBinaryDataStorage = true
        let mutationCreatedAt = attribute(name: "createdAt", type: .dateAttributeType, optional: true)

        let mutation = NSEntityDescription()
        mutation.name = "BudgetMutation"
        mutation.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        mutation.properties = [mutationID, logicalTimestamp, originDeviceID, mutationPayload, mutationCreatedAt]

        let mutations = NSRelationshipDescription()
        mutations.name = "mutations"
        mutations.destinationEntity = mutation
        mutations.minCount = 0
        mutations.maxCount = 0
        mutations.deleteRule = .cascadeDeleteRule
        mutations.isOptional = true

        let owner = NSRelationshipDescription()
        owner.name = "space"
        owner.destinationEntity = space
        owner.minCount = 0
        owner.maxCount = 1
        owner.deleteRule = .nullifyDeleteRule
        owner.isOptional = true

        mutations.inverseRelationship = owner
        owner.inverseRelationship = mutations
        space.properties.append(mutations)
        mutation.properties.append(owner)

        let model = NSManagedObjectModel()
        model.entities = [legacy, space, mutation]
        model.setEntities([legacy], forConfigurationName: "Legacy")
        model.setEntities([space, mutation], forConfigurationName: "CloudLedger")
        return model
    }

    private static func attribute(
        name: String,
        type: NSAttributeType,
        optional: Bool = false
    ) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = optional
        return attribute
    }
}
#endif
