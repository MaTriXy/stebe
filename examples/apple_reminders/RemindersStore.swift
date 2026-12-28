import Foundation
import Observation

/// Pure-Swift Apple Reminders datastore & adapters conforming directly to the Stebe-emitted
/// `RemindersStore`, `ReminderClock`, `ReminderPersistence` protocols and `.proto`-emitted
/// `ReminderList`, `ReminderItem`, `RemindersCatalog`, `ReminderSmartList`, and `Draft<T>`.
@MainActor
public final class SystemReminderClock: ReminderClock {
    public init() {}
    public var nowIso: String {
        ISO8601DateFormatter().string(from: Date())
    }
}

@MainActor
public final class FixedReminderClock: ReminderClock {
    public let nowIso: String
    public init(nowIso: String = "2026-12-28T12:00:00Z") {
        self.nowIso = nowIso
    }
}

@MainActor
public final class InMemoryReminderPersistence: ReminderPersistence {
    private var catalog: RemindersCatalog
    public var forcedSaveFailure: ReminderPersistenceSaveCatalogFailure?

    public init(
        catalog: RemindersCatalog = StebeSampleData.defaultReminders,
        forcedSaveFailure: ReminderPersistenceSaveCatalogFailure? = nil
    ) {
        self.catalog = catalog
        self.forcedSaveFailure = forcedSaveFailure
    }

    public var loadCatalog: RemindersCatalog { catalog }

    public func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
        if let err = forcedSaveFailure { throw err }
        self.catalog = catalog
    }
}

@MainActor
public final class FileReminderPersistence: ReminderPersistence {
    private let fileURL: URL

    public init(fileURL: URL = FileReminderPersistence.defaultURL()) {
        self.fileURL = fileURL
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("StebeReminders/catalog.json")
    }

    public var loadCatalog: RemindersCatalog {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(RemindersCatalog.self, from: data) else {
            return StebeSampleData.defaultReminders
        }
        return decoded
    }

    public func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(catalog)
            try encoded.write(to: fileURL, options: [.atomic])
        } catch {
            throw .storageFull
        }
    }
}

@MainActor
@Observable
public final class LiveRemindersStore: RemindersStore {
    private let clock: any ReminderClock
    private let persistence: any ReminderPersistence
    private var catalog: RemindersCatalog
    public var isOffline: Bool

    public convenience init() {
        self.init(clock: SystemReminderClock(), persistence: FileReminderPersistence(), isOffline: false)
    }

    public init(
        clock: any ReminderClock,
        persistence: any ReminderPersistence,
        isOffline: Bool = false
    ) {
        self.clock = clock
        self.persistence = persistence
        self.catalog = RemindersCatalog()
        self.isOffline = isOffline
    }

    public var smartLists: [ReminderSmartList] {
        [
            ReminderSmartList(id: "today", kind: .today),
            ReminderSmartList(id: "scheduled", kind: .scheduled),
            ReminderSmartList(id: "all", kind: .all),
            ReminderSmartList(id: "flagged", kind: .flagged),
        ]
    }

    public var lists: [ReminderList] { catalog.lists }

    public func reminderList(listId: String) -> ReminderList {
        catalog.lists.first(where: { $0.id == listId }) ?? ReminderList()
    }

    public func reminder(id: String) -> ReminderItem {
        catalog.items.first(where: { $0.id == id }) ?? ReminderItem()
    }

    public func hasDueDate(id: String) -> Bool {
        !reminder(id: id).dueDateIso8601.isEmpty
    }

    public func reminders(listId: String) -> [ReminderItem] {
        catalog.items.filter { $0.listId == listId && !$0.isCompleted }
    }

    public func completedReminders(listId: String) -> [ReminderItem] {
        catalog.items.filter { $0.listId == listId && $0.isCompleted }
    }

    public var flaggedReminders: [ReminderItem] {
        catalog.items.filter { $0.isFlagged && !$0.isCompleted }
    }

