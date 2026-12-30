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
    public let catalogQueue = StebeSerialQueue()
    public let searchResults = StebeQuerySlot<[ReminderItem], RemindersStoreSearchResultsFailure>(initial: [])
    public var searchDelayHook: (@Sendable (String) async -> Void)? = nil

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
            ReminderSmartList(id: Id<ReminderSmartList>(rawValue: "today"), kind: .today),
            ReminderSmartList(id: Id<ReminderSmartList>(rawValue: "scheduled"), kind: .scheduled),
            ReminderSmartList(id: Id<ReminderSmartList>(rawValue: "all"), kind: .all),
            ReminderSmartList(id: Id<ReminderSmartList>(rawValue: "flagged"), kind: .flagged),
        ]
    }

    public var lists: [ReminderList] { catalog.lists }

    public func reminderList(listId: Id<ReminderList>) -> ReminderList {
        catalog.lists.first(where: { $0.id == listId }) ?? ReminderList()
    }

    public func smartListHeader(kind: SmartListKind) -> ReminderList {
        switch kind {
        case .today: return ReminderList(id: Id<ReminderList>(rawValue: "today"), name: "Today", color: .blue)
        case .scheduled: return ReminderList(id: Id<ReminderList>(rawValue: "scheduled"), name: "Scheduled", color: .orange)
        case .all: return ReminderList(id: Id<ReminderList>(rawValue: "all"), name: "All", color: .purple)
        case .flagged: return ReminderList(id: Id<ReminderList>(rawValue: "flagged"), name: "Flagged", color: .orange)
        }
    }

    public func draftReminder(defaultListId: Id<ReminderList>?) -> Draft<ReminderItem> {
        let resolvedListId: Id<ReminderList>
        if let requested = defaultListId, catalog.lists.contains(where: { $0.id == requested }) {
            resolvedListId = requested
        } else {
            resolvedListId = catalog.lists.first?.id ?? Id<ReminderList>(rawValue: "list-today")
        }
        return Draft(ReminderItem(listId: resolvedListId))
    }

    public func draftExistingReminder(id: Id<ReminderItem>) -> Draft<ReminderItem> {
        Draft(reminder(id: id))
    }

    public func draftCyclingPriority(draft: Draft<ReminderItem>) -> Draft<ReminderItem> {
        var next = draft
        switch next.value.priority {
        case .none: next.value.priority = .low
        case .low: next.value.priority = .medium
        case .medium: next.value.priority = .high
        case .high: next.value.priority = .none
        }
        next.isDirty = true
        return next
    }

    public func reminder(id: Id<ReminderItem>) -> ReminderItem {
        catalog.items.first(where: { $0.id == id }) ?? ReminderItem()
    }

    public func hasDueDate(id: Id<ReminderItem>) -> Bool {
        !reminder(id: id).dueDateIso8601.isEmpty
    }

    public func dueDateFor(id: Id<ReminderItem>) -> Date {
        let iso = reminder(id: id).dueDateIso8601
        if !iso.isEmpty, let parsed = ISO8601DateFormatter().date(from: iso) {
            return parsed
        }
        return clock.tomorrowDate
    }

    public func reminders(listId: Id<ReminderList>) -> [ReminderItem] {
        catalog.items.filter { $0.listId == listId && !$0.isCompleted }
    }

    public func completedReminders(listId: Id<ReminderList>) -> [ReminderItem] {
        catalog.items.filter { $0.listId == listId && $0.isCompleted }
    }

    public func smartListReminders(kind: SmartListKind) -> [ReminderItem] {
        switch kind {
        case .today: return todayReminders
        case .scheduled: return scheduledReminders
        case .all: return catalog.items.filter { !$0.isCompleted }
        case .flagged: return flaggedReminders
        }
    }

    public func smartListCompletedReminders(kind: SmartListKind) -> [ReminderItem] {
        switch kind {
        case .today:
            let dayPrefix = String(clock.nowIso.prefix(10))
            return catalog.items.filter { $0.isCompleted && $0.dueDateIso8601.hasPrefix(dayPrefix) }
        case .scheduled:
            return catalog.items.filter { $0.isCompleted && !$0.dueDateIso8601.isEmpty }
        case .all:
            return catalog.items.filter { $0.isCompleted }
        case .flagged:
            return catalog.items.filter { $0.isCompleted && $0.isFlagged }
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

    public func isListEmpty(listId: Id<ReminderList>) -> Bool {
        reminders(listId: listId).isEmpty
    }

    public func hasCompletedInList(listId: Id<ReminderList>) -> Bool {
        !completedReminders(listId: listId).isEmpty
    }

    public func isCompletedEmpty(listId: Id<ReminderList>) -> Bool {
        completedReminders(listId: listId).isEmpty
    }

    public func isSmartListEmpty(kind: SmartListKind) -> Bool {
        smartListReminders(kind: kind).isEmpty
    }

    public func hasCompletedInSmartList(kind: SmartListKind) -> Bool {
        !smartListCompletedReminders(kind: kind).isEmpty
    }

    public func isSmartCompletedEmpty(kind: SmartListKind) -> Bool {
        smartListCompletedReminders(kind: kind).isEmpty
    }

    private func allocateItemId(in next: RemindersCatalog) -> Id<ReminderItem> {
        var candidate = Id<ReminderItem>(rawValue: "item-\(nextIdSequence)")
        while next.items.contains(where: { $0.id == candidate }) {
            nextIdSequence += 1
            candidate = Id<ReminderItem>(rawValue: "item-\(nextIdSequence)")
        }
        nextIdSequence += 1
        return candidate
    }

    private func allocateListId(in next: RemindersCatalog) -> Id<ReminderList> {
        var candidate = Id<ReminderList>(rawValue: "list-\(nextIdSequence)")
        while next.lists.contains(where: { $0.id == candidate }) {
            nextIdSequence += 1
            candidate = Id<ReminderList>(rawValue: "list-\(nextIdSequence)")
        }
        nextIdSequence += 1
        return candidate
    }

    public func createReminder(
        draft: Draft<ReminderItem>,
        hasDueDate: Bool,
        dueDate: Date
    ) async throws(RemindersStoreCreateReminderFailure) {
        var item = draft.value
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard item.validateFieldConstraints().isEmpty else { throw .invalidTitle }
        item.dueDateIso8601 = hasDueDate ? ISO8601DateFormatter().string(from: dueDate) : ""
        var next = catalog
        if item.id.isEmpty || next.items.contains(where: { $0.id == item.id }) {
            item.id = allocateItemId(in: next)
        }
        if item.listId.isEmpty { item.listId = next.lists.first?.id ?? Id<ReminderList>(rawValue: "list-today") }
        if item.createdAtIso8601.isEmpty { item.createdAtIso8601 = clock.nowIso }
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

    public func saveReminder(
        draft: Draft<ReminderItem>,
        hasDueDate: Bool,
        dueDate: Date
    ) async throws(ReminderMutationFailure) {
        if isOffline { throw .offline }
        var proposed = draft.value
        proposed.title = proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard proposed.validateFieldConstraints().isEmpty else { throw .invalidTitle }
        proposed.dueDateIso8601 = hasDueDate ? ISO8601DateFormatter().string(from: dueDate) : ""
        guard let idx = catalog.items.firstIndex(where: { $0.id == proposed.id }) else {
            throw .notFound
        }
        // Preserve completion state while inspector edits title, notes, flag, priority, and due date
        proposed.isCompleted = catalog.items[idx].isCompleted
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

    public func deleteReminder(id: Id<ReminderItem>) async throws(ReminderMutationFailure) {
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

    public func toggleComplete(id: Id<ReminderItem>) async throws(RemindersStoreToggleCompleteFailure) {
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

    public func toggleFlag(id: Id<ReminderItem>) async throws(RemindersStoreToggleFlagFailure) {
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

    public func cyclePriority(id: Id<ReminderItem>) async throws(RemindersStoreCyclePriorityFailure) {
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

    public func setDueDate(id: Id<ReminderItem>, isoDate: String) async throws(RemindersStoreSetDueDateFailure) {
        guard let idx = catalog.items.firstIndex(where: { $0.id == id }) else { throw .syncConflict }
        guard isoDate.isEmpty || ISO8601DateFormatter().date(from: isoDate) != nil else { throw .syncConflict }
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
        guard list.validateFieldConstraints().isEmpty else { throw .invalidName }
        var next = catalog
        if list.id.isEmpty || next.lists.contains(where: { $0.id == list.id }) {
            list.id = allocateListId(in: next)
        }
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
        catalog = persistence.loadCatalog()
    }

    public func sync() async throws(ReminderMutationFailure) {
        if isOffline { throw .offline }
        catalog = persistence.loadCatalog()
    }

    public func fetchSearchResults(query: String) async throws(RemindersStoreSearchResultsFailure) -> [ReminderItem] {
        if let hook = searchDelayHook {
            await hook(query)
        }
        if isOffline {
            throw .offline
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        return catalog.items.filter {
            !$0.isCompleted && ($0.title.lowercased().contains(needle) || $0.notes.lowercased().contains(needle))
        }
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
    public var catalogQueue: StebeSerialQueue { backing.catalogQueue }
    public var searchResults: StebeQuerySlot<[ReminderItem], RemindersStoreSearchResultsFailure> { backing.searchResults }
    public var lists: [ReminderList] { backing.lists }
    public func reminderList(listId: Id<ReminderList>) -> ReminderList { backing.reminderList(listId: listId) }
    public func smartListHeader(kind: SmartListKind) -> ReminderList { backing.smartListHeader(kind: kind) }
    public func draftReminder(defaultListId: Id<ReminderList>?) -> Draft<ReminderItem> { backing.draftReminder(defaultListId: defaultListId) }
    public func draftExistingReminder(id: Id<ReminderItem>) -> Draft<ReminderItem> { backing.draftExistingReminder(id: id) }
    public func draftCyclingPriority(draft: Draft<ReminderItem>) -> Draft<ReminderItem> { backing.draftCyclingPriority(draft: draft) }
    public func reminder(id: Id<ReminderItem>) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: Id<ReminderItem>) -> Bool { backing.hasDueDate(id: id) }
    public func dueDateFor(id: Id<ReminderItem>) -> Date { backing.dueDateFor(id: id) }
    public func reminders(listId: Id<ReminderList>) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: Id<ReminderList>) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public func smartListReminders(kind: SmartListKind) -> [ReminderItem] { backing.smartListReminders(kind: kind) }
    public func smartListCompletedReminders(kind: SmartListKind) -> [ReminderItem] { backing.smartListCompletedReminders(kind: kind) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminders: [ReminderItem] { backing.openReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func isListEmpty(listId: Id<ReminderList>) -> Bool { backing.isListEmpty(listId: listId) }
    public func hasCompletedInList(listId: Id<ReminderList>) -> Bool { backing.hasCompletedInList(listId: listId) }
    public func isCompletedEmpty(listId: Id<ReminderList>) -> Bool { backing.isCompletedEmpty(listId: listId) }
    public func isSmartListEmpty(kind: SmartListKind) -> Bool { backing.isSmartListEmpty(kind: kind) }
    public func hasCompletedInSmartList(kind: SmartListKind) -> Bool { backing.hasCompletedInSmartList(kind: kind) }
    public func isSmartCompletedEmpty(kind: SmartListKind) -> Bool { backing.isSmartCompletedEmpty(kind: kind) }
    public func createReminder(draft: Draft<ReminderItem>, hasDueDate: Bool, dueDate: Date) async throws(RemindersStoreCreateReminderFailure) { try await backing.createReminder(draft: draft, hasDueDate: hasDueDate, dueDate: dueDate) }
    public func saveReminder(draft: Draft<ReminderItem>, hasDueDate: Bool, dueDate: Date) async throws(ReminderMutationFailure) { try await backing.saveReminder(draft: draft, hasDueDate: hasDueDate, dueDate: dueDate) }
    public func deleteReminder(id: Id<ReminderItem>) async throws(ReminderMutationFailure) { try await backing.deleteReminder(id: id) }
    public func toggleComplete(id: Id<ReminderItem>) async throws(RemindersStoreToggleCompleteFailure) { try await backing.toggleComplete(id: id) }
    public func toggleFlag(id: Id<ReminderItem>) async throws(RemindersStoreToggleFlagFailure) { try await backing.toggleFlag(id: id) }
    public func cyclePriority(id: Id<ReminderItem>) async throws(RemindersStoreCyclePriorityFailure) { try await backing.cyclePriority(id: id) }
    public func setDueDate(id: Id<ReminderItem>, isoDate: String) async throws(RemindersStoreSetDueDateFailure) { try await backing.setDueDate(id: id, isoDate: isoDate) }
    public func createList(draft: Draft<ReminderList>) async throws(RemindersStoreCreateListFailure) { try await backing.createList(draft: draft) }
    public func refresh() async throws(RemindersStoreRefreshFailure) { try await backing.refresh() }
    public func sync() async throws(ReminderMutationFailure) { try await backing.sync() }
    public func fetchSearchResults(query: String) async throws(RemindersStoreSearchResultsFailure) -> [ReminderItem] { try await backing.fetchSearchResults(query: query) }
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
    public var catalogQueue: StebeSerialQueue { backing.catalogQueue }
    public var searchResults: StebeQuerySlot<[ReminderItem], RemindersStoreSearchResultsFailure> { backing.searchResults }
    public var lists: [ReminderList] { backing.lists }
    public func reminderList(listId: Id<ReminderList>) -> ReminderList { backing.reminderList(listId: listId) }
    public func smartListHeader(kind: SmartListKind) -> ReminderList { backing.smartListHeader(kind: kind) }
    public func draftReminder(defaultListId: Id<ReminderList>?) -> Draft<ReminderItem> { backing.draftReminder(defaultListId: defaultListId) }
    public func draftExistingReminder(id: Id<ReminderItem>) -> Draft<ReminderItem> { backing.draftExistingReminder(id: id) }
    public func draftCyclingPriority(draft: Draft<ReminderItem>) -> Draft<ReminderItem> { backing.draftCyclingPriority(draft: draft) }
    public func reminder(id: Id<ReminderItem>) -> ReminderItem { backing.reminder(id: id) }
    public func hasDueDate(id: Id<ReminderItem>) -> Bool { backing.hasDueDate(id: id) }
    public func dueDateFor(id: Id<ReminderItem>) -> Date { backing.dueDateFor(id: id) }
    public func reminders(listId: Id<ReminderList>) -> [ReminderItem] { backing.reminders(listId: listId) }
    public func completedReminders(listId: Id<ReminderList>) -> [ReminderItem] { backing.completedReminders(listId: listId) }
    public func smartListReminders(kind: SmartListKind) -> [ReminderItem] { backing.smartListReminders(kind: kind) }
    public func smartListCompletedReminders(kind: SmartListKind) -> [ReminderItem] { backing.smartListCompletedReminders(kind: kind) }
    public var flaggedReminders: [ReminderItem] { backing.flaggedReminders }
    public var todayReminders: [ReminderItem] { backing.todayReminders }
    public var scheduledReminders: [ReminderItem] { backing.scheduledReminders }
    public var openReminders: [ReminderItem] { backing.openReminders }
    public var openReminderCount: Int { backing.openReminderCount }
    public func isListEmpty(listId: Id<ReminderList>) -> Bool { backing.isListEmpty(listId: listId) }
    public func hasCompletedInList(listId: Id<ReminderList>) -> Bool { backing.hasCompletedInList(listId: listId) }
    public func isCompletedEmpty(listId: Id<ReminderList>) -> Bool { backing.isCompletedEmpty(listId: listId) }
    public func isSmartListEmpty(kind: SmartListKind) -> Bool { backing.isSmartListEmpty(kind: kind) }
    public func hasCompletedInSmartList(kind: SmartListKind) -> Bool { backing.hasCompletedInSmartList(kind: kind) }
    public func isSmartCompletedEmpty(kind: SmartListKind) -> Bool { backing.isSmartCompletedEmpty(kind: kind) }
    public func createReminder(draft: Draft<ReminderItem>, hasDueDate: Bool, dueDate: Date) async throws(RemindersStoreCreateReminderFailure) { try await backing.createReminder(draft: draft, hasDueDate: hasDueDate, dueDate: dueDate) }
    public func saveReminder(draft: Draft<ReminderItem>, hasDueDate: Bool, dueDate: Date) async throws(ReminderMutationFailure) { try await backing.saveReminder(draft: draft, hasDueDate: hasDueDate, dueDate: dueDate) }
    public func deleteReminder(id: Id<ReminderItem>) async throws(ReminderMutationFailure) { try await backing.deleteReminder(id: id) }
    public func toggleComplete(id: Id<ReminderItem>) async throws(RemindersStoreToggleCompleteFailure) { try await backing.toggleComplete(id: id) }
    public func toggleFlag(id: Id<ReminderItem>) async throws(RemindersStoreToggleFlagFailure) { try await backing.toggleFlag(id: id) }
    public func cyclePriority(id: Id<ReminderItem>) async throws(RemindersStoreCyclePriorityFailure) { try await backing.cyclePriority(id: id) }
    public func setDueDate(id: Id<ReminderItem>, isoDate: String) async throws(RemindersStoreSetDueDateFailure) { try await backing.setDueDate(id: id, isoDate: isoDate) }
    public func createList(draft: Draft<ReminderList>) async throws(RemindersStoreCreateListFailure) { try await backing.createList(draft: draft) }
    public func refresh() async throws(RemindersStoreRefreshFailure) { try await backing.refresh() }
    public func sync() async throws(ReminderMutationFailure) { try await backing.sync() }
    public func fetchSearchResults(query: String) async throws(RemindersStoreSearchResultsFailure) -> [ReminderItem] { try await backing.fetchSearchResults(query: query) }
}
