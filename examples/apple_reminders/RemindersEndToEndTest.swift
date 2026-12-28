import Foundation

/// Root-driven end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// Apple Reminders SwiftUI/Machine/Runtime/ProtoModels/SampleData files and RemindersStore.swift.
/// Drives every child screen and modal through parent `makeChildRuntime` / `makeModalRuntime` + `onReturn`.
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
        let clock = FixedReminderClock(nowIso: "2026-12-28T12:00:00Z")
        let previewStore = InMemoryRemindersStore(catalog: StebeSampleData.defaultReminders)
        let root = RemindersRootFlowRuntime(remindersStore: previewStore, reminderClock: clock)
        expect(previewStore.lists.isEmpty, "Store must not be pre-populated before on enter refresh()")
        await root.runOnEnter()
        expect(root.machine.phase == .overview, "Expected .overview after on enter refresh()")
        expect(previewStore.lists.count == 3, "Expected 3 seeded lists from default_reminders.textproto")
        expect(previewStore.openReminderCount == 4, "Expected 4 open seeded reminders")

        // 1. Smart lists route to distinct smart:* views and BackToOverview pops navigationPath via onReturn
        root.dispatch(.openFlagged)
        guard let flagRoute = root.machine.navigationPath.last,
              case .reminderListDetailFlow(let flaggedDetail) = root.makeChildRuntime(for: flagRoute) else {
            fail("Expected root.navigationPath to push Flagged smart list")
        }
        expect(flaggedDetail.machine.listId == "smart:flagged", "Expected smart:flagged listId")
        expect(previewStore.reminders(listId: flaggedDetail.machine.listId).count == 2, "Expected 2 flagged open reminders")
        flaggedDetail.dispatch(.backToOverview)
        expect(flaggedDetail.machine.didReturn, "Expected BackToOverview to set didReturn")
        expect(root.machine.navigationPath.isEmpty, "Expected BackToOverview onReturn to pop root.navigationPath")

        root.dispatch(.openScheduled)
        guard let schedRoute = root.machine.navigationPath.last,
              case .reminderListDetailFlow(let schedDetail) = root.makeChildRuntime(for: schedRoute) else {
            fail("Expected root.navigationPath to push Scheduled smart list")
        }
        expect(schedDetail.machine.listId == "smart:scheduled", "Expected smart:scheduled listId")
        expect(previewStore.reminders(listId: schedDetail.machine.listId).count == 4, "Expected 4 scheduled open reminders")
        schedDetail.dispatch(.backToOverview)
        expect(root.machine.navigationPath.isEmpty, "Expected pop after Scheduled")

        // 2. Push custom list "list-work" -> toggleComplete -> open inspector modal -> flag, priority, setDueDate
        root.dispatch(.openList("list-work"))
        guard let workRoute = root.machine.navigationPath.last,
              case .reminderListDetailFlow(let detail) = root.makeChildRuntime(for: workRoute) else {
            fail("Expected root.navigationPath to push list-work")
        }
        expect(previewStore.reminders(listId: "list-work").count == 1, "Expected 1 open work reminder")
        detail.dispatch(.toggleComplete("item-ship-reminders"))
        await detail.waitForIdle()
        expect(previewStore.reminders(listId: "list-work").isEmpty, "Expected item-ship-reminders to become completed")
        expect(previewStore.completedReminders(listId: "list-work").count == 2, "Expected 2 completed work reminders")

        detail.dispatch(.openInspector("item-water-plants"))
        guard let inspModal = detail.machine.activeModal,
              case .reminderInspectorFlow(let inspector) = detail.makeModalRuntime(for: inspModal) else {
            fail("Expected detail.activeModal to present ReminderInspectorFlow")
        }
        expect(!previewStore.reminder(id: "item-water-plants").isFlagged, "Expected unflagged initially")
        inspector.dispatch(.toggleFlag)
        await inspector.waitForIdle()
        expect(previewStore.reminder(id: "item-water-plants").isFlagged, "Expected flagged after toggleFlag")
        inspector.dispatch(.cyclePriority)
        await inspector.waitForIdle()
        expect(previewStore.reminder(id: "item-water-plants").priority == .medium, "Expected priority .low -> .medium")
        inspector.dispatch(.setDueDate)
        await inspector.waitForIdle()
        expect(previewStore.reminder(id: "item-water-plants").dueDateIso8601 == "2026-12-29T12:00:00Z", "Expected SetDueDate to save ReminderClock.tomorrowIso (tomorrow, not today)")
        inspector.dispatch(.closeInspector)
        expect(detail.machine.activeModal == nil, "Expected CloseInspector to dismiss parent modal via onReturn")

        // 3. Proto field constraints live in Swift models
        expect(ReminderItem.titleMaxLength == 120, "Expected ReminderItem.titleMaxLength from reminders.proto")
        expect(ReminderList.nameMaxLength == 60, "Expected ReminderList.nameMaxLength from reminders.proto")

        // 4. Real disk persistence round-trip + double-tap guard -> reload fresh FileReminderPersistence -> delete via alert
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stebe-reminders-e2e-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let diskStore = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let diskRoot = RemindersRootFlowRuntime(remindersStore: diskStore, reminderClock: clock)
        await diskRoot.runOnEnter()

        diskRoot.dispatch(.createReminder)
        guard let compModal = diskRoot.machine.activeModal,
              case .reminderComposerFlow(let composer) = diskRoot.makeModalRuntime(for: compModal) else {
            fail("Expected composer modal from root")
        }
        composer.machine.draft.value.title = "Buy espresso beans"
        composer.machine.draft.value.listId = "list-home"
        composer.machine.draft.value.isFlagged = true
        composer.dispatch(.saveReminder)
        composer.dispatch(.saveReminder) // double-tap in-flight must be ignored
        await composer.waitForIdle()
        composer.dispatch(.saveReminder) // post-return tap must be ignored
        await composer.waitForIdle()
        expect(diskRoot.machine.activeModal == nil, "Expected composer modal dismissed via onReturn")

        let reloadedStore = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let reloadedRoot = RemindersRootFlowRuntime(remindersStore: reloadedStore, reminderClock: clock)
        await reloadedRoot.runOnEnter()
        let matches = reloadedStore.reminders(listId: "list-home").filter { $0.title == "Buy espresso beans" }
        expect(matches.count == 1 && matches[0].isFlagged, "Expected exactly 1 saved reminder surviving disk reload (no duplicate!)")
        let createdId = matches[0].id

        reloadedRoot.dispatch(.openList("list-home"))
        guard let homeRoute = reloadedRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let homeDetail) = reloadedRoot.makeChildRuntime(for: homeRoute) else {
            fail("Expected home detail route")
        }
        homeDetail.dispatch(.openInspector(createdId))
        guard let relInspModal = homeDetail.machine.activeModal,
              case .reminderInspectorFlow(let relInsp) = homeDetail.makeModalRuntime(for: relInspModal) else {
            fail("Expected inspector modal on reloaded store")
        }
        relInsp.dispatch(.requestDelete)
        guard let delModal = relInsp.machine.activeModal,
              case .reminderDeleteConfirmFlow(let delAlert) = relInsp.makeModalRuntime(for: delModal) else {
            fail("Expected delete alert modal")
        }
        delAlert.dispatch(.confirmDelete)
        await delAlert.waitForIdle()
        expect(relInsp.machine.activeModal == nil, "Expected delete alert dismissed via onReturn")
        expect(relInsp.machine.didReturn, "Expected confirmed delete alert ok -> return to close inspector")
        expect(homeDetail.machine.activeModal == nil, "Expected inspector modal dismissed after delete confirmation")
        expect(reloadedStore.reminders(listId: "list-home").allSatisfy { $0.id != createdId }, "Expected reminder deleted")

        // 5. Offline world: boot -> .loadError -> dismiss; delete offline -> .deleteOffline -> cancel
        let offlineStore = OfflineRemindersStore()
        let offlineRoot = RemindersRootFlowRuntime(remindersStore: offlineStore, reminderClock: clock)
        await offlineRoot.runOnEnter()
        expect(offlineRoot.machine.phase == .loadError, "Expected .loadError on thrown .offline refresh")
        offlineRoot.dispatch(.dismissError)
        expect(offlineRoot.machine.phase == .overview, "Expected dismissError to recover to .overview")

        let offlineDel = ReminderDeleteConfirmFlowRuntime(reminderId: "item-water-plants", remindersStore: offlineStore)
        offlineDel.dispatch(.confirmDelete)
        await offlineDel.waitForIdle()
        expect(offlineDel.machine.phase == .deleteOffline, "Expected .deleteOffline on thrown .offline delete")
        offlineDel.dispatch(.cancelDelete)
        expect(offlineDel.machine.didReturn, "Expected cancelDelete to return from .deleteOffline")

        print("PASS: Apple Reminders root-driven end-to-end execution verified")
    }
}
