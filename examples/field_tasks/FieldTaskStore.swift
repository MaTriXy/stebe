import Foundation
import Observation

@MainActor
public final class SystemFieldTaskClock: FieldTaskClock {
    public init() {}
    public var nowEpochSeconds: Int { Int(Date().timeIntervalSince1970) }
}

@MainActor
public final class FixedFieldTaskClock: FieldTaskClock {
    public init() {}
    public var nowEpochSeconds: Int { 1_800_000_000 }
}

@MainActor
@Observable
public final class LiveFieldTaskStore: FieldTaskStore {
    public private(set) var tasks: [FieldTask]

    public init(initial: [FieldTask] = StebeSampleData.defaultTasks.tasks) {
        self.tasks = initial
    }

    public func refresh() async throws(FieldTaskStoreRefreshFailure) {}

    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) {
        var next = draft.value
        if next.id.isEmpty { next.id = "task-\(UUID().uuidString.prefix(8))" }
        tasks.append(next)
    }
}

@MainActor
public final class InMemoryFieldTaskStore: FieldTaskStore {
    private let backing = LiveFieldTaskStore()
    public init() {}
    public var tasks: [FieldTask] { backing.tasks }
    public func refresh() async throws(FieldTaskStoreRefreshFailure) { try await backing.refresh() }
    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) { try await backing.saveTask(draft: draft) }
}

@MainActor
public final class OfflineFieldTaskStore: FieldTaskStore {
    public init() {}
    public var tasks: [FieldTask] { StebeSampleData.defaultTasks.tasks }
    public func refresh() async throws(FieldTaskStoreRefreshFailure) { throw .offline }
    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) { throw .offline }
}
