import Foundation
import Observation

// Pure-Foundation domain model and adapter surface matching reminders.proto and ReminderDomain.stebe.

public enum ReminderPriority: String, Codable, CaseIterable, Sendable {
    case none = "REMINDER_PRIORITY_NONE"
    case low = "REMINDER_PRIORITY_LOW"
    case medium = "REMINDER_PRIORITY_MEDIUM"
    case high = "REMINDER_PRIORITY_HIGH"

    public var next: ReminderPriority {
        switch self {
        case .none: return .low
        case .low: return .medium
        case .medium: return .high
        case .high: return .none
        }
    }
}

public enum ReminderListColor: String, Codable, CaseIterable, Sendable {
    case unspecified = "REMINDER_LIST_COLOR_UNSPECIFIED"
    case blue = "REMINDER_LIST_COLOR_BLUE"
    case orange = "REMINDER_LIST_COLOR_ORANGE"
    case green = "REMINDER_LIST_COLOR_GREEN"
    case purple = "REMINDER_LIST_COLOR_PURPLE"
}

public enum SmartListKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case today = "SMART_LIST_KIND_TODAY"
    case scheduled = "SMART_LIST_KIND_SCHEDULED"
    case all = "SMART_LIST_KIND_ALL"
    case flagged = "SMART_LIST_KIND_FLAGGED"

    public var id: String { rawValue }
}

public struct ReminderSmartList: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let kind: SmartListKind

    public init(kind: SmartListKind) {
        self.id = kind.rawValue
        self.kind = kind
    }
}

public struct ReminderList: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var color: ReminderListColor

    public init(id: String, name: String, color: ReminderListColor) {
        self.id = id
        self.name = name
        self.color = color
    }
}

public struct ReminderItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var listID: String
    public var title: String
    public var notes: String
    public var isCompleted: Bool
    public var isFlagged: Bool
    public var priority: ReminderPriority
    public var dueDateISO8601: String?
    public var createdAtISO8601: String

    public init(
        id: String,
        listID: String,
        title: String,
        notes: String,
        isCompleted: Bool,
        isFlagged: Bool,
        priority: ReminderPriority,
        dueDateISO8601: String?,
        createdAtISO8601: String
    ) {
        self.id = id
        self.listID = listID
        self.title = title
        self.notes = notes
        self.isCompleted = isCompleted
        self.isFlagged = isFlagged
        self.priority = priority
        self.dueDateISO8601 = dueDateISO8601
        self.createdAtISO8601 = createdAtISO8601
    }
}

public struct RemindersCatalog: Codable, Equatable, Sendable {
    public var lists: [ReminderList]
    public var items: [ReminderItem]

    public init(lists: [ReminderList], items: [ReminderItem]) {
        self.lists = lists
        self.items = items
    }

    public static let previewSeed = RemindersCatalog(
        lists: [
            ReminderList(id: "list-today", name: "Today", color: .blue),
            ReminderList(id: "list-work", name: "Work", color: .orange),
            ReminderList(id: "list-home", name: "Home", color: .green),
        ],
        items: [
            ReminderItem(
                id: "item-review-compiler",
                listID: "list-today",
                title: "Review Stebe compiler output",
                notes: "Check emitted SwiftUI, copy catalog, and app signatures",
                isCompleted: false,
                isFlagged: true,
                priority: .high,
                dueDateISO8601: "2026-12-28T09:00:00Z",
                createdAtISO8601: "2026-12-27T18:00:00Z"
            ),
            ReminderItem(
                id: "item-ship-reminders",
                listID: "list-work",
                title: "Validate Apple Reminders parity",
                notes: "Confirm smart lists, composer, inspector, and offline recovery",
                isCompleted: false,
                isFlagged: true,
                priority: .high,
                dueDateISO8601: "2026-12-29T10:30:00Z",
                createdAtISO8601: "2026-12-27T19:15:00Z"
            ),
            ReminderItem(
                id: "item-sync-store",
                listID: "list-work",
                title: "Sync pure-Swift store adapter",
                notes: "Typecheck the adapter and verify failure sets",
                isCompleted: true,
                isFlagged: false,
                priority: .medium,
                dueDateISO8601: "2026-12-27T16:00:00Z",
                createdAtISO8601: "2026-12-26T11:00:00Z"
            ),
            ReminderItem(
                id: "item-water-plants",
                listID: "list-home",
                title: "Water the plants",
                notes: "Living room and balcony",
                isCompleted: false,
                isFlagged: false,
                priority: .low,
                dueDateISO8601: "2026-12-28T18:00:00Z",
                createdAtISO8601: "2026-12-26T09:00:00Z"
            ),
            ReminderItem(
                id: "item-book-dentist",
                listID: "list-home",
                title: "Book dentist appointment",
                notes: "Check availability next week",
                isCompleted: false,
                isFlagged: false,
                priority: .none,
                dueDateISO8601: "2027-01-04T09:00:00Z",
                createdAtISO8601: "2026-12-25T14:20:00Z"
            ),
        ]
    )
}

