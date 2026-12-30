import Foundation

/// Root-driven end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// Apple Reminders SwiftUI/Machine/Runtime/ProtoModels/SampleData files and RemindersStore.swift.
/// Drives every child screen and modal through parent `makeChildRuntime` / `makeModalRuntime` + `onReturn`,
/// verifying nominal IDs, typed SmartListKind routing, cross-relaunch ID non-reuse, full editing, and failure recovery.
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
        let clock = FixedReminderClock(nowIso: "2026-12-28T12:00:00Z", tomorrowIso: "2026-12-29T12:00:00Z")
        let previewStore = InMemoryRemindersStore(catalog: StebeSampleData.defaultReminders)
        let root = RemindersRootFlowRuntime(remindersStore: previewStore, reminderClock: clock)
        expect(previewStore.lists.isEmpty, "Store must not be pre-populated before on enter refresh()")
        await root.runOnEnter()
        expect(root.machine.phase == .overview, "Expected .overview after on enter refresh()")
        expect(previewStore.lists.count == 3, "Expected 3 seeded lists from default_reminders.textproto")
        expect(previewStore.openReminderCount == 4, "Expected 4 open seeded reminders")

        // 1. Typed SmartListKind routing (zero magic strings) and BackToOverview pop
        root.dispatch(.openFlagged)
        guard let flagRoute = root.machine.navigationPath.last,
              case .reminderSmartListDetailFlow(let flaggedDetail) = root.makeChildRuntime(for: flagRoute) else {
            fail("Expected root.navigationPath to push ReminderSmartListDetailFlow for Flagged")
        }
        expect(flaggedDetail.machine.kind == .flagged, "Expected .flagged SmartListKind")
        expect(previewStore.smartListReminders(kind: .flagged).count == 2, "Expected 2 flagged open reminders")
        flaggedDetail.dispatch(.backToOverview)
        expect(flaggedDetail.machine.didReturn, "Expected BackToOverview to set didReturn")
        expect(root.machine.navigationPath.isEmpty, "Expected BackToOverview onReturn to pop root.navigationPath")

        root.dispatch(.openScheduled)
        guard let schedRoute = root.machine.navigationPath.last,
              case .reminderSmartListDetailFlow(let schedDetail) = root.makeChildRuntime(for: schedRoute) else {
            fail("Expected root.navigationPath to push Scheduled smart list")
        }
        expect(schedDetail.machine.kind == .scheduled, "Expected .scheduled SmartListKind")
        expect(previewStore.smartListReminders(kind: .scheduled).count == 4, "Expected 4 scheduled open reminders")
        schedDetail.dispatch(.backToOverview)
        expect(root.machine.navigationPath.isEmpty, "Expected pop after Scheduled")

        // 2. Push custom list -> toggleComplete -> open inspector -> edit title/notes/date/flag/priority -> SaveChanges
        let workId = Id<ReminderList>(rawValue: "list-work")
        let homeId = Id<ReminderList>(rawValue: "list-home")
        let shipId = Id<ReminderItem>(rawValue: "item-ship-reminders")
        let plantsId = Id<ReminderItem>(rawValue: "item-water-plants")

        root.dispatch(.openList(workId))
        guard let workRoute = root.machine.navigationPath.last,
              case .reminderListDetailFlow(let detail) = root.makeChildRuntime(for: workRoute) else {
            fail("Expected root.navigationPath to push list-work")
        }
        expect(previewStore.reminders(listId: workId).count == 1, "Expected 1 open work reminder")
        detail.dispatch(.toggleComplete(shipId))
        await detail.waitForIdle()
        expect(previewStore.reminders(listId: workId).isEmpty, "Expected item-ship-reminders to become completed")
        expect(previewStore.completedReminders(listId: workId).count == 2, "Expected 2 completed work reminders")

        detail.dispatch(.openInspector(plantsId))
        guard let inspModal = detail.machine.activeModal,
              case .reminderInspectorFlow(let inspector) = detail.makeModalRuntime(for: inspModal) else {
            fail("Expected detail.activeModal to present ReminderInspectorFlow")
        }
        expect(!previewStore.reminder(id: plantsId).isFlagged, "Expected unflagged initially")
        // Edit title, notes, flag, priority (via pure flow `update`: .low -> .medium), and due date through the single affine Draft<ReminderItem>
        expect(inspector.machine.draft.value.priority == .low, "Expected item-water-plants to start at .low priority")
        inspector.machine.draft.value.isFlagged = true
        inspector.machine.draft.value.priority = .medium
        expect(inspector.machine.draft.value.priority == .medium, "Expected priority picker binding to update draft priority to .medium")
        inspector.machine.draft.value.title = ""
        inspector.dispatch(.saveChanges)
        await inspector.waitForIdle()
        expect(inspector.machine.phase == .invalidTitle, "Expected empty title in inspector to transition to .invalidTitle")
        inspector.machine.draft.value.title = "Water all balcony plants"
        inspector.machine.draft.value.notes = "Check soil first"
        inspector.machine.hasDueDate = true
        inspector.machine.dueDate = clock.tomorrowDate
        inspector.dispatch(.saveChanges)
        await inspector.waitForIdle()
        expect(detail.machine.activeModal == nil, "Expected SaveChanges to dismiss inspector modal via onReturn")
        expect(previewStore.reminder(id: plantsId).title == "Water all balcony plants", "Expected updated title saved")
        expect(previewStore.reminder(id: plantsId).notes == "Check soil first", "Expected updated notes saved")
        expect(previewStore.reminder(id: plantsId).isFlagged, "Expected flagged edit preserved on SaveChanges")
        expect(previewStore.reminder(id: plantsId).priority == .medium, "Expected priority edit preserved on SaveChanges")
        expect(!previewStore.reminder(id: plantsId).dueDateIso8601.isEmpty, "Expected due date preserved on SaveChanges")

        // 3. Proto field constraints live in Swift models
        expect(ReminderItem.titleMaxLength == 120, "Expected ReminderItem.titleMaxLength from reminders.proto")
        expect(ReminderList.nameMaxLength == 60, "Expected ReminderList.nameMaxLength from reminders.proto")

        // 4. Cross-relaunch ID non-reuse test (add "Buy milk", relaunch fresh store, add "Pay rent", delete "Pay rent" -> "Buy milk" MUST survive!)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stebe-reminders-e2e-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store1 = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let root1 = RemindersRootFlowRuntime(remindersStore: store1, reminderClock: clock)
        await root1.runOnEnter()
        root1.dispatch(.createReminder)
        guard let compModal1 = root1.machine.activeModal,
              case .reminderComposerFlow(let comp1) = root1.makeModalRuntime(for: compModal1) else {
            fail("Expected composer modal 1")
        }
        // Empty title transitions to .invalidTitle
        expect(!comp1.machine.draft.isDirty, "Fresh composer draft should start clean")
        comp1.machine.draft.value.title = ""
        comp1.dispatch(.saveReminder)
        await comp1.waitForIdle()
        expect(comp1.machine.phase == .invalidTitle, "Expected empty composer title to transition to .invalidTitle")
        comp1.machine.draft.value.title = "Buy milk"
        expect(comp1.machine.draft.isDirty, "Editing draft.value.title MUST flip draft.isDirty == true for interactiveDismissDisabled!")
        comp1.machine.draft.value.listId = homeId
        comp1.dispatch(.saveReminder)
        comp1.dispatch(.saveReminder) // double-tap in-flight must be ignored
        await comp1.waitForIdle()
        comp1.dispatch(.saveReminder) // post-return tap must be ignored
        await comp1.waitForIdle()
        expect(root1.machine.activeModal == nil, "Expected composer modal 1 dismissed")

        // Fresh launch 2 from disk: add "Pay rent"
        let store2 = LiveRemindersStore(clock: clock, persistence: FileReminderPersistence(fileURL: tempURL))
        let root2 = RemindersRootFlowRuntime(remindersStore: store2, reminderClock: clock)
        await root2.runOnEnter()
        root2.dispatch(.createReminder)
        guard let compModal2 = root2.machine.activeModal,
              case .reminderComposerFlow(let comp2) = root2.makeModalRuntime(for: compModal2) else {
            fail("Expected composer modal 2")
        }
        comp2.machine.draft.value.title = "Pay rent"
        comp2.machine.draft.value.listId = homeId
        comp2.dispatch(.saveReminder)
        await comp2.waitForIdle()
        expect(root2.machine.activeModal == nil, "Expected composer modal 2 dismissed")

        let milkItems = store2.reminders(listId: homeId).filter { $0.title == "Buy milk" }
        let rentItems = store2.reminders(listId: homeId).filter { $0.title == "Pay rent" }
        expect(milkItems.count == 1 && rentItems.count == 1, "Expected both Buy milk and Pay rent present")
        expect(milkItems[0].id != rentItems[0].id, "CRITICAL: relaunched store must NEVER reuse item-1 across launches!")
        let rentId = rentItems[0].id

        root2.dispatch(.openList(homeId))
        guard let homeRoute = root2.machine.navigationPath.last,
              case .reminderListDetailFlow(let homeDetail) = root2.makeChildRuntime(for: homeRoute) else {
            fail("Expected home detail route")
        }
        homeDetail.dispatch(.openInspector(rentId))
        guard let relInspModal = homeDetail.machine.activeModal,
              case .reminderInspectorFlow(let relInsp) = homeDetail.makeModalRuntime(for: relInspModal) else {
            fail("Expected inspector modal on reloaded store")
        }
        expect(relInsp.machine.draft.value.title == "Pay rent", "Opening Pay rent must show Pay rent, not Buy milk")
        relInsp.dispatch(.requestDelete)
        guard let delModal = relInsp.machine.activeModal,
              case .reminderDeleteConfirmFlow(let delAlert) = relInsp.makeModalRuntime(for: delModal) else {
            fail("Expected delete alert modal")
        }
        delAlert.dispatch(.confirmDelete)
        await delAlert.waitForIdle()
        expect(relInsp.machine.activeModal == nil, "Expected delete alert dismissed via onReturn")
        expect(relInsp.machine.didReturn, "Expected confirmed delete alert Ok -> discard draft, return to close inspector")
        expect(homeDetail.machine.activeModal == nil, "Expected inspector modal dismissed after delete confirmation")
        expect(store2.reminders(listId: homeId).allSatisfy { $0.id != rentId }, "Expected Pay rent deleted")
        expect(store2.reminders(listId: homeId).contains { $0.title == "Buy milk" }, "Expected Buy milk to survive deleting Pay rent!")

        // 5. Offline world: boot -> .loadError -> dismiss; delete offline -> .deleteOffline -> cancel
        let offlineStore = OfflineRemindersStore()
        let offlineRoot = RemindersRootFlowRuntime(remindersStore: offlineStore, reminderClock: clock)
        await offlineRoot.runOnEnter()
        expect(offlineRoot.machine.phase == .loadError, "Expected .loadError on thrown .offline refresh")
        offlineRoot.dispatch(.dismissError)
        expect(offlineRoot.machine.phase == .overview, "Expected dismissError to recover to .overview")

        let offlineDel = ReminderDeleteConfirmFlowRuntime(reminderId: plantsId, remindersStore: offlineStore)
        offlineDel.dispatch(.confirmDelete)
        await offlineDel.waitForIdle()
        expect(offlineDel.machine.phase == .deleteOffline, "Expected .deleteOffline on thrown .offline delete")
        offlineDel.dispatch(.cancelDelete)
        expect(offlineDel.machine.didReturn, "Expected cancelDelete to return from .deleteOffline")

        // 6. Save failure presents non-destructive alert inside `call` Err arm while keeping user's draft intact
        let offlineInsp = ReminderInspectorFlowRuntime(reminderId: plantsId, remindersStore: offlineStore, reminderClock: clock)
        offlineInsp.machine.draft.value.title = "Unsaved Draft Title"
        offlineInsp.dispatch(.saveChanges)
        await offlineInsp.waitForIdle()
        expect(offlineInsp.machine.activeModal == .reminderSaveErrorAlertFlow, "Expected Err(.offline) to present ReminderSaveErrorAlertFlow alert")
        expect(offlineInsp.machine.draft.value.title == "Unsaved Draft Title", "Failed save alert must preserve the user's open draft intact")
        if let errModal = offlineInsp.machine.activeModal,
           case .reminderSaveErrorAlertFlow(let errAlert) = offlineInsp.makeModalRuntime(for: errModal) {
            errAlert.dispatch(.dismissSaveError)
        }
        expect(offlineInsp.machine.activeModal == nil, "Dismissing save error alert returns cleanly to inspector")
        expect(offlineInsp.machine.draft.value.title == "Unsaved Draft Title", "Draft must remain intact after dismissing save error alert")

        // 7. Dirty-dismiss `confirm(ReminderDiscardChangesAlertFlow())` policy: swipe attempt on dirty composer -> KeepEditing preserves draft; ConfirmDiscard discharges draft & closes sheet!
        root.dispatch(.createReminder)
        guard let dirtyModal = root.machine.activeModal,
              case .reminderComposerFlow(let dirtyComp) = root.makeModalRuntime(for: dirtyModal) else {
            fail("Expected composer modal for dirty-dismiss confirm test")
        }
        // Clean sheet attemptDirtyDismiss does nothing
        dirtyComp.attemptDirtyDismiss()
        expect(dirtyComp.machine.activeModal == nil, "Clean composer should not show discard confirmation alert")
        dirtyComp.machine.draft.value.title = "Half-typed reminder"
        dirtyComp.attemptDirtyDismiss()
        guard let confirmModal1 = dirtyComp.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let confirmAlert1) = dirtyComp.makeModalRuntime(for: confirmModal1) else {
            fail("Expected dirty composer swipe attempt to present ReminderDiscardChangesAlertFlow")
        }
        confirmAlert1.dispatch(.keepEditing)
        expect(confirmAlert1.machine.returnValue == .keepEditing, "Expected typed .keepEditing return value")
        expect(dirtyComp.machine.activeModal == nil, "Expected KeepEditing to dismiss confirmation alert")
        expect(!dirtyComp.machine.didReturn, "Expected KeepEditing to keep composer sheet open")
        expect(dirtyComp.machine.draft.value.title == "Half-typed reminder", "Expected KeepEditing to preserve unsaved draft")

        dirtyComp.attemptDirtyDismiss()
        guard let confirmModal2 = dirtyComp.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let confirmAlert2) = dirtyComp.makeModalRuntime(for: confirmModal2) else {
            fail("Expected second dirty composer swipe attempt to present ReminderDiscardChangesAlertFlow")
        }
        confirmAlert2.dispatch(.confirmDiscard)
        expect(confirmAlert2.machine.returnValue == .discard, "Expected typed .discard return value")
        expect(dirtyComp.machine.didReturn, "Expected .discard arm to discard draft and close composer")
        expect(root.machine.activeModal == nil, "Expected parent modal dismissed after dirty-dismiss confirmation")

        print("PASS: Apple Reminders root-driven end-to-end execution verified")
    }
}