    public var todayReminders: [ReminderItem] {
        let dayPrefix = String(clock.nowIso.prefix(10))
        return catalog.items.filter { !$0.isCompleted && $0.dueDateIso8601.hasPrefix(dayPrefix) }
    }

    public var scheduledReminders: [ReminderItem] {
        catalog.items.filter { !$0.isCompleted && !$0.dueDateIso8601.isEmpty }
    }

    public var openReminderCount: Int {
        catalog.items.filter { !$0.isCompleted }.count
    }

    public func createReminder(draft: Draft<ReminderItem>) async throws(RemindersStoreCreateReminderFailure) {
        var item = draft.value
        let trimmed = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .syncConflict }
        item.title = trimmed
        if item.id.isEmpty { item.id = "item-\(UUID().uuidString.prefix(8))" }
        if item.listId.isEmpty { item.listId = catalog.lists.first?.id ?? "list-today" }
        if item.createdAtIso8601.isEmpty { item.createdAtIso8601 = clock.nowIso }
        var next = catalog
        next.items.append(item)
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func saveReminder(draft: Draft<ReminderItem>) async throws(ReminderMutationFailure) {
        if isOffline { throw .offline }
        let proposed = draft.value
        guard let idx = catalog.items.firstIndex(where: { $0.id == proposed.id }) else {
            throw .notFound
        }
        var next = catalog
        next.items[idx] = proposed
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func deleteReminder(id: String) async throws(ReminderMutationFailure) {
        if isOffline { throw .offline }
        guard catalog.items.contains(where: { $0.id == id }) else { throw .notFound }
        var next = catalog
        next.items.removeAll { $0.id == id }
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func toggleComplete(id: String) async throws(RemindersStoreToggleCompleteFailure) {
        guard let idx = catalog.items.firstIndex(where: { $0.id == id }) else { throw .syncConflict }
        var next = catalog
        next.items[idx].isCompleted.toggle()
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func toggleFlag(id: String) async throws(RemindersStoreToggleFlagFailure) {
        guard let idx = catalog.items.firstIndex(where: { $0.id == id }) else { throw .syncConflict }
        var next = catalog
        next.items[idx].isFlagged.toggle()
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func cyclePriority(id: String) async throws(RemindersStoreCyclePriorityFailure) {
        guard let idx = catalog.items.firstIndex(where: { $0.id == id }) else { throw .syncConflict }
        var next = catalog
        switch next.items[idx].priority {
        case .none: next.items[idx].priority = .low
        case .low: next.items[idx].priority = .medium
        case .medium: next.items[idx].priority = .high
        case .high: next.items[idx].priority = .none
        }
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func setDueDate(id: String, isoDate: String) async throws(RemindersStoreSetDueDateFailure) {
        guard let idx = catalog.items.firstIndex(where: { $0.id == id }) else { throw .syncConflict }
        var next = catalog
        next.items[idx].dueDateIso8601 = isoDate
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func createList(draft: Draft<ReminderList>) async throws(RemindersStoreCreateListFailure) {
        var list = draft.value
        let trimmed = list.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .syncConflict }
        list.name = trimmed
        if list.id.isEmpty { list.id = "list-\(UUID().uuidString.prefix(8))" }
        var next = catalog
        next.lists.append(list)
        do {
            try await persistence.saveCatalog(catalog: next)
        } catch {
            switch error {
            case .storageFull: throw .storageFull
            case .syncConflict: throw .syncConflict
            }
        }
        catalog = next
    }

    public func refresh() async throws(RemindersStoreRefreshFailure) {
        if isOffline { throw .offline }
        catalog = persistence.loadCatalog
    }

    public func sync() async throws(ReminderMutationFailure) {
        if isOffline { throw .offline }
        catalog = persistence.loadCatalog
    }
}

@MainActor
public final class InMemoryRemindersStore: RemindersStore {
    private let backing: LiveRemindersStore

    public init(catalog: RemindersCatalog = StebeSampleData.defaultReminders) {
        self.backing = LiveRemindersStore(
            clock: FixedReminderClock(),
            persistence: InMemoryReminderPersistence(catalog: catalog),
            isOffline: false
        )
    }

    public var smartLists: [ReminderSmartList] { backing.smartLists }
    public var lists: [ReminderList] { backing.lists }
    public func reminderList(listId: String) -> ReminderList { backing.reminderList(listId: listId) }
    public func reminder(id: String) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: String) -> Bool { backing.hasDueDate(id: id) }
    public func reminders(listId: String) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: String) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func createReminder(draft: Draft<ReminderItem>) async throws(RemindersStoreCreateReminderFailure) { try await backing.createReminder(draft: draft) }
    public func saveReminder(draft: Draft<ReminderItem>) async throws(ReminderMutationFailure) { try await backing.saveReminder(draft: draft) }
    public func deleteReminder(id: String) async throws(ReminderMutationFailure) { try await backing.deleteReminder(id: id) }
    public func toggleComplete(id: String) async throws(RemindersStoreToggleCompleteFailure) { try await backing.toggleComplete(id: id) }
    public func toggleFlag(id: String) async throws(RemindersStoreToggleFlagFailure) { try await backing.toggleFlag(id: id) }
    public func cyclePriority(id: String) async throws(RemindersStoreCyclePriorityFailure) { try await backing.cyclePriority(id: id) }
    public func setDueDate(id: String, isoDate: String) async throws(RemindersStoreSetDueDateFailure) { try await backing.setDueDate(id: id, isoDate: isoDate) }
    public func createList(draft: Draft<ReminderList>) async throws(RemindersStoreCreateListFailure) { try await backing.createList(draft: draft) }
    public func refresh() async throws(RemindersStoreRefreshFailure) { try await backing.refresh() }
    public func sync() async throws(ReminderMutationFailure) { try await backing.sync() }
}

@MainActor
public final class OfflineRemindersStore: RemindersStore {
    private let backing: LiveRemindersStore

    public init() {
        self.backing = LiveRemindersStore(
            clock: FixedReminderClock(),
            persistence: InMemoryReminderPersistence(catalog: StebeSampleData.defaultReminders),
            isOffline: true
        )
    }

    public var smartLists: [ReminderSmartList] { backing.smartLists }
    public var lists: [ReminderList] { backing.lists }
    public func reminderList(listId: String) -> ReminderList { backing.reminderList(listId: listId) }
    public func reminder(id: String) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: String) -> Bool { backing.hasDueDate(id: id) }
    public func reminders(listId: String) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: String) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func createReminder(draft: Draft<ReminderItem>) async throws(RemindersStoreCreateReminderFailure) { try await backing.createReminder(draft: draft) }
    public func saveReminder(draft: Draft<ReminderItem>) async throws(ReminderMutationFailure) { try await backing.saveReminder(draft: draft) }
    public func deleteReminder(id: String) async throws(ReminderMutationFailure) { try await backing.deleteReminder(id: id) }
    public func toggleComplete(id: String) async throws(RemindersStoreToggleCompleteFailure) { try await backing.toggleComplete(id: id) }
    public func toggleFlag(id: String) async throws(RemindersStoreToggleFlagFailure) { try await backing.toggleFlag(id: id) }
    public func cyclePriority(id: String) async throws(RemindersStoreCyclePriorityFailure) { try await backing.cyclePriority(id: id) }
    public func setDueDate(id: String, isoDate: String) async throws(RemindersStoreSetDueDateFailure) { try await backing.setDueDate(id: id, isoDate: isoDate) }
    public func createList(draft: Draft<ReminderList>) async throws(RemindersStoreCreateListFailure) { try await backing.createList(draft: draft) }
    public func refresh() async throws(RemindersStoreRefreshFailure) { try await backing.refresh() }
    public func sync() async throws(ReminderMutationFailure) { try await backing.sync() }
}