public struct Draft<Value: Equatable & Sendable>: Equatable, Sendable {
    public private(set) var value: Value
    public let isNew: Bool

    public init(value: Value, isNew: Bool = true) {
        self.value = value
        self.isNew = isNew
    }

    public func commit() -> Value {
        value
    }
}

public enum ReminderMutationFailure: Error, Equatable, Sendable {
    case storageFull
    case syncConflict
    case notFound
    case offline
}

public protocol ReminderClock: Sendable {
    func nowISO8601() -> String
}

public struct SystemReminderClock: ReminderClock {
    public init() {}

    public func nowISO8601() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}

public struct FixedReminderClock: ReminderClock {
    public let fixedISO8601: String

    public init(fixedISO8601: String = "2026-12-28T09:00:00Z") {
        self.fixedISO8601 = fixedISO8601
    }

    public func nowISO8601() -> String {
        fixedISO8601
    }
}

public protocol ReminderPersistence: Sendable {
    func loadCatalog() throws -> RemindersCatalog?
    func saveCatalog(_ catalog: RemindersCatalog) throws
}

public final class InMemoryReminderPersistence: ReminderPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: RemindersCatalog?

    public init(initial: RemindersCatalog? = nil) {
        self.stored = initial
    }

    public func loadCatalog() throws -> RemindersCatalog? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    public func saveCatalog(_ catalog: RemindersCatalog) throws {
        lock.lock()
        defer { lock.unlock() }
        stored = catalog
    }
}

