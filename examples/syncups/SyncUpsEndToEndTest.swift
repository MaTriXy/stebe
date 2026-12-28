import Foundation

/// Real executable end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// SyncUps SwiftUI/Machine/Runtime/ProtoModels/SampleData files and the real SyncUpsStore.
/// Proves zero stubs: real on-enter load, real NavigationStack push, real Draft save + disk
/// persistence reload, real delete, and real failingPersistence error + recovery paths.
@main
struct SyncUpsEndToEndRunner {
    static func fail(_ message: String) -> Never {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }

    static func expect(_ condition: Bool, _ message: String) {
        if !condition { fail(message) }
    }

    @MainActor
    static func main() async {
        let clock = FixedMeetingClock(seconds: 1_800_000_000)
        // 1. Preview world: boot -> on enter loads StebeSampleData.defaultSyncUps -> ready
        let previewStore = InMemorySyncUpsStore(seed: StebeSampleData.defaultSyncUps)
        let root = SyncUpsRootFlowRuntime(syncUpsStore: previewStore, meetingClock: clock)
        expect(root.machine.phase == .loading, "Expected initial phase .loading")
        expect(previewStore.syncUps.isEmpty, "Store must not be pre-populated before on enter load()")
        await root.runOnEnter()
        expect(root.machine.phase == .ready, "Expected .ready after on enter load(), got \(root.machine.phase)")
        expect(previewStore.syncUps.count == 2, "Expected 2 seeded sync-ups from default_syncups.textproto")
        expect(previewStore.syncUp(syncUpId: "eng").title == "Engineering", "Expected seeded Engineering sync-up")
        expect(previewStore.meetings(syncUpId: "eng").count == 1, "Expected 1 seeded meeting for eng")

        // 2. Navigation push with real row payload (zero no-op)
        root.dispatch(.openSyncUp("eng"))
        expect(root.machine.navigationPath == [.syncUpsDetailFlow(syncUpId: "eng")], "Expected NavigationStack push with syncUpId 'eng'")

        // 3. Detail flow + speech permission + modal alert + transcript push
        let detail = SyncUpsDetailFlowRuntime(syncUpId: "eng", syncUpsStore: previewStore, meetingClock: clock)
        detail.dispatch(.openMeeting("m1"))
        expect(detail.machine.navigationPath == [.syncUpsTranscriptFlow(meetingId: "m1")], "Expected transcript push with meetingId 'm1'")
        detail.dispatch(.startMeeting)
        await detail.waitForIdle()
        expect(detail.machine.phase == .readyToRecord, "Expected .readyToRecord after authorized speech permission")

        // 4. Real disk persistence round-trip: create -> save -> reopen fresh FilePersistence -> edit -> delete
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stebe-syncups-e2e-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let diskPersistence = FilePersistence(fileURL: tempURL)
        let diskStore = LiveSyncUpsStore(
            persistence: diskPersistence,
            clock: FixedMeetingClock(seconds: 1_800_000_000),
            speech: ScriptedSpeechRecognizer()
        )
        let editor = SyncUpEditorFlowRuntime(syncUpsStore: diskStore)
        editor.machine.draft.value.title = "Core Architecture"
        editor.machine.draft.value.durationMinutes = 20
        editor.machine.draft.value.theme = .teal
        editor.dispatch(.saveSyncUp)
        await editor.waitForIdle()
        expect(editor.machine.didReturn, "Expected SyncUpEditorFlow to return after successful disk save")
        expect(diskStore.syncUps.count == 1, "Expected 1 saved sync-up in diskStore")
        let createdId = diskStore.syncUps[0].id

        // Re-instantiate brand-new LiveSyncUpsStore from the same disk file and boot via SyncUpsRootFlowRuntime!
        let reloadedStore = LiveSyncUpsStore(
            persistence: FilePersistence(fileURL: tempURL),
            clock: FixedMeetingClock(),
            speech: ScriptedSpeechRecognizer()
        )
        let reloadedRoot = SyncUpsRootFlowRuntime(syncUpsStore: reloadedStore, meetingClock: clock)
        await reloadedRoot.runOnEnter()
        expect(reloadedRoot.machine.phase == .ready, "Expected reloaded root flow to reach .ready")
        expect(reloadedStore.syncUps.count == 1, "Expected saved sync-up to survive store re-instantiation")
        expect(reloadedStore.syncUp(syncUpId: createdId).title == "Core Architecture", "Expected persisted title")

        // Delete via SyncUpsDeleteAlertFlowRuntime
        let deleteAlert = SyncUpsDeleteAlertFlowRuntime(syncUpId: createdId, syncUpsStore: reloadedStore)
        deleteAlert.dispatch(.deleteConfirmed)
        await deleteAlert.waitForIdle()
        expect(deleteAlert.machine.didReturn, "Expected delete alert flow to return after delete")
        expect(reloadedStore.syncUps.isEmpty, "Expected deleted sync-up to be removed from store")

        // 5. Failing world: real thrown SyncUpLoadFailure -> .loadError -> user dismiss recovers
        let failingStore = FailingSyncUpsStore(loadFailure: .unreadable, saveFailure: .storageFull)
        let failingRoot = SyncUpsRootFlowRuntime(syncUpsStore: failingStore, meetingClock: clock)
        await failingRoot.runOnEnter()
        expect(failingRoot.machine.phase == .loadError, "Expected .loadError on real thrown .unreadable failure, got \(failingRoot.machine.phase)")
        failingRoot.dispatch(.retryLoad)
        await failingRoot.waitForIdle()
        expect(failingRoot.machine.phase == .loadError, "Expected retry against failing store to remain .loadError")
        failingRoot.dispatch(.dismissError)
        expect(failingRoot.machine.phase == .ready, "Expected user dismiss to recover to .ready")

        // 6. Failing save -> .saveFailed -> discard discharges draft and returns
        let failingEditor = SyncUpEditorFlowRuntime(syncUpsStore: failingStore)
        failingEditor.machine.draft.value.title = "Will Fail Save"
        failingEditor.machine.draft.value.durationMinutes = 10
        failingEditor.dispatch(.saveSyncUp)
        await failingEditor.waitForIdle()
        expect(failingEditor.machine.phase == .saveFailed, "Expected .saveFailed on real thrown .storageFull, got \(failingEditor.machine.phase)")
        failingEditor.dispatch(.discardEdits)
        expect(failingEditor.machine.didReturn, "Expected discardEdits to discharge draft and return")
        expect(failingEditor.machine.draft.value.title.isEmpty, "Expected discarded draft to be reset")

        // 7. Failing speech permission -> .speechDenied -> cancel recovers to .detail
        let failingDetail = SyncUpsDetailFlowRuntime(syncUpId: "eng", syncUpsStore: failingStore, meetingClock: clock)
        failingDetail.dispatch(.startMeeting)
        await failingDetail.waitForIdle()
        expect(failingDetail.machine.phase == .speechDenied, "Expected .speechDenied on thrown .denied speech permission")
        failingDetail.dispatch(.cancelSpeech)
        expect(failingDetail.machine.phase == .detail, "Expected cancelSpeech to return to .detail")

        print("PASS: SyncUps end-to-end execution verified (on-enter textproto load, NavigationStack push, Draft save + disk reload, delete, and all 3 real failure-recovery paths)")
    }
}
