import Foundation

@MainActor
private final class GatedReminderPersistence: ReminderPersistence {
    private var catalog: RemindersCatalog
    private var nextSaveGated: Bool = false
    private var gateContinuation: CheckedContinuation<Void, Never>? = nil

    init(catalog: RemindersCatalog) { self.catalog = catalog }

    func loadCatalog() -> RemindersCatalog { catalog }

    func armNextSaveGate() { nextSaveGated = true }

    func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
        if nextSaveGated {
            nextSaveGated = false
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                gateContinuation = continuation
            }
        }
        self.catalog = catalog
    }

    func waitForSaveGate() async {
        var spins = 0
        while gateContinuation == nil && spins < 10_000 {
            await Task.yield()
            spins += 1
        }
        if gateContinuation == nil {
            RemindersEndToEndRunner.fail("Timed out waiting for gated save to begin")
        }
    }

    func releaseSaveGate() {
        let continuation = gateContinuation
        gateContinuation = nil
        continuation?.resume()
    }
}

@MainActor
private final class GatedSearchDelivery {
    private var calls: Int = 0
    private var gateContinuation: CheckedContinuation<Void, Never>? = nil
    private(set) var firstResumed: Bool = false

    func pauseFirstCall() async {
        calls += 1
        if calls == 1 {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                gateContinuation = continuation
            }
            firstResumed = true
        }
    }

    func waitForFirstPause() async {
        var spins = 0
        while gateContinuation == nil && spins < 10_000 {
            await Task.yield()
            spins += 1
        }
        if gateContinuation == nil {
            RemindersEndToEndRunner.fail("Timed out waiting for first search hook to pause")
        }
    }

    func releaseFirstCall() {
        let continuation = gateContinuation
        gateContinuation = nil
        continuation?.resume()
    }

    func waitForFirstResume() async {
        var spins = 0
        while !firstResumed && spins < 10_000 {
            await Task.yield()
            spins += 1
        }
        if !firstResumed {
            RemindersEndToEndRunner.fail("Timed out waiting for first search hook to resume")
        }
    }
}

