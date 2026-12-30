import Foundation

/// Root-driven end-to-end test compiled in ONE swiftc invocation alongside ALL emitted
/// SyncUps SwiftUI/Machine/Runtime/ProtoModels/SampleData files and the real SyncUpsStore.
/// Verifies explicit `saving`/`deleting` states (zero hidden busy flag), serialized `catalogQueue`
/// execution, parent-driven navigation/modals, disk reload, proto constraints, and failure recovery.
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

        // 1. Preview world: boot root -> on enter loads StebeSampleData.defaultSyncUps -> ready
        let previewStore = InMemorySyncUpsStore(seed: StebeSampleData.defaultSyncUps)
        let root = SyncUpsRootFlowRuntime(syncUpsStore: previewStore, meetingClock: clock)
        expect(root.machine.phase == .loading, "Expected initial phase .loading")
        expect(previewStore.syncUps.isEmpty, "Store must not be pre-populated before on enter load()")
        await root.runOnEnter()
        expect(root.machine.phase == .ready, "Expected .ready after on enter load(), got \(root.machine.phase)")
        expect(previewStore.syncUps.count == 3, "Expected 3 seeded sync-ups from default_syncups.textproto")
        expect(previewStore.syncUp(syncUpId: Id<SyncUp>(rawValue: "design")).title == "Design", "Expected second seeded sync-up 'Design'")

        // 2. Edit the SECOND record ("design") in place + explicit `.saving` state prevents double-submit!
        root.dispatch(.editSyncUp(Id<SyncUp>(rawValue: "design")))
        guard let editModal = root.machine.activeModal,
              case .syncUpEditorFlow(let editFlow) = root.makeModalRuntime(for: editModal) else {
            fail("Expected root.activeModal to present SyncUpEditorFlow for 'design'")
        }
        expect(editFlow.machine.draft.value.id == Id<SyncUp>(rawValue: "design"), "Expected editor draft initialized with existing id 'design'")
        expect(editFlow.machine.draft.value.title == "Design", "Expected editor draft initialized with existing title 'Design'")
        let initialAttendees = editFlow.machine.draft.value.attendees.count
        editFlow.machine.newAttendeeName = "Zoe"
        editFlow.dispatch(.addAttendee)
        expect(editFlow.machine.newAttendeeName.isEmpty, "Expected `clear newAttendeeName` after AddAttendee")
        expect(editFlow.machine.draft.value.attendees.count == initialAttendees + 1, "Expected AddAttendee update to append Zoe")
        if let addedZoe = editFlow.machine.draft.value.attendees.last {
            editFlow.dispatch(.removeAttendee(addedZoe.id))
            expect(editFlow.machine.draft.value.attendees.count == initialAttendees, "Expected RemoveAttendee update to remove Zoe")
        }
        // Empty title enters `.saving` synchronously -> on enter fails with `.invalidTitle` -> `.invalidTitle`
        editFlow.machine.draft.value.title = ""
        editFlow.dispatch(.saveSyncUp)
        expect(editFlow.machine.phase == .saving, "Expected SaveSyncUp to move synchronously into explicit .saving state")
        await editFlow.waitForIdle()
        expect(editFlow.machine.phase == .invalidTitle, "Expected empty title to transition to .invalidTitle")
        editFlow.machine.draft.value.title = "Design Critique"
        editFlow.dispatch(.saveSyncUp)
        expect(editFlow.machine.phase == .saving, "Expected second SaveSyncUp to move synchronously into .saving")
        // Second tap while in `.saving` is ignored by the explicit state machine (no hidden busy flag!)
        editFlow.dispatch(.saveSyncUp)
        await editFlow.waitForIdle()
        editFlow.dispatch(.saveSyncUp)
        await editFlow.waitForIdle()
        expect(editFlow.machine.didReturn, "Expected editor flow to return on save")
        expect(root.machine.activeModal == nil, "Expected parent modal dismissed automatically via onReturn")
        expect(previewStore.syncUps.count == 3, "Expected in-place edit to keep exactly 3 records (no duplicate!)")
        expect(previewStore.syncUp(syncUpId: Id<SyncUp>(rawValue: "design")).title == "Design Critique", "Expected updated title in place")

        // 3. Push Detail for "eng" from root via parent -> child wiring
        root.dispatch(.openSyncUp(Id<SyncUp>(rawValue: "eng")))
        guard let detailRoute = root.machine.navigationPath.last,
              case .syncUpsDetailFlow(let detail) = root.makeChildRuntime(for: detailRoute) else {
            fail("Expected root.navigationPath to push SyncUpsDetailFlow for 'eng'")
        }

        // 4. Push Transcript from detail and verify ReturnToList pops parent navigationPath via onReturn
        detail.dispatch(.openMeeting(Id<Meeting>(rawValue: "m1")))
        guard let transcriptRoute = detail.machine.navigationPath.last,
              case .syncUpsTranscriptFlow(let transcript) = detail.makeChildRuntime(for: transcriptRoute) else {
            fail("Expected detail.navigationPath to push SyncUpsTranscriptFlow for 'm1'")
        }
        transcript.dispatch(.returnToList)
        expect(transcript.machine.didReturn, "Expected transcript flow to set didReturn")
        expect(detail.machine.navigationPath.isEmpty, "Expected ReturnToList onReturn to pop detail.navigationPath")

        // 5. Real meeting recording on "eng": checkingSpeech -> startingRecording -> recording -> advancingSpeaker -> endMeeting alert -> savingMeeting -> pops!
        detail.dispatch(.startMeeting)
        guard let recRoute = detail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let recording) = detail.makeChildRuntime(for: recRoute) else {
            fail("Expected detail.navigationPath to push SyncUpsRecordingFlow for 'eng'")
        }
        expect(recording.machine.phase == .checkingSpeech, "Expected initial .checkingSpeech phase")
        await recording.runOnEnter()
        expect(recording.machine.phase == .recording, "Expected chained checkingSpeech -> startingRecording -> .recording")
        let engId = Id<SyncUp>(rawValue: "eng")
        expect(previewStore.recordingSpeakerIndex(syncUpId: engId) == 0, "Expected speaker index 0 initially")

        // 5a. Controllable clock proof: advancing clock by 73s during recording, PLUS waiting 45s behind a paused
        //     catalog queue before saving, MUST persist durationSeconds == 73 (NOT 118)!
        @MainActor
        final class PausingSyncUpsPersistence: Persistence {
            private var data: SyncUpsData
            public var failNextSaveCount: Int = 0
            init(seed: SyncUpsData) { self.data = seed }
            func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData { data }
            func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) {
                if failNextSaveCount > 0 {
                    failNextSaveCount -= 1
                    throw .writeFailed
                }
                self.data = data
            }
        }
        let timedClock = FixedMeetingClock(seconds: 1_800_000_000)
        let timedPersist = PausingSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let timedStore = LiveSyncUpsStore(
            persistence: timedPersist,
            clock: timedClock,
            speech: ScriptedSpeechRecognizer()
        )
        let timedRoot = SyncUpsRootFlowRuntime(syncUpsStore: timedStore, meetingClock: timedClock)
        await timedRoot.runOnEnter()
        timedRoot.dispatch(.openSyncUp(engId))
        guard let tDetRoute = timedRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let tDetail) = timedRoot.makeChildRuntime(for: tDetRoute) else {
            fail("Expected timed detail route")
        }
        // Pause catalogQueue with a failed enqueued meeting delete first!
        timedPersist.failNextSaveCount = 1
        tDetail.dispatch(.deleteMeeting(Id<Meeting>(rawValue: "m1")))
        guard let tdModal = tDetail.machine.activeModal,
              case .syncUpsDeleteMeetingAlertFlow(let tdAlert) = tDetail.makeModalRuntime(for: tdModal) else {
            fail("Expected delete meeting alert on timedDetail")
        }
        tdAlert.dispatch(.deleteMeetingConfirmed)
        await timedStore.catalogQueue.waitUntilIdle()
        expect(timedStore.catalogQueue.hasFailure, "Expected catalogQueue paused before timed recording")

        tDetail.dispatch(.startMeeting)
        guard let tRecRoute = tDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let tRec) = tDetail.makeChildRuntime(for: tRecRoute) else {
            fail("Expected timed recording route")
        }
        await tRec.runOnEnter()
        expect(tRec.machine.phase == .recording, "Expected timed recording active")
        timedClock.nowEpochSeconds += 73
        tRec.dispatch(.endMeeting)
        guard let tEndModal = tRec.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let tEndAlert) = tRec.makeModalRuntime(for: tEndModal) else {
            fail("Expected timed end-meeting alert")
        }
        tEndAlert.dispatch(.saveAndEnd)
        // Let finishRecording snapshot endEpoch at T+73 while appendMeeting waits behind paused queue
        await Task.yield()
        await Task.yield()
        timedClock.nowEpochSeconds += 45
        // Unblock queue via DiscardQueue right inside .savingMeeting!
        tRec.dispatch(.discardQueue)
        await tRec.waitForIdle()
        let savedTimedMeetings = timedStore.meetings(syncUpId: engId)
        expect(savedTimedMeetings.last?.durationSeconds == 73, "Expected saved meeting durationSeconds == 73 even after 45s queue delay, got \(savedTimedMeetings.last?.durationSeconds ?? -1)")

        // 5a2. Resumed meeting proof: record 73s -> fail save -> ResumeMeeting -> speak 45s more -> save MUST persist 118s!
        timedPersist.failNextSaveCount = 1
        tDetail.dispatch(.startMeeting)
        guard let tRecRoute2 = tDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let tRec2) = tDetail.makeChildRuntime(for: tRecRoute2) else {
            fail("Expected second timed recording route")
        }
        await tRec2.runOnEnter()
        expect(tRec2.machine.phase == .recording, "Expected second timed recording active")
        timedClock.nowEpochSeconds += 73
        tRec2.dispatch(.endMeeting)
        guard let tEndModal2 = tRec2.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let tEndAlert2) = tRec2.makeModalRuntime(for: tEndModal2) else {
            fail("Expected end-meeting alert on second timed recording")
        }
        tEndAlert2.dispatch(.saveAndEnd)
        await tRec2.waitForIdle()
        expect(tRec2.machine.phase == .unsaved, "Expected .unsaved on first failed save")
        tRec2.dispatch(.resumeMeeting)
        await tRec2.waitForIdle()
        expect(tRec2.machine.phase == .recording, "Expected ResumeMeeting to clear end-time and return to .recording")
        timedClock.nowEpochSeconds += 45
        tRec2.dispatch(.endMeeting)
        guard let tEndModal3 = tRec2.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let tEndAlert3) = tRec2.makeModalRuntime(for: tEndModal3) else {
            fail("Expected end-meeting alert after resuming")
        }
        tEndAlert3.dispatch(.saveAndEnd)
        await tRec2.waitForIdle()
        let resumedMeetings = timedStore.meetings(syncUpId: engId)
        expect(resumedMeetings.last?.durationSeconds == 118, "Expected resumed meeting durationSeconds == 118 (73 + 45), got \(resumedMeetings.last?.durationSeconds ?? -1)")
        let elapsedBefore = previewStore.recordingElapsedSeconds(syncUpId: engId)
        recording.dispatch(.nextSpeaker)
        expect(recording.machine.phase == .advancingSpeaker, "Expected NextSpeaker to enter explicit .advancingSpeaker state")
        await recording.waitForIdle()
        expect(recording.machine.phase == .recording, "Expected advancingSpeaker to return to .recording")
        expect(previewStore.recordingSpeakerIndex(syncUpId: engId) == 1, "Expected NextSpeaker to advance speaker index to 1")
        expect(previewStore.recordingElapsedSeconds(syncUpId: engId) == elapsedBefore, "NextSpeaker must not jump elapsed timer")
        recording.dispatch(.endMeeting)
        guard let endModal1 = recording.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let endAlert1) = recording.makeModalRuntime(for: endModal1) else {
            fail("Expected EndMeeting to present SyncUpsEndMeetingAlertFlow")
        }
        // Resume keeps recording open
        endAlert1.dispatch(.resumeMeeting)
        expect(recording.machine.activeModal == nil, "Expected Resume to dismiss alert")
        expect(!recording.machine.didReturn, "Expected Resume to stay on recording screen")
        // End again and Save and End -> alert returns .save -> recording enters .savingMeeting -> saves & pops!
        recording.dispatch(.endMeeting)
        guard let endModal2 = recording.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let endAlert2) = recording.makeModalRuntime(for: endModal2) else {
            fail("Expected second EndMeeting alert")
        }
        expect(recording.machine.meetingDraft.value.syncUpId == engId, "Expected recording draft initialized with syncUpId 'eng'")
        endAlert2.dispatch(.saveAndEnd)
        expect(recording.machine.phase == .savingMeeting, "Expected .save decision to move recording flow into .savingMeeting")
        await recording.waitForIdle()
        expect(recording.machine.didReturn, "Expected savingMeeting Ok -> pop to pop SyncUpsRecordingFlow")
        expect(detail.machine.navigationPath.isEmpty, "Expected recording pop to pop detail.navigationPath via onReturn")
        expect(previewStore.meetings(syncUpId: engId).count == 2, "Expected recorded meeting appended to 'eng' (1 -> 2)")

        // 5b. Delete meeting confirmation returns Id<Meeting>? -> enqueues onto SyncUpsStore.catalogQueue and survives navigation!
        let newMeetingId = previewStore.meetings(syncUpId: engId)[1].id
        detail.dispatch(.deleteMeeting(newMeetingId))
        guard let delMModal = detail.machine.activeModal,
              case .syncUpsDeleteMeetingAlertFlow(let delMAlert) = detail.makeModalRuntime(for: delMModal) else {
            fail("Expected DeleteMeeting to present SyncUpsDeleteMeetingAlertFlow")
        }
        delMAlert.dispatch(.deleteMeetingConfirmed)
        await previewStore.catalogQueue.waitUntilIdle()
        expect(detail.machine.activeModal == nil, "Expected delete meeting alert dismissed")
        expect(previewStore.meetings(syncUpId: engId).count == 1, "Expected enqueued deleteMeeting to remove meeting on catalogQueue")

        // 6. Proto field length constraints live in Swift models
        expect(SyncUp.titleMaxLength == 80, "Expected SyncUp.titleMaxLength emitted from syncups.proto")
        let tooLong = SyncUp(id: Id<SyncUp>(rawValue: "x"), title: String(repeating: "a", count: 81), durationMinutes: 5)
        expect(tooLong.validateFieldConstraints().contains("title.max_len"), "Expected title.max_len violation on 81-char title")

        // 7. Real disk persistence round-trip from root: create -> reload fresh store -> delete via alert + explicit .deleting state
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stebe-syncups-e2e-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let diskStore = LiveSyncUpsStore(
            persistence: FilePersistence(fileURL: tempURL),
            clock: FixedMeetingClock(seconds: 1_800_000_000),
            speech: ScriptedSpeechRecognizer()
        )
        let diskRoot = SyncUpsRootFlowRuntime(syncUpsStore: diskStore, meetingClock: clock)
        await diskRoot.runOnEnter()
        diskRoot.dispatch(.addSyncUp)
        guard let addModal = diskRoot.machine.activeModal,
              case .syncUpEditorFlow(let addEditor) = diskRoot.makeModalRuntime(for: addModal) else {
            fail("Expected AddSyncUp modal")
        }
        addEditor.machine.draft.value.title = "Core Architecture"
        addEditor.machine.draft.value.durationMinutes = 20
        addEditor.machine.draft.value.theme = .teal
        addEditor.dispatch(.saveSyncUp)
        await addEditor.waitForIdle()
        expect(diskRoot.machine.activeModal == nil, "Expected AddSyncUp modal dismissed on save")
        expect(diskStore.syncUps.count == 1, "Expected 1 saved sync-up in diskStore")
        let createdId = diskStore.syncUps[0].id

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

        reloadedRoot.dispatch(.openSyncUp(createdId))
        guard let relRoute = reloadedRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let relDetail) = reloadedRoot.makeChildRuntime(for: relRoute) else {
            fail("Expected detail route on reloaded root")
        }
        relDetail.dispatch(.deleteSyncUp)
        guard let delModal = relDetail.machine.activeModal,
              case .syncUpsDeleteAlertFlow(let delAlert) = relDetail.makeModalRuntime(for: delModal) else {
            fail("Expected delete alert modal")
        }
        delAlert.dispatch(.deleteConfirmed)
        expect(relDetail.machine.activeModal == nil, "Expected delete alert dismissed via onReturn")
        expect(relDetail.machine.phase == .deleting, "Expected .confirmDelete to move detail flow into .deleting")
        await relDetail.waitForIdle()
        expect(relDetail.machine.didReturn, "Expected deleting Ok -> pop to pop detail flow")
        expect(reloadedRoot.machine.navigationPath.isEmpty, "Expected deleting sync-up to pop back to list (no blank detail page)")
        expect(reloadedStore.syncUps.isEmpty, "Expected deleted sync-up removed from disk store")

        // 8. Real failure recovery paths from root
        let failingStore = FailingSyncUpsStore(loadFailure: .unreadable, saveFailure: .storageFull)
        let failingRoot = SyncUpsRootFlowRuntime(syncUpsStore: failingStore, meetingClock: clock)
        await failingRoot.runOnEnter()
        expect(failingRoot.machine.phase == .loadError, "Expected .loadError on thrown .unreadable")
        failingRoot.dispatch(.dismissError)
        expect(failingRoot.machine.phase == .ready, "Expected user dismiss to recover to .ready")

        failingRoot.dispatch(.addSyncUp)
        guard let failAddModal = failingRoot.machine.activeModal,
              case .syncUpEditorFlow(let failEditor) = failingRoot.makeModalRuntime(for: failAddModal) else {
            fail("Expected failing AddSyncUp modal")
        }
        failEditor.machine.draft.value.title = "Will Fail Save"
        failEditor.machine.draft.value.durationMinutes = 10
        failEditor.dispatch(.saveSyncUp)
        await failEditor.waitForIdle()
        expect(failEditor.machine.phase == .saveFailed, "Expected .saveFailed on thrown .storageFull")
        failEditor.dispatch(.discardEdits)
        expect(failingRoot.machine.activeModal == nil, "Expected discardEdits to dismiss modal")

        failingRoot.dispatch(.openSyncUp(Id<SyncUp>(rawValue: "eng")))
        guard let failDetailRoute = failingRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let failDetail) = failingRoot.makeChildRuntime(for: failDetailRoute) else {
            fail("Expected detail route on failing root")
        }
        failDetail.dispatch(.startMeeting)
        guard let failRecRoute = failDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let failRec) = failDetail.makeChildRuntime(for: failRecRoute) else {
            fail("Expected failing detail to push recording flow")
        }
        await failRec.runOnEnter()
        expect(failRec.machine.phase == .speechDenied, "Expected .speechDenied on thrown .denied speech permission")
        failRec.dispatch(.cancelSpeech)
        expect(failDetail.machine.navigationPath.isEmpty, "Expected cancelSpeech to pop back to .detail")

        // 9. Explicit `.unsaved` recovery after failed meeting save -> DiscardRecording exits recording!
        @MainActor
        final class WriteFailPersistence: Persistence {
            let seed: SyncUpsData
            init(seed: SyncUpsData) { self.seed = seed }
            func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData { seed }
            func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) { throw .writeFailed }
        }
        let writeFailStore = LiveSyncUpsStore(
            persistence: WriteFailPersistence(seed: StebeSampleData.defaultSyncUps),
            clock: FixedMeetingClock(seconds: 1_800_000_000),
            speech: ScriptedSpeechRecognizer()
        )
        let wfRoot = SyncUpsRootFlowRuntime(syncUpsStore: writeFailStore, meetingClock: clock)
        await wfRoot.runOnEnter()
        wfRoot.dispatch(.openSyncUp(engId))
        guard let wfDetailRoute = wfRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let wfDetail) = wfRoot.makeChildRuntime(for: wfDetailRoute) else {
            fail("Expected detail route on writeFailStore")
        }
        wfDetail.dispatch(.startMeeting)
        guard let wfRecRoute = wfDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let wfRec) = wfDetail.makeChildRuntime(for: wfRecRoute) else {
            fail("Expected recording route on writeFailStore")
        }
        await wfRec.runOnEnter()
        expect(wfRec.machine.phase == .recording, "Expected .recording on writeFailStore")
        wfRec.dispatch(.endMeeting)
        guard let wfEndModal = wfRec.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let wfEndAlert) = wfRec.makeModalRuntime(for: wfEndModal) else {
            fail("Expected end-meeting alert modal on writeFailStore")
        }
        wfEndAlert.dispatch(.saveAndEnd)
        await wfRec.waitForIdle()
        expect(wfRec.machine.phase == .unsaved, "Expected .unsaved when appendMeeting fails with .writeFailed")
        wfRec.dispatch(.discardRecording)
        expect(wfRec.machine.didReturn, "Expected DiscardRecording to pop SyncUpsRecordingFlow")
        expect(wfDetail.machine.navigationPath.isEmpty, "Expected DiscardRecording to pop back to detail screen")

        print("PASS: SyncUps root-driven end-to-end execution verified")
    }
}
