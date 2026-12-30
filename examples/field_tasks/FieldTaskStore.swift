import Foundation
import Observation

@MainActor
@Observable
public final class LiveFieldTaskStore: FieldTaskStore {
    public private(set) var tasks: [FieldTask]
    private var nextIdSequence: Int = 1

    public init(initial: [FieldTask] = StebeSampleData.defaultTasks.tasks) {
        self.tasks = initial
    }

    public func task(id: Id<FieldTask>) -> FieldTask {
        tasks.first { $0.id == id } ?? FieldTask()
    }

    public func refresh() async throws(FieldTaskStoreRefreshFailure) {
        tasks = tasks.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) {
        var next = draft.value
        if next.id.isEmpty {
            var candidate = Id<FieldTask>(rawValue: "task-\(nextIdSequence)")
            while tasks.contains(where: { $0.id == candidate }) {
                nextIdSequence += 1
                candidate = Id<FieldTask>(rawValue: "task-\(nextIdSequence)")
            }
            next.id = candidate
            nextIdSequence += 1
        }
        tasks.append(next)
    }
}

@MainActor
public final class InMemoryFieldTaskStore: FieldTaskStore {
    private let backing = LiveFieldTaskStore()
    public init() {}
    public var tasks: [FieldTask] { backing.tasks }
    public func task(id: Id<FieldTask>) -> FieldTask { backing.task(id: id) }
    public func refresh() async throws(FieldTaskStoreRefreshFailure) { try await backing.refresh() }
    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) { try await backing.saveTask(draft: draft) }
}

@MainActor
public final class OfflineFieldTaskStore: FieldTaskStore {
    public init() {}
    public var tasks: [FieldTask] { StebeSampleData.defaultTasks.tasks }
    public func task(id: Id<FieldTask>) -> FieldTask { tasks.first { $0.id == id } ?? FieldTask() }
    public func refresh() async throws(FieldTaskStoreRefreshFailure) { throw .offline }
    public func saveTask(draft: Draft<FieldTask>) async throws(SaveTaskFailure) { throw .offline }
}