/// Root-driven end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// Apple Reminders SwiftUI/Machine/Runtime/ProtoModels/SampleData files and RemindersStore.swift.
/// Proves explicit `saving`/`deleting` states (zero hidden busy flag), strict FIFO `catalogQueue`
/// execution under real async suspension (surviving navigation), queue pause + `retry`/`discard`,
/// replaceable `searchResults` query slot superseding without touching writes, cross-relaunch ID safety,
/// and dirty-dismiss confirmation.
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

        // 2. Push custom list -> enqueued toggleComplete -> open inspector -> edit title/notes/date/flag/priority -> explicit .saving -> SaveChanges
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
        await previewStore.catalogQueue.waitUntilIdle()
        expect(previewStore.reminders(listId: workId).isEmpty, "Expected item-ship-reminders to become completed via catalogQueue")
        expect(previewStore.completedReminders(listId: workId).count == 2, "Expected 2 completed work reminders")

        detail.dispatch(.openInspector(plantsId))
        guard let inspModal = detail.machine.activeModal,
              case .reminderInspectorFlow(let inspector) = detail.makeModalRuntime(for: inspModal) else {
            fail("Expected detail.activeModal to present ReminderInspectorFlow")
        }
        expect(!previewStore.reminder(id: plantsId).isFlagged, "Expected unflagged initially")
        expect(inspector.machine.draft.value.priority == .low, "Expected item-water-plants to start at .low priority")
        inspector.machine.draft.value.isFlagged = true
        inspector.machine.draft.value.priority = .medium
        inspector.machine.draft.value.title = ""
        inspector.dispatch(.saveChanges)
        expect(inspector.machine.phase == .saving, "Expected SaveChanges to enter explicit .saving state synchronously")
        await inspector.waitForIdle()
        expect(inspector.machine.phase == .invalidTitle, "Expected empty title in inspector to transition to .invalidTitle")
        inspector.machine.draft.value.title = "Water all balcony plants"
        inspector.machine.draft.value.notes = "Check soil first"
        inspector.machine.hasDueDate = true
        inspector.machine.dueDate = clock.tomorrowDate
        inspector.dispatch(.saveChanges)
        expect(inspector.machine.phase == .saving, "Expected second SaveChanges to enter .saving")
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

        // 4. Cross-relaunch ID non-reuse test + double-tap Save blocked by explicit `.saving` state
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
        expect(!comp1.machine.draft.isDirty, "Fresh composer draft should start clean")
        comp1.machine.draft.value.title = ""
        comp1.dispatch(.saveReminder)
        await comp1.waitForIdle()
        expect(comp1.machine.phase == .invalidTitle, "Expected empty composer title to transition to .invalidTitle")
        comp1.machine.draft.value.title = "Buy milk"
        expect(comp1.machine.draft.isDirty, "Editing draft.value.title MUST flip draft.isDirty == true")
        comp1.machine.draft.value.listId = homeId
        comp1.dispatch(.saveReminder)
        expect(comp1.machine.phase == .saving, "Expected SaveReminder to move synchronously into explicit .saving")
        comp1.dispatch(.saveReminder) // ignored because .saving handles no SaveReminder event!
        await comp1.waitForIdle()
        comp1.dispatch(.saveReminder)
        await comp1.waitForIdle()
        expect(root1.machine.activeModal == nil, "Expected composer modal 1 dismissed")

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
        expect(relInsp.machine.activeModal == nil, "Expected delete alert dismissed")
        expect(relInsp.machine.phase == .deleting, "Expected .confirmDelete to move inspector into explicit .deleting state")
        await relInsp.waitForIdle()
        expect(relInsp.machine.didReturn, "Expected deleting Ok -> discard draft, return to close inspector")
        expect(homeDetail.machine.activeModal == nil, "Expected inspector modal dismissed after delete")
        expect(store2.reminders(listId: homeId).allSatisfy { $0.id != rentId }, "Expected Pay rent deleted")
        expect(store2.reminders(listId: homeId).contains { $0.title == "Buy milk" }, "Expected Buy milk to survive deleting Pay rent!")

        // 5. Offline world: boot -> .loadError -> dismiss; inspector save -> .saveFailed preserving draft; delete -> .deleteOffline -> cancel!
        let offlineStore = OfflineRemindersStore()
        let offlineRoot = RemindersRootFlowRuntime(remindersStore: offlineStore, reminderClock: clock)
        await offlineRoot.runOnEnter()
        expect(offlineRoot.machine.phase == .loadError, "Expected .loadError on thrown .offline refresh")
        offlineRoot.dispatch(.dismissError)
        await offlineRoot.waitForIdle()
        expect(offlineRoot.machine.phase == .overview, "Expected dismissError to stay in .overview even after waitForIdle (no bounce-back!)")
        // Fallible readonly query searchResults reports typed .offline failure on offlineStore
        offlineRoot.machine.searchQuery = "review"
        offlineRoot.dispatch(.searchReminders)
        await offlineStore.searchResults.waitUntilSettled()
        expect(offlineStore.searchResults.failure == .offline, "Expected fallible readonly query searchResults to record typed .offline failure")

        let offlineInsp = ReminderInspectorFlowRuntime(reminderId: plantsId, remindersStore: offlineStore, reminderClock: clock)
        offlineInsp.machine.draft.value.title = "Unsaved Draft Title"
        offlineInsp.dispatch(.saveChanges)
        await offlineInsp.waitForIdle()
        expect(offlineInsp.machine.phase == .saveFailed, "Expected Err(.offline) to transition to .saveFailed")
        expect(offlineInsp.machine.draft.value.title == "Unsaved Draft Title", "Failed save must preserve user's open draft intact")
        offlineInsp.dispatch(.requestDelete)
        guard let offDelModal = offlineInsp.machine.activeModal,
              case .reminderDeleteConfirmFlow(let offDelAlert) = offlineInsp.makeModalRuntime(for: offDelModal) else {
            fail("Expected delete alert from .saveFailed")
        }
        offDelAlert.dispatch(.confirmDelete)
        await offlineInsp.waitForIdle()
        expect(offlineInsp.machine.phase == .deleteOffline, "Expected .deleteOffline on thrown .offline delete")
        offlineInsp.dispatch(.cancelDelete)
        expect(offlineInsp.machine.phase == .inspecting, "Expected cancelDelete to return to .inspecting")
        expect(offlineInsp.machine.draft.value.title == "Unsaved Draft Title", "Draft must remain intact after cancelDelete")

        // 6. Dirty-dismiss `confirm(ReminderDiscardChangesAlertFlow())` policy
        root.dispatch(.createReminder)
        guard let dirtyModal = root.machine.activeModal,
              case .reminderComposerFlow(let dirtyComp) = root.makeModalRuntime(for: dirtyModal) else {
            fail("Expected composer modal for dirty-dismiss confirm test")
        }
        dirtyComp.attemptDirtyDismiss()
        expect(dirtyComp.machine.activeModal == nil, "Clean composer should not show discard confirmation alert")
        dirtyComp.machine.draft.value.title = "Half-typed reminder"
        dirtyComp.attemptDirtyDismiss()
        guard let confirmModal1 = dirtyComp.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let confirmAlert1) = dirtyComp.makeModalRuntime(for: confirmModal1) else {
            fail("Expected dirty composer swipe attempt to present ReminderDiscardChangesAlertFlow")
        }
        confirmAlert1.dispatch(.keepEditing)
        expect(dirtyComp.machine.activeModal == nil && !dirtyComp.machine.didReturn, "KeepEditing keeps composer open")
        dirtyComp.attemptDirtyDismiss()
        guard let confirmModal2 = dirtyComp.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let confirmAlert2) = dirtyComp.makeModalRuntime(for: confirmModal2) else {
            fail("Expected second dirty composer swipe attempt")
        }
        confirmAlert2.dispatch(.confirmDiscard)
        expect(dirtyComp.machine.didReturn && root.machine.activeModal == nil, "ConfirmDiscard discharges draft and closes sheet")

        // 7. REAL CONCURRENCY PROOF: Suspending persistence proves strict FIFO ordering across navigation,
        //    queue pause + retry/discard, AND out-of-order search query superseding isolated from writes!
        @MainActor
        final class SuspendingReminderPersistence: ReminderPersistence {
            private var catalog: RemindersCatalog
            public var saveLog: [String] = []
            public var failNextSaveCount: Int = 0
            public var delayNs: UInt64 = 30_000_000

            init(catalog: RemindersCatalog) { self.catalog = catalog }
            func loadCatalog() -> RemindersCatalog { catalog }

            func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
                let completedIds = catalog.items.filter { $0.isCompleted }.map { $0.id.rawValue }.sorted().joined(separator: ",")
                saveLog.append("start:\(completedIds)")
                if delayNs > 0 {
                    try? await Task.sleep(nanoseconds: delayNs)
                }
                if failNextSaveCount > 0 {
                    failNextSaveCount -= 1
                    saveLog.append("fail:\(completedIds)")
                    throw .syncConflict
                }
                self.catalog = catalog
                saveLog.append("done:\(completedIds)")
            }
        }

        let slowPersistence = SuspendingReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let concurrentStore = LiveRemindersStore(clock: clock, persistence: slowPersistence, isOffline: false)
        let cRoot = RemindersRootFlowRuntime(remindersStore: concurrentStore, reminderClock: clock)
        await cRoot.runOnEnter()

        // 7a. Rapid consecutive ToggleComplete(A) + ToggleComplete(B) + immediate BackToOverview pop!
        let itemA = Id<ReminderItem>(rawValue: "item-water-plants")
        let itemB = Id<ReminderItem>(rawValue: "item-book-dentist")
        cRoot.dispatch(.openList(homeId))
        guard let cHomeRoute = cRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let cHomeDetail) = cRoot.makeChildRuntime(for: cHomeRoute) else {
            fail("Expected home detail for concurrency test")
        }
        cHomeDetail.dispatch(.toggleComplete(itemA))
        cHomeDetail.dispatch(.toggleComplete(itemB))
        // Immediately navigate away while both writes are still suspended!
        cHomeDetail.dispatch(.backToOverview)
        expect(cRoot.machine.navigationPath.isEmpty, "BackToOverview pops immediately while catalogQueue finishes in background")
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(concurrentStore.reminder(id: itemA).isCompleted, "Item A toggle MUST survive navigation and not be clobbered")
        expect(concurrentStore.reminder(id: itemB).isCompleted, "Item B toggle MUST survive navigation and not be clobbered")
        expect(slowPersistence.saveLog.count == 4, "Expected 2 strictly serialized save calls (start/done x 2), got \(slowPersistence.saveLog)")
        expect(slowPersistence.saveLog[0].hasPrefix("start:") && slowPersistence.saveLog[1].hasPrefix("done:") && slowPersistence.saveLog[2].hasPrefix("start:") && slowPersistence.saveLog[3].hasPrefix("done:"),
               "CRITICAL: serial catalog queue MUST NOT overlap saves across awaits! Log: \(slowPersistence.saveLog)")

        // 7b. Queue pause on failure -> holds subsequent write -> RetryQueue completes both in FIFO order!
        slowPersistence.failNextSaveCount = 1
        cRoot.dispatch(.openList(workId))
        guard let cWorkRoute = cRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let cWorkDetail) = cRoot.makeChildRuntime(for: cWorkRoute) else {
            fail("Expected work detail for queue pause test")
        }
        let todayItem = Id<ReminderItem>(rawValue: "item-review-compiler")
        cWorkDetail.dispatch(.toggleComplete(shipId))
        cWorkDetail.dispatch(.toggleComplete(todayItem))
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(concurrentStore.catalogQueue.hasFailure, "Failed enqueued write MUST pause catalogQueue with hasFailure == true")
        expect(concurrentStore.catalogQueue.failedError != nil, "Paused queue must preserve typed failedError")
        expect(!concurrentStore.reminder(id: shipId).isCompleted, "Failed write must not mark shipId completed")
        expect(!concurrentStore.reminder(id: todayItem).isCompleted, "Subsequent queued write MUST wait behind paused failure")
        // Retry via root's explicit RetryQueue event -> completes both!
        cRoot.dispatch(.retryQueue)
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(!concurrentStore.catalogQueue.hasFailure, "RetryQueue must clear hasFailure once succeeded")
        expect(concurrentStore.reminder(id: shipId).isCompleted, "RetryQueue must complete paused head write")
        expect(concurrentStore.reminder(id: todayItem).isCompleted, "RetryQueue must drain waiting write after head succeeds")

        // 7b2. Queue deadlock prevention proof: fail toggle -> navigate back -> tap Refresh (enters .refreshing) ->
        //      dispatch DiscardQueue WHILE in .refreshing -> unblocks queue and finishes .refreshing -> .overview!
        slowPersistence.failNextSaveCount = 1
        cWorkDetail.dispatch(.toggleComplete(shipId))
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(concurrentStore.catalogQueue.hasFailure, "Expected paused queue before RefreshReminders")
        cWorkDetail.dispatch(.backToOverview)
        cRoot.dispatch(.refreshReminders)
        expect(cRoot.machine.phase == .refreshing, "Expected RefreshReminders to enter .refreshing")
        cRoot.dispatch(.discardQueue)
        await cRoot.waitForIdle()
        expect(!concurrentStore.catalogQueue.hasFailure, "DiscardQueue inside .refreshing must unpause catalogQueue")
        expect(cRoot.machine.phase == .overview, "Expected .refreshing to unblock and finish in .overview after DiscardQueue")

        // 7b3. Dirty-dismiss blocked while saving proof: delay write -> submit new reminder -> attemptDirtyDismiss during .saving -> blocked!
        cRoot.dispatch(.createReminder)
        guard let savingModal = cRoot.machine.activeModal,
              case .reminderComposerFlow(let savingComp) = cRoot.makeModalRuntime(for: savingModal) else {
            fail("Expected composer modal for in-flight dirty-dismiss proof")
        }
        savingComp.machine.draft.value.title = "In-flight save must not be discardable"
        savingComp.dispatch(.saveReminder)
        expect(savingComp.machine.phase == .saving, "Expected .saving phase")
        savingComp.attemptDirtyDismiss()
        expect(savingComp.machine.activeModal == nil, "CRITICAL: attemptDirtyDismiss MUST NOT open discard alert while .saving commit is in flight!")
        await savingComp.waitForIdle()
        expect(cRoot.machine.activeModal == nil, "Expected in-flight save to finish cleanly and close composer")

        // 7c. Queue pause + DiscardQueue drops failed head and resumes later queued write!
        cRoot.dispatch(.openList(workId))
        guard let cWorkRoute2 = cRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let cWorkDetail2) = cRoot.makeChildRuntime(for: cWorkRoute2) else {
            fail("Expected work detail for discardQueue test")
        }
        slowPersistence.failNextSaveCount = 1
        cWorkDetail2.dispatch(.toggleComplete(shipId))     // fails (would un-complete shipId)
        cWorkDetail2.dispatch(.toggleComplete(todayItem))  // waits (un-completes todayItem)
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(concurrentStore.catalogQueue.hasFailure, "Expected queue paused before DiscardQueue")
        cRoot.dispatch(.discardQueue)
        await concurrentStore.catalogQueue.waitUntilIdle()
        expect(!concurrentStore.catalogQueue.hasFailure, "DiscardQueue must clear paused failure")
        expect(concurrentStore.reminder(id: shipId).isCompleted, "Discarded head write must NOT apply")
        expect(!concurrentStore.reminder(id: todayItem).isCompleted, "Queued write behind discarded head MUST resume and apply")

        // 7d. Replaceable `readonly query searchResults`: slow earlier query MUST NOT overwrite fast newer query,
        //     and NEVER cancels or blocks writes on `catalogQueue`!
        concurrentStore.searchDelayHook = { q in
            if q == "slow" {
                try? await Task.sleep(nanoseconds: 80_000_000)
            } else {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        // Reset item-review-compiler open (already open from 7c) and search "slow" vs "compiler"
        cRoot.machine.searchQuery = "slow"
        cRoot.dispatch(.searchReminders)
        cRoot.machine.searchQuery = "compiler"
        cRoot.dispatch(.searchReminders)
        await concurrentStore.searchResults.waitUntilSettled()
        // Wait past slow query's sleep window too so stale completion cannot race back in
        try? await Task.sleep(nanoseconds: 100_000_000)
        expect(concurrentStore.searchResults.value.count == 1 && concurrentStore.searchResults.value[0].id == todayItem,
               "Newer fast search MUST win over slower earlier search, got \(concurrentStore.searchResults.value.map(\.title))")

        // 7e. Failed search MUST clear stale previous search results and record typed failure!
        concurrentStore.searchDelayHook = nil
        concurrentStore.isOffline = true
        cRoot.machine.searchQuery = "plants"
        cRoot.dispatch(.searchReminders)
        await concurrentStore.searchResults.waitUntilSettled()
        expect(concurrentStore.searchResults.failure == .offline, "Expected failing search to record .offline failure")
        expect(concurrentStore.searchResults.value.isEmpty, "Failed search MUST NOT leave stale results from an earlier query")

        // 8. Late edits after Save must not alter the frozen submission snapshot.
        let lateComposerPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let lateComposerStore = LiveRemindersStore(clock: clock, persistence: lateComposerPersist)
        let lateComposerRoot = RemindersRootFlowRuntime(remindersStore: lateComposerStore, reminderClock: clock)
        await lateComposerRoot.runOnEnter()
        lateComposerRoot.dispatch(.createReminder)
        guard let lateComposerModal = lateComposerRoot.machine.activeModal,
              case .reminderComposerFlow(let lateComposer) = lateComposerRoot.makeModalRuntime(for: lateComposerModal) else {
            fail("Expected composer modal for late-edit submit snapshot test")
        }
        lateComposer.machine.draft.value.title = "Submitted Reminder"
        lateComposer.machine.draft.value.listId = homeId
        lateComposer.dispatch(.saveReminder)
        lateComposer.machine.draft.value.title = "Late Binding Edit"
        await lateComposer.waitForIdle()
        let lateCreated = lateComposerStore.reminders(listId: homeId)
        expect(lateCreated.contains { $0.title == "Submitted Reminder" },
               "CRITICAL: late edit after Save replaced submitted reminder title")
        expect(!lateCreated.contains { $0.title == "Late Binding Edit" },
               "CRITICAL: late edit after Save was included in submitted write")
        expect(lateComposerRoot.machine.activeModal == nil, "Expected composer modal to close after save")

        // Mid-flight binding writes are also outside the captured submission.
        let lateFlightPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let lateFlightStore = LiveRemindersStore(clock: clock, persistence: lateFlightPersist)
        let lateFlightRoot = RemindersRootFlowRuntime(remindersStore: lateFlightStore, reminderClock: clock)
        await lateFlightRoot.runOnEnter()
        lateFlightRoot.dispatch(.createReminder)
        guard let lateFlightModal = lateFlightRoot.machine.activeModal,
              case .reminderComposerFlow(let lateFlightComposer) = lateFlightRoot.makeModalRuntime(for: lateFlightModal) else {
            fail("Expected composer modal for mid-flight late-edit test")
        }
        lateFlightComposer.machine.draft.value.title = "Submitted In Flight"
        lateFlightComposer.machine.draft.value.listId = homeId
        lateFlightPersist.armNextSaveGate()
        lateFlightComposer.dispatch(.saveReminder)
        await lateFlightPersist.waitForSaveGate()
        lateFlightComposer.machine.draft.value.title = "Mid-flight Edit"
        lateFlightPersist.releaseSaveGate()
        await lateFlightComposer.waitForIdle()
        let lateFlightCreated = lateFlightStore.reminders(listId: homeId)
        expect(lateFlightCreated.contains { $0.title == "Submitted In Flight" },
               "CRITICAL: mid-flight edit changed submitted reminder write")
        expect(!lateFlightCreated.contains { $0.title == "Mid-flight Edit" },
               "CRITICAL: mid-flight edit leaked into persisted reminder")

        // Inspector submit snapshot.
        let lateInspectorPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let lateInspectorStore = LiveRemindersStore(clock: clock, persistence: lateInspectorPersist)
        let lateInspectorRoot = RemindersRootFlowRuntime(remindersStore: lateInspectorStore, reminderClock: clock)
        await lateInspectorRoot.runOnEnter()
        lateInspectorRoot.dispatch(.openList(homeId))
        guard let lateInspectorRoute = lateInspectorRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let lateInspectorDetail) = lateInspectorRoot.makeChildRuntime(for: lateInspectorRoute) else {
            fail("Expected home detail for late-edit inspector test")
        }
        lateInspectorDetail.dispatch(.openInspector(plantsId))
        guard let lateInspectorModal = lateInspectorDetail.machine.activeModal,
              case .reminderInspectorFlow(let lateInspector) = lateInspectorDetail.makeModalRuntime(for: lateInspectorModal) else {
            fail("Expected inspector modal for late-edit test")
        }
        lateInspector.machine.draft.value.title = "Submitted Inspector"
        lateInspector.dispatch(.saveChanges)
        lateInspector.machine.draft.value.title = "Late Inspector Edit"
        await lateInspector.waitForIdle()
        expect(lateInspectorStore.reminder(id: plantsId).title == "Submitted Inspector",
               "CRITICAL: late edit after Save changed inspector persisted title to \(lateInspectorStore.reminder(id: plantsId).title)")

        // Add-list submit snapshot.
        let lateListPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let lateListStore = LiveRemindersStore(clock: clock, persistence: lateListPersist)
        let lateListRoot = RemindersRootFlowRuntime(remindersStore: lateListStore, reminderClock: clock)
        await lateListRoot.runOnEnter()
        lateListRoot.dispatch(.addList)
        guard let lateListModal = lateListRoot.machine.activeModal,
              case .reminderAddListFlow(let lateListFlow) = lateListRoot.makeModalRuntime(for: lateListModal) else {
            fail("Expected add-list modal for late-edit test")
        }
        lateListFlow.machine.listDraft.value.name = "Submitted List"
        lateListFlow.dispatch(.saveList)
        lateListFlow.machine.listDraft.value.name = "Late List Edit"
        await lateListFlow.waitForIdle()
        expect(lateListStore.lists.contains { $0.name == "Submitted List" },
               "CRITICAL: late edit after Save replaced submitted list name")
        expect(!lateListStore.lists.contains { $0.name == "Late List Edit" },
               "CRITICAL: late edit after Save leaked into persisted list")

        // 9. Stale replies after re-entry / different selected item:
        // 9a. Old inspector save reply for item A must not dismiss or alter inspector B.
        let staleInspectorPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let staleInspectorStore = LiveRemindersStore(clock: clock, persistence: staleInspectorPersist)
        let staleInspectorRoot = RemindersRootFlowRuntime(remindersStore: staleInspectorStore, reminderClock: clock)
        await staleInspectorRoot.runOnEnter()
        staleInspectorRoot.dispatch(.openList(homeId))
        guard let staleInspectorRoute = staleInspectorRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let staleInspectorDetail) = staleInspectorRoot.makeChildRuntime(for: staleInspectorRoute) else {
            fail("Expected home detail for stale inspector reply test")
        }
        let dentistId = Id<ReminderItem>(rawValue: "item-book-dentist")
        staleInspectorDetail.dispatch(.openInspector(plantsId))
        guard let staleInspectorModalA = staleInspectorDetail.machine.activeModal,
              case .reminderInspectorFlow(let staleInspectorA) = staleInspectorDetail.makeModalRuntime(for: staleInspectorModalA) else {
            fail("Expected inspector A for stale reply test")
        }
        staleInspectorA.machine.draft.value.title = "Water Submitted"
        staleInspectorPersist.armNextSaveGate()
        staleInspectorA.dispatch(.saveChanges)
        await staleInspectorPersist.waitForSaveGate()
        staleInspectorDetail.dispatch(.openInspector(dentistId))
        guard let staleInspectorModalB = staleInspectorDetail.machine.activeModal,
              case .reminderInspectorFlow(let staleInspectorB) = staleInspectorDetail.makeModalRuntime(for: staleInspectorModalB) else {
            fail("Expected inspector B while inspector A save is outstanding")
        }
        staleInspectorB.machine.draft.value.title = "Dentist Edited Draft"
        staleInspectorPersist.releaseSaveGate()
        await staleInspectorA.waitForIdle()
        expect(staleInspectorDetail.machine.activeModal == .reminderInspectorFlow(reminderId: dentistId),
               "CRITICAL: stale inspector reply for plants dismissed the inspector for dentist")
        expect(staleInspectorB.machine.phase == .inspecting && !staleInspectorB.machine.didReturn,
               "Stale inspector A reply must not change inspector B state")
        expect(staleInspectorB.machine.draft.value.title == "Dentist Edited Draft",
               "Stale inspector A reply must not change inspector B draft")
        expect(staleInspectorStore.reminder(id: plantsId).title == "Water Submitted",
               "Expected inspector A save to persist its own item only")
        expect(staleInspectorStore.reminder(id: dentistId).title == "Book dentist appointment",
               "CRITICAL: stale inspector reply for plants altered dentist")
        expect(staleInspectorRoot.machine.navigationPath.count == 1,
               "Stale inspector reply must not pop list detail route")

        // 9b. Old composer save reply after parent switches to a different modal must not dismiss the newer modal.
        let staleComposerPersist = GatedReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let staleComposerStore = LiveRemindersStore(clock: clock, persistence: staleComposerPersist)
        let staleComposerRoot = RemindersRootFlowRuntime(remindersStore: staleComposerStore, reminderClock: clock)
        await staleComposerRoot.runOnEnter()
        staleComposerRoot.dispatch(.openList(homeId))
        guard let staleComposerRoute = staleComposerRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let staleComposerDetail) = staleComposerRoot.makeChildRuntime(for: staleComposerRoute) else {
            fail("Expected home detail for stale composer reply test")
        }
        staleComposerDetail.dispatch(.createReminder)
        guard let staleComposerModal = staleComposerDetail.machine.activeModal,
              case .reminderComposerFlow(let staleComposerA) = staleComposerDetail.makeModalRuntime(for: staleComposerModal) else {
            fail("Expected composer A for stale composer reply test")
        }
        staleComposerA.machine.draft.value.title = "First Composer"
        staleComposerA.machine.draft.value.listId = homeId
        staleComposerPersist.armNextSaveGate()
        staleComposerA.dispatch(.saveReminder)
        await staleComposerPersist.waitForSaveGate()
        staleComposerDetail.dispatch(.openInspector(dentistId))
        guard let staleComposerInspectorModal = staleComposerDetail.machine.activeModal,
              case .reminderInspectorFlow(let staleComposerInspectorB) = staleComposerDetail.makeModalRuntime(for: staleComposerInspectorModal) else {
            fail("Expected inspector B while composer A save is outstanding")
        }
        staleComposerPersist.releaseSaveGate()
        await staleComposerA.waitForIdle()
        expect(staleComposerDetail.machine.activeModal == .reminderInspectorFlow(reminderId: dentistId),
               "CRITICAL: stale composer save reply dismissed newer inspector modal")
        expect(staleComposerInspectorB.machine.phase == .inspecting && !staleComposerInspectorB.machine.didReturn,
               "Stale composer A reply must not change inspector B state")
        expect(staleComposerInspectorB.machine.draft.value.title == "Book dentist appointment",
               "Stale composer A reply must not change inspector B draft")
        expect(staleComposerStore.reminders(listId: homeId).contains { $0.title == "First Composer" },
               "Expected composer A save to create its own item")

        // 9c. Re-entering the same search query: stale earlier failure must not overwrite newer success.
        let searchPersist = InMemoryReminderPersistence(catalog: StebeSampleData.defaultReminders)
        let searchStore = LiveRemindersStore(clock: clock, persistence: searchPersist)
        let searchRoot = RemindersRootFlowRuntime(remindersStore: searchStore, reminderClock: clock)
        await searchRoot.runOnEnter()
        let searchGate = GatedSearchDelivery()
        searchStore.searchDelayHook = { _ in await searchGate.pauseFirstCall() }
        searchRoot.machine.searchQuery = "plants"
        searchRoot.dispatch(.searchReminders)
        await searchGate.waitForFirstPause()
        searchRoot.dispatch(.searchReminders)
        await searchStore.searchResults.waitUntilSettled()
        expect(searchStore.searchResults.value.contains { $0.id == plantsId },
               "Expected latest search query to return water plants")
        expect(!searchStore.searchResults.hasFailure, "Expected latest search query success")
        searchStore.isOffline = true
        searchGate.releaseFirstCall()
        await searchGate.waitForFirstResume()
        for _ in 0..<5 { await Task.yield() }
        expect(searchStore.searchResults.value.contains { $0.id == plantsId },
               "CRITICAL: stale earlier same-query failure cleared newer search results")
        expect(!searchStore.searchResults.hasFailure,
               "CRITICAL: stale earlier same-query failure overwrote newer success")
        expect(!searchStore.searchResults.isLoading, "Expected search slot idle after stale reply")

        // 10. Nested dismissal: alerts dismiss only their own layer; stale old alert runtimes are inert.
        // 10a. Composer inside list detail with discard confirmation alert.
        let nestedComposerStore = InMemoryRemindersStore(catalog: StebeSampleData.defaultReminders)
        let nestedComposerRoot = RemindersRootFlowRuntime(remindersStore: nestedComposerStore, reminderClock: clock)
        await nestedComposerRoot.runOnEnter()
        nestedComposerRoot.dispatch(.openList(homeId))
        guard let nestedComposerRoute = nestedComposerRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let nestedComposerDetail) = nestedComposerRoot.makeChildRuntime(for: nestedComposerRoute) else {
            fail("Expected home detail for nested composer dismissal test")
        }
        nestedComposerDetail.dispatch(.createReminder)
        guard let nestedComposerSheetModal = nestedComposerDetail.machine.activeModal,
              case .reminderComposerFlow(let nestedComposer) = nestedComposerDetail.makeModalRuntime(for: nestedComposerSheetModal) else {
            fail("Expected composer sheet inside list detail")
        }
        nestedComposer.machine.draft.value.title = "Half-typed reminder"
        nestedComposer.attemptDirtyDismiss()
        guard let nestedDiscardModal1 = nestedComposer.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let nestedDiscardAlert1) = nestedComposer.makeModalRuntime(for: nestedDiscardModal1) else {
            fail("Expected first discard alert inside composer")
        }
        nestedDiscardAlert1.dispatch(.keepEditing)
        expect(nestedComposer.machine.activeModal == nil && !nestedComposer.machine.didReturn,
               "KeepEditing must dismiss only the discard alert")
        expect(nestedComposer.machine.draft.value.title == "Half-typed reminder",
               "KeepEditing must preserve composer draft")
        guard case .reminderComposerFlow(let presentedComposerListId) = nestedComposerDetail.machine.activeModal else {
            fail("KeepEditing must leave composer sheet presented")
        }
        expect(presentedComposerListId == homeId, "Expected composer sheet to remain presented for home list")
        expect(nestedComposerRoot.machine.navigationPath.count == 1,
               "KeepEditing must leave list detail route active")
        nestedComposer.attemptDirtyDismiss()
        guard let nestedDiscardModal2 = nestedComposer.machine.activeModal,
              case .reminderDiscardChangesAlertFlow(let nestedDiscardAlert2) = nestedComposer.makeModalRuntime(for: nestedDiscardModal2) else {
            fail("Expected second discard alert inside composer")
        }
        // Stale event from the returned first alert runtime must not close the re-entered alert.
        nestedDiscardAlert1.dispatch(.confirmDiscard)
        expect(!nestedComposer.machine.didReturn && nestedComposer.machine.activeModal != nil,
               "CRITICAL: stale old discard alert runtime closed re-entered alert")
        nestedDiscardAlert2.dispatch(.confirmDiscard)
        expect(nestedComposer.machine.didReturn, "Expected confirmDiscard to return composer flow")
        expect(nestedComposerDetail.machine.activeModal == nil,
               "Expected confirmDiscard to dismiss only composer sheet")
        expect(nestedComposerDetail.machine.phase == .listDetail && !nestedComposerDetail.machine.didReturn,
               "Expected list detail to remain active after composer discard")
        expect(nestedComposerRoot.machine.navigationPath.count == 1,
               "CRITICAL: composer discard popped the list detail route")

        // System dismissal of the inner discard alert also leaves the outer composer open.
        nestedComposerDetail.dispatch(.createReminder)
        guard let nestedComposerSheetModal2 = nestedComposerDetail.machine.activeModal,
              case .reminderComposerFlow(let nestedComposer2) = nestedComposerDetail.makeModalRuntime(for: nestedComposerSheetModal2) else {
            fail("Expected second composer sheet for nested system dismissal test")
        }
        nestedComposer2.machine.draft.value.title = "Another draft"
        nestedComposer2.attemptDirtyDismiss()
        nestedComposer2.handleAlertSystemDismiss_ReminderDiscardChangesAlertFlow()
        expect(nestedComposer2.machine.activeModal == nil && !nestedComposer2.machine.didReturn,
               "System alert dismissal must not close dirty composer")
        expect(nestedComposer2.machine.draft.value.title == "Another draft",
               "System alert dismissal must preserve draft")
        guard case .reminderComposerFlow(let presentedComposerListId2) = nestedComposerDetail.machine.activeModal else {
            fail("System alert dismissal must leave composer sheet presented")
        }
        expect(presentedComposerListId2 == homeId, "Expected composer sheet to remain presented for home list")
        nestedComposer2.dispatch(.cancelComposer)
        expect(nestedComposerDetail.machine.activeModal == nil,
               "CancelComposer closes its own sheet")

        // 10b. Inspector inside list detail with delete confirmation alert.
        let nestedInspectorStore = InMemoryRemindersStore(catalog: StebeSampleData.defaultReminders)
        let nestedInspectorRoot = RemindersRootFlowRuntime(remindersStore: nestedInspectorStore, reminderClock: clock)
        await nestedInspectorRoot.runOnEnter()
        nestedInspectorRoot.dispatch(.openList(homeId))
        guard let nestedInspectorRoute = nestedInspectorRoot.machine.navigationPath.last,
              case .reminderListDetailFlow(let nestedInspectorDetail) = nestedInspectorRoot.makeChildRuntime(for: nestedInspectorRoute) else {
            fail("Expected home detail for nested inspector dismissal test")
        }
        nestedInspectorDetail.dispatch(.openInspector(plantsId))
        guard let nestedInspectorSheetModal = nestedInspectorDetail.machine.activeModal,
              case .reminderInspectorFlow(let nestedInspector) = nestedInspectorDetail.makeModalRuntime(for: nestedInspectorSheetModal) else {
            fail("Expected inspector sheet inside list detail")
        }
        nestedInspector.machine.draft.value.title = "Edited Draft"
        nestedInspector.dispatch(.requestDelete)
        guard let nestedDeleteModal1 = nestedInspector.machine.activeModal,
              case .reminderDeleteConfirmFlow(let nestedDeleteAlert1) = nestedInspector.makeModalRuntime(for: nestedDeleteModal1) else {
            fail("Expected first delete confirm alert inside inspector")
        }
        nestedDeleteAlert1.dispatch(.cancelDelete)
        expect(nestedInspector.machine.activeModal == nil && nestedInspector.machine.phase == .inspecting,
               "CancelDelete must dismiss only delete alert and keep inspector inspecting")
        expect(nestedInspector.machine.draft.value.title == "Edited Draft",
               "CancelDelete must preserve inspector draft")
        expect(nestedInspectorDetail.machine.activeModal == .reminderInspectorFlow(reminderId: plantsId),
               "CancelDelete must leave inspector sheet presented")
        expect(nestedInspectorRoot.machine.navigationPath.count == 1,
               "CancelDelete must leave list detail route active")
        expect(nestedInspectorStore.reminder(id: plantsId).title == "Water the plants",
               "CancelDelete must not change store")
        nestedInspector.dispatch(.requestDelete)
        guard let nestedDeleteModal2 = nestedInspector.machine.activeModal,
              case .reminderDeleteConfirmFlow(let nestedDeleteAlert2) = nestedInspector.makeModalRuntime(for: nestedDeleteModal2) else {
            fail("Expected second delete confirm alert inside inspector")
        }
        nestedDeleteAlert1.dispatch(.confirmDelete)
        expect(nestedInspector.machine.phase == .inspecting && nestedInspector.machine.activeModal != nil,
               "CRITICAL: stale old delete alert runtime affected re-entered alert")
        nestedDeleteAlert2.dispatch(.confirmDelete)
        await nestedInspector.waitForIdle()
        expect(nestedInspector.machine.didReturn, "Expected confirmed delete to return inspector flow")
        expect(nestedInspectorDetail.machine.activeModal == nil,
               "Expected confirmed delete to dismiss only inspector sheet")
        expect(nestedInspectorDetail.machine.phase == .listDetail && !nestedInspectorDetail.machine.didReturn,
               "Confirmed delete must leave list detail active")
        expect(nestedInspectorRoot.machine.navigationPath.count == 1,
               "CRITICAL: confirmed delete popped the list detail route")
        expect(nestedInspectorStore.reminders(listId: homeId).allSatisfy { $0.id != plantsId },
               "Expected deleted item removed from store")
        expect(nestedInspectorStore.reminder(id: dentistId).title == "Book dentist appointment",
               "Deleting one item must not alter the other item")

        print("PASS: Apple Reminders root-driven end-to-end + serial FIFO queue + query superseding verified")
    }
}
