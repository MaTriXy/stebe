import Foundation

/// Real executable end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// Apple Reminders SwiftUI/Machine/Runtime/ProtoModels/SampleData files and RemindersStore.swift.
/// Proves zero stubs: on-enter textproto load, NavigationStack push with listId, composer Draft
/// create + disk reload, inspector flag/priority mutation, delete, and offline failure recovery.
@main
struct RemindersEndToEndRunner {
    static func fail(_ message: String) -> Never {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }

    static func expect(_ condition: Bool, _ message: String) {
        if !condition { fail(message) }
    }

    @MainActor
    static func main() async {
        let clock = FixedReminderClock()
        let previewStore = InMemoryRemindersStore(catalog: StebeSampleData.defaultReminders)
        let root = RemindersRootFlowRuntime(remindersStore: previewStore, reminderClock: clock)
        expect(previewStore.lists.isEmpty, "Store must not be pre-populated before on enter refresh()")
        await root.runOnEnter()
        expect(root.machine.phase == .overview, "Expected .overview after on enter refresh()")
        expect(previewStore.lists.count == 3, "Expected 3 seeded lists from default_reminders.textproto")
        expect(previewStore.openReminderCount == 4, "Expected 4 open seeded reminders")

        // Push custom list detail with real listId payload
        root.dispatch(.openList("list-work"))
        expect(root.machine.navigationPath == [.reminderListDetailFlow(listId: "list-work")], "Expected NavigationStack push with listId 'list-work'")

        // Detail flow: toggle complete on real seeded item + inspect priority/flag
        let detail = ReminderListDetailFlowRuntime(listId: "list-work", remindersStore: previewStore)
        expect(previewStore.reminders(listId: "list-work").count == 1, "Expected 1 open work reminder")
        detail.dispatch(.toggleComplete("item-ship-reminders"))
        await detail.waitForIdle()
        expect(previewStore.reminders(listId: "list-work").isEmpty, "Expected item-ship-reminders to become completed")
        expect(previewStore.completedReminders(listId: "list-work").count == 2, "Expected 2 completed work reminders")

        // Inspector flow: flag + cyclePriority
        let inspector = ReminderInspectorFlowRuntime(reminderId: "item-water-plants", remindersStore: previewStore)
        expect(!previewStore.reminder(id: "item-water-plants").isFlagged, "Expected unflagged initially")
        inspector.dispatch(.toggleFlag)
        await inspector.waitForIdle()
        expect(previewStore.reminder(id: "item-water-plants").isFlagged, "Expected flagged after toggleFlag")
        inspector.dispatch(.cyclePriority)
        await inspector.waitForIdle()
        expect(previewStore.reminder(id: "item-water-plants").priority == .medium, "Expected priority .low -> .medium")

        // Real disk persistence round-trip: create list + create reminder -> reload fresh FileReminderPersistence -> delete
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stebe-reminders-e2e-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let diskStore = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let diskRoot = RemindersRootFlowRuntime(remindersStore: diskStore, reminderClock: clock)
        await diskRoot.runOnEnter()

        let composer = ReminderComposerFlowRuntime(remindersStore: diskStore)
        composer.machine.draft.value.title = "Buy espresso beans"
        composer.machine.draft.value.listId = "list-home"
        composer.machine.draft.value.isFlagged = true
        composer.dispatch(.saveReminder)
        await composer.waitForIdle()
        expect(composer.machine.didReturn, "Expected composer to return after saving reminder to disk")

        // Reload from brand-new FileReminderPersistence
        let reloadedStore = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let reloadedRoot = RemindersRootFlowRuntime(remindersStore: reloadedStore, reminderClock: clock)
        await reloadedRoot.runOnEnter()
        let created = reloadedStore.reminders(listId: "list-home").first(where: { $0.title == "Buy espresso beans" })
        expect(created != nil && created?.isFlagged == true, "Expected saved reminder to survive disk reload")

        // Delete persisted reminder via ReminderDeleteConfirmFlowRuntime
        let del = ReminderDeleteConfirmFlowRuntime(reminderId: created!.id, remindersStore: reloadedStore)
        del.dispatch(.confirmDelete)
        await del.waitForIdle()
        expect(del.machine.didReturn, "Expected delete flow to return on success")
        expect(reloadedStore.reminders(listId: "list-home").allSatisfy { $0.id != created!.id }, "Expected reminder deleted")

        // Offline world: boot -> real thrown .offline -> .loadError -> dismiss recovers; delete offline -> .deleteOffline -> cancel recovers
        let offlineStore = OfflineRemindersStore()
        let offlineRoot = RemindersRootFlowRuntime(remindersStore: offlineStore, reminderClock: clock)
        await offlineRoot.runOnEnter()
        expect(offlineRoot.machine.phase == .loadError, "Expected .loadError on real thrown .offline refresh")
        offlineRoot.dispatch(.dismissError)
        expect(offlineRoot.machine.phase == .overview, "Expected dismissError to recover to .overview")

        let offlineDel = ReminderDeleteConfirmFlowRuntime(reminderId: "item-water-plants", remindersStore: offlineStore)
        offlineDel.dispatch(.confirmDelete)
        await offlineDel.waitForIdle()
        expect(offlineDel.machine.phase == .deleteOffline, "Expected .deleteOffline on real thrown .offline delete")
        offlineDel.dispatch(.cancelDelete)
        expect(offlineDel.machine.didReturn, "Expected cancelDelete to return from .deleteOffline")

        print("PASS: Apple Reminders end-to-end execution verified (on-enter textproto load, NavigationStack push, toggleComplete, inspector mutations, Draft save + disk reload, delete, and offline failure recovery)")
    }
}