public final class FileReminderPersistence: ReminderPersistence, @unchecked Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = base
                .appendingPathComponent("StebeAppleReminders", isDirectory: true)
                .appendingPathComponent("reminders.json", isDirectory: false)
        }
    }

    public func loadCatalog() throws -> RemindersCatalog? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(RemindersCatalog.self, from: data)
    }

    public func saveCatalog(_ catalog: RemindersCatalog) throws {
        let data = try JSONEncoder().encode(catalog)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

@MainActor
public protocol RemindersStoreProtocol: AnyObject {
    var catalog: RemindersCatalog { get set }
    var clock: ReminderClock { get }
    func persist() throws(ReminderMutationFailure)
    func reloadFromPersistence() throws(ReminderMutationFailure)
    func performSync() throws(ReminderMutationFailure)
}

@MainActor
public extension RemindersStoreProtocol {
    func smartLists() -> [ReminderSmartList] {
        SmartListKind.allCases.map { ReminderSmartList(kind: $0) }
    }

    func lists() -> [ReminderList] {
        catalog.lists
    }

    func reminders(listID: String) -> [ReminderItem] {
        catalog.items.filter { $0.listID == listID && !$0.isCompleted }
    }

    func completedReminders(listID: String) -> [ReminderItem] {
        catalog.items.filter { $0.listID == listID && $0.isCompleted }
    }

    func flaggedReminders() -> [ReminderItem] {
        catalog.items.filter { $0.isFlagged && !$0.isCompleted }
    }

    func todayReminders() -> [ReminderItem] {
        let today = String(clock.nowISO8601().prefix(10))
        return catalog.items.filter { !$0.isCompleted && ($0.dueDateISO8601?.hasPrefix(today) ?? false) }
    }

    func scheduledReminders() -> [ReminderItem] {
        let now = clock.nowISO8601()
        return catalog.items.filter {
            guard !$0.isCompleted, let due = $0.dueDateISO8601 else { return false }
            return due > now
        }
    }

    func openReminderCount() -> Int {
        catalog.items.filter { !$0.isCompleted }.count
    }

    func beginNewReminder(listID: String) -> Draft<ReminderItem> {
        let item = ReminderItem(
            id: UUID().uuidString,
            listID: listID,
            title: "",
            notes: "",
            isCompleted: false,
            isFlagged: false,
            priority: .none,
            dueDateISO8601: nil,
            createdAtISO8601: clock.nowISO8601()
        )
        return Draft(value: item, isNew: true)
    }

    func beginNewList() -> Draft<ReminderList> {
        Draft(value: ReminderList(id: UUID().uuidString, name: "", color: .blue), isNew: true)
    }

    func createReminder(commit draft: Draft<ReminderItem>) throws(ReminderMutationFailure) {
        let item = draft.commit()
        try mutateCatalog { catalog in
            catalog.items.append(item)
        }
    }

    func saveReminder(commit draft: Draft<ReminderItem>) throws(ReminderMutationFailure) {
        let item = draft.commit()
        guard let index = catalog.items.firstIndex(where: { $0.id == item.id }) else {
            throw .notFound
        }
        try mutateCatalog { catalog in
            catalog.items[index] = item
        }
    }

    func deleteReminder(id: String) throws(ReminderMutationFailure) {
        guard catalog.items.contains(where: { $0.id == id }) else {
            throw .notFound
        }
        try mutateCatalog { catalog in
            catalog.items.removeAll { $0.id == id }
        }
    }

    func toggleComplete(id: String) throws(ReminderMutationFailure) {
        guard let index = catalog.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        try mutateCatalog { catalog in
            catalog.items[index].isCompleted.toggle()
        }
    }

    func toggleFlag(id: String) throws(ReminderMutationFailure) {
        guard let index = catalog.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        try mutateCatalog { catalog in
            catalog.items[index].isFlagged.toggle()
        }
    }

    func cyclePriority(id: String) throws(ReminderMutationFailure) {
        guard let index = catalog.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        try mutateCatalog { catalog in
            catalog.items[index].priority = catalog.items[index].priority.next
        }
    }

    func setDueDate(id: String, isoDate: String) throws(ReminderMutationFailure) {
        guard let index = catalog.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        try mutateCatalog { catalog in
            catalog.items[index].dueDateISO8601 = isoDate
        }
    }

    func createList(commit draft: Draft<ReminderList>) throws(ReminderMutationFailure) {
        let list = draft.commit()
        try mutateCatalog { catalog in
            catalog.lists.append(list)
        }
    }

    func refresh() throws(ReminderMutationFailure) {
        try reloadFromPersistence()
    }

    func sync() throws(ReminderMutationFailure) {
        try performSync()
    }

    private func mutateCatalog(_ body: (inout RemindersCatalog) -> Void) throws(ReminderMutationFailure) {
        let previous = catalog
        var next = catalog
        body(&next)
        catalog = next
        do {
            try persist()
        } catch {
            catalog = previous
            throw error
        }
    }
}

@MainActor
@Observable
public final class InMemoryRemindersStore: RemindersStoreProtocol {
    public var catalog: RemindersCatalog
    public let clock: ReminderClock
    private let persistence: ReminderPersistence?

    public init(
        catalog: RemindersCatalog = .previewSeed,
        clock: ReminderClock = FixedReminderClock(),
        persistence: ReminderPersistence? = nil
    ) {
        self.catalog = catalog
        self.clock = clock
        self.persistence = persistence
    }

    public func persist() throws(ReminderMutationFailure) {
        guard let persistence else { return }
        do {
            try persistence.saveCatalog(catalog)
        } catch {
            throw .storageFull
        }
    }

    public func reloadFromPersistence() throws(ReminderMutationFailure) {
        guard let persistence else { return }
        do {
            if let loaded = try persistence.loadCatalog() {
                catalog = loaded
            }
        } catch {
            throw .storageFull
        }
    }

    public func performSync() throws(ReminderMutationFailure) {
        try persist()
    }
}

@MainActor
@Observable
public final class LiveRemindersStore: RemindersStoreProtocol {
    public var catalog: RemindersCatalog
    public let clock: ReminderClock
    private let persistence: ReminderPersistence

    public init(
        persistence: ReminderPersistence = FileReminderPersistence(),
        clock: ReminderClock = SystemReminderClock(),
        fallback: RemindersCatalog = .previewSeed
    ) {
        self.persistence = persistence
        self.clock = clock
        self.catalog = (try? persistence.loadCatalog()) ?? fallback
    }

    public func persist() throws(ReminderMutationFailure) {
        do {
            try persistence.saveCatalog(catalog)
        } catch {
            throw .storageFull
        }
    }

    public func reloadFromPersistence() throws(ReminderMutationFailure) {
        do {
            if let loaded = try persistence.loadCatalog() {
                catalog = loaded
            }
        } catch {
            throw .offline
        }
    }

    public func performSync() throws(ReminderMutationFailure) {
        do {
            try persistence.saveCatalog(catalog)
            if let loaded = try persistence.loadCatalog() {
                catalog = loaded
            }
        } catch {
            throw .offline
        }
    }
}

@MainActor
@Observable
public final class OfflineRemindersStore: RemindersStoreProtocol {
    public var catalog: RemindersCatalog
    public let clock: ReminderClock
    private let persistence: ReminderPersistence?

    public init(
        catalog: RemindersCatalog = .previewSeed,
        clock: ReminderClock = FixedReminderClock(),
        persistence: ReminderPersistence? = InMemoryReminderPersistence(initial: .previewSeed)
    ) {
        self.catalog = catalog
        self.clock = clock
        self.persistence = persistence
    }

    public func persist() throws(ReminderMutationFailure) {
        guard let persistence else { return }
        do {
            try persistence.saveCatalog(catalog)
        } catch {
            throw .storageFull
        }
    }

    public func reloadFromPersistence() throws(ReminderMutationFailure) {
        throw .offline
    }

    public func performSync() throws(ReminderMutationFailure) {
        throw .offline
    }
}
