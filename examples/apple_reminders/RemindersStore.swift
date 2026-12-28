import Foundation
import Observation

/// Pure deterministic Apple Reminders domain store (all live OS IO lives in RemindersAdapters.swift).
@MainActor
@Observable
public final class LiveRemindersStore: RemindersStore {
    private let clock: any ReminderClock
    private let persistence: any ReminderPersistence
    private var catalog: RemindersCatalog
    private var nextIdSequence: Int = 1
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
        switch listId {
        case "smart:today": return ReminderList(id: "smart:today", name: "Today", color: .blue)
        case "smart:scheduled": return ReminderList(id: "smart:scheduled", name: "Scheduled", color: .orange)
        case "smart:all": return ReminderList(id: "smart:all", name: "All", color: .purple)
        case "smart:flagged": return ReminderList(id: "smart:flagged", name: "Flagged", color: .orange)
        default: return catalog.lists.first(where: { $0.id == listId }) ?? ReminderList()
        }
    }

    public func draftReminder(defaultListId: String) -> Draft<ReminderItem> {
        let resolvedListId: String
        if catalog.lists.contains(where: { $0.id == defaultListId }) {
            resolvedListId = defaultListId
        } else {
            resolvedListId = catalog.lists.first?.id ?? "list-today"
        }
        return Draft(ReminderItem(listId: resolvedListId))
    }

    public func reminder(id: String) -> ReminderItem {
        catalog.items.first(where: { $0.id == id }) ?? ReminderItem()
    }

    public func hasDueDate(id: String) -> Bool {
        !reminder(id: id).dueDateIso8601.isEmpty
    }

    public func reminders(listId: String) -> [ReminderItem] {
        switch listId {
        case "smart:today": return todayReminders
        case "smart:scheduled": return scheduledReminders
        case "smart:all": return catalog.items.filter { !$0.isCompleted }
        case "smart:flagged": return flaggedReminders
        default: return catalog.items.filter { $0.listId == listId && !$0.isCompleted }
        }
    }

    public func completedReminders(listId: String) -> [ReminderItem] {
        switch listId {
        case "smart:today":
            let dayPrefix = String(clock.nowIso.prefix(10))
            return catalog.items.filter { $0.isCompleted && $0.dueDateIso8601.hasPrefix(dayPrefix) }
        case "smart:scheduled":
            return catalog.items.filter { $0.isCompleted && !$0.dueDateIso8601.isEmpty }
        case "smart:all":
            return catalog.items.filter { $0.isCompleted }
        case "smart:flagged":
            return catalog.items.filter { $0.isCompleted && $0.isFlagged }
        default:
            return catalog.items.filter { $0.listId == listId && $0.isCompleted }
        }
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

    public var openReminders: [ReminderItem] {
        catalog.items.filter { !$0.isCompleted }
    }

    public var openReminderCount: Int {
        openReminders.count
    }

    public func isListEmpty(listId: String) -> Bool {
        reminders(listId: listId).isEmpty
    }

    public func hasCompletedInList(listId: String) -> Bool {
        !completedReminders(listId: listId).isEmpty
    }

    public func isCompletedEmpty(listId: String) -> Bool {
        completedReminders(listId: listId).isEmpty
    }

    public func createReminder(draft: Draft<ReminderItem>) async throws(RemindersStoreCreateReminderFailure) {
        var item = draft.value
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard item.validateFieldConstraints().isEmpty else { throw .syncConflict }
        if item.id.isEmpty {
            item.id = "item-\(nextIdSequence)"
            nextIdSequence += 1
        }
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
        list.name = list.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard list.validateFieldConstraints().isEmpty else { throw .syncConflict }
        if list.id.isEmpty {
            list.id = "list-\(nextIdSequence)"
            nextIdSequence += 1
        }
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
    public func draftReminder(defaultListId: String) -> Draft<ReminderItem> { backing.draftReminder(defaultListId: defaultListId) }
    public func reminder(id: String) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: String) -> Bool { backing.hasDueDate(id: id) }
    public func reminders(listId: String) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: String) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminders: [ReminderItem] { backing.openReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func isListEmpty(listId: String) -> Bool { backing.isListEmpty(listId: listId) }
    public func hasCompletedInList(listId: String) -> Bool { backing.hasCompletedInList(listId: listId) }
    public func isCompletedEmpty(listId: String) -> Bool { backing.isCompletedEmpty(listId: listId) }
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
    public func draftReminder(defaultListId: String) -> Draft<ReminderItem> { backing.draftReminder(defaultListId: defaultListId) }
    public func reminder(id: String) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: String) -> Bool { backing.hasDueDate(id: id) }
    public func reminders(listId: String) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: String) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminders: [ReminderItem] { backing.openReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func isListEmpty(listId: String) -> Bool { backing.isListEmpty(listId: listId) }
    public func hasCompletedInList(listId: String) -> Bool { backing.hasCompletedInList(listId: listId) }
    public func isCompletedEmpty(listId: String) -> Bool { backing.isCompletedEmpty(listId: listId) }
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
