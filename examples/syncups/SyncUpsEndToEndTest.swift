import Foundation

@MainActor
private final class GatedSyncUpsPersistence: Persistence {
    private var data: SyncUpsData
    private var nextSaveGated: Bool = false
    private var gateContinuation: CheckedContinuation<Void, Never>? = nil

    init(seed: SyncUpsData) { self.data = seed }

    func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData { data }

    func armNextSaveGate() { nextSaveGated = true }

    func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) {
        if nextSaveGated {
            nextSaveGated = false
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                gateContinuation = continuation
            }
        }
        self.data = data
    }

    func waitForSaveGate() async {
        var spins = 0
        while gateContinuation == nil && spins < 10_000 {
            await Task.yield()
            spins += 1
        }
        if gateContinuation == nil {
            SyncUpsEndToEndRunner.fail("Timed out waiting for gated save to begin")
        }
    }

    func releaseSaveGate() {
        let continuation = gateContinuation
        gateContinuation = nil
        continuation?.resume()
    }
}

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

    // The viewer's state graph and the compiled machine are independent consumers
    // of the checked source. Exercise every editor commit/discard edge in both.
    private static func checkEditorTransitions() throws {
        struct Graph: Decodable {
            struct Edge: Decodable {
                let sourceFlow: String
                let sourceStateId: String
                let triggerEvent: String
                let transitionKind: String
                let targetStateId: String?
            }
            let transitions: [Edge]
        }
        typealias Editor = SyncUpEditorFlowMachine
        let phases: [String: Editor.Phase] = [
            "SyncUpEditorFlow.editing": .editing,
            "SyncUpEditorFlow.invalidTitle": .invalidTitle,
            "SyncUpEditorFlow.saveFailed": .saveFailed
        ]
        let actions: [String: Editor.Event] = [
            "SaveSyncUp": .saveSyncUp, "CancelEdit": .cancelEdit,
            "RetrySaveSyncUp": .retrySaveSyncUp, "DiscardEdits": .discardEdits
        ]
        guard let path = ProcessInfo.processInfo.environment["STEBE_COPY_CATALOG_PATH"] else {
            fail("Missing build location for editor conformance check")
        }
        let url = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("application_screen_graph.json")
        let graph = try JSONDecoder().decode(Graph.self, from: Data(contentsOf: url))
        var checked = Set<String>()
        for edge in graph.transitions where edge.sourceFlow == "SyncUpEditorFlow" {
            guard let event = actions[edge.triggerEvent], let phase = phases[edge.sourceStateId] else { continue }
            let step = "\(edge.sourceStateId) → \(edge.triggerEvent)"
            var editor = Editor(syncUpId: nil, initialPhase: phase)
            editor.draft.value.title = "Unsaved"
            let effect = editor.send(event)
            expect(effect == nil, "\(step) unexpectedly ran an immediate effect")
            if edge.transitionKind == "discardDraft" {
                expect(editor.didReturn && editor.draft.value.title.isEmpty, "\(step) failed to discard")
            } else {
                expect(!editor.didReturn && edge.targetStateId == "SyncUpEditorFlow.\(editor.phase)", "\(step) diverged from the checked flow")
                guard case .call(_, .call_saving_enter_0(let value)) = editor.send(.enter) else {
                    fail("\(step) failed to request a save")
                }
                expect(value.value.title == "Unsaved", "\(step) sent the wrong draft")
            }
            expect(checked.insert(step).inserted, "Duplicate editor transition \(step)")
        }
        expect(checked.count == 6, "Expected save and discard in all three editor states, got \(checked.sorted())")
    }

    @MainActor
    static func main() async throws {
        try checkEditorTransitions()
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

        // 10. Late edits after Save must not alter the frozen submission snapshot.
        let latePersist = GatedSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let lateStore = LiveSyncUpsStore(
            persistence: latePersist,
            clock: clock,
            speech: ScriptedSpeechRecognizer()
        )
        let lateRoot = SyncUpsRootFlowRuntime(syncUpsStore: lateStore, meetingClock: clock)
        await lateRoot.runOnEnter()
        let lateDesignId = Id<SyncUp>(rawValue: "design")
        lateRoot.dispatch(.editSyncUp(lateDesignId))
        guard let lateModal = lateRoot.machine.activeModal,
              case .syncUpEditorFlow(let lateEditor) = lateRoot.makeModalRuntime(for: lateModal) else {
            fail("Expected editor modal for late-edit submit snapshot test")
        }
        lateEditor.machine.draft.value.title = "Submitted Title"
        lateEditor.dispatch(.saveSyncUp)
        // A binding write arriving after Save but before the enter task runs must not enter the write.
        lateEditor.machine.draft.value.title = "Late Binding Edit"
        await lateEditor.waitForIdle()
        expect(lateStore.syncUp(syncUpId: lateDesignId).title == "Submitted Title",
               "CRITICAL: late edit after Save changed persisted title to \(lateStore.syncUp(syncUpId: lateDesignId).title)")
        expect(lateRoot.machine.activeModal == nil, "Expected editor modal to close after save")

        // Mid-flight binding writes are also outside the captured submission.
        let lateProdId = Id<SyncUp>(rawValue: "prod")
        lateRoot.dispatch(.editSyncUp(lateProdId))
        guard let lateModal2 = lateRoot.machine.activeModal,
              case .syncUpEditorFlow(let lateEditor2) = lateRoot.makeModalRuntime(for: lateModal2) else {
            fail("Expected second editor modal for mid-flight late-edit test")
        }
        lateEditor2.machine.draft.value.title = "Submitted In Flight"
        latePersist.armNextSaveGate()
        lateEditor2.dispatch(.saveSyncUp)
        await latePersist.waitForSaveGate()
        lateEditor2.machine.draft.value.title = "Mid-flight Edit"
        latePersist.releaseSaveGate()
        await lateEditor2.waitForIdle()
        expect(lateStore.syncUp(syncUpId: lateProdId).title == "Submitted In Flight",
               "CRITICAL: mid-flight edit changed persisted title to \(lateStore.syncUp(syncUpId: lateProdId).title)")

        // 11. Stale replies after re-entry / different selected item:
        //     an old editor reply must not dismiss a newer editor or alter the other item.
        let staleModalPersist = GatedSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let staleModalStore = LiveSyncUpsStore(
            persistence: staleModalPersist,
            clock: clock,
            speech: ScriptedSpeechRecognizer()
        )
        let staleModalRoot = SyncUpsRootFlowRuntime(syncUpsStore: staleModalStore, meetingClock: clock)
        await staleModalRoot.runOnEnter()
        let staleDesignId = Id<SyncUp>(rawValue: "design")
        let staleEngId = Id<SyncUp>(rawValue: "eng")
        staleModalRoot.dispatch(.editSyncUp(staleDesignId))
        guard let staleModalA = staleModalRoot.machine.activeModal,
              case .syncUpEditorFlow(let staleEditorA) = staleModalRoot.makeModalRuntime(for: staleModalA) else {
            fail("Expected editor A for stale modal reply test")
        }
        staleEditorA.machine.draft.value.title = "A Submitted"
        staleModalPersist.armNextSaveGate()
        staleEditorA.dispatch(.saveSyncUp)
        await staleModalPersist.waitForSaveGate()
        staleModalRoot.dispatch(.editSyncUp(staleEngId))
        guard let staleModalB = staleModalRoot.machine.activeModal,
              case .syncUpEditorFlow(let staleEditorB) = staleModalRoot.makeModalRuntime(for: staleModalB) else {
            fail("Expected editor B while editor A save is outstanding")
        }
        staleEditorB.machine.draft.value.title = "B Edited Draft"
        staleModalPersist.releaseSaveGate()
        await staleEditorA.waitForIdle()
        expect(staleModalRoot.machine.activeModal == .syncUpEditorFlow(syncUpId: staleEngId),
               "CRITICAL: stale editor reply for design dismissed the editor for eng")
        expect(staleEditorB.machine.phase == .editing && !staleEditorB.machine.didReturn,
               "Stale editor A reply must not change editor B phase")
        expect(staleEditorB.machine.draft.value.title == "B Edited Draft",
               "Stale editor A reply must not change editor B draft")
        expect(staleModalStore.syncUp(syncUpId: staleEngId).title == "Engineering",
               "CRITICAL: stale editor reply for design altered eng")
        expect(staleModalStore.syncUp(syncUpId: staleDesignId).title == "A Submitted",
               "Expected editor A save to persist its own item only")

        // Re-entering the SAME editor while an earlier save reply is outstanding must not dismiss it.
        let reentryPersist = GatedSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let reentryStore = LiveSyncUpsStore(
            persistence: reentryPersist,
            clock: clock,
            speech: ScriptedSpeechRecognizer()
        )
        let reentryRoot = SyncUpsRootFlowRuntime(syncUpsStore: reentryStore, meetingClock: clock)
        await reentryRoot.runOnEnter()
        reentryRoot.dispatch(.editSyncUp(staleDesignId))
        guard let reentryModalA = reentryRoot.machine.activeModal,
              case .syncUpEditorFlow(let reentryEditorA) = reentryRoot.makeModalRuntime(for: reentryModalA) else {
            fail("Expected first editor for re-entry stale reply test")
        }
        reentryEditorA.machine.draft.value.title = "First Invocation"
        reentryPersist.armNextSaveGate()
        reentryEditorA.dispatch(.saveSyncUp)
        await reentryPersist.waitForSaveGate()
        reentryRoot.dispatch(.editSyncUp(staleDesignId))
        guard let reentryModalB = reentryRoot.machine.activeModal,
              case .syncUpEditorFlow(let reentryEditorB) = reentryRoot.makeModalRuntime(for: reentryModalB) else {
            fail("Expected re-entered editor for stale reply test")
        }
        reentryEditorB.machine.draft.value.title = "Reopened Draft"
        reentryPersist.releaseSaveGate()
        await reentryEditorA.waitForIdle()
        expect(reentryRoot.machine.activeModal == .syncUpEditorFlow(syncUpId: staleDesignId),
               "CRITICAL: stale reply from first editor invocation dismissed the re-entered editor")
        expect(reentryEditorB.machine.phase == .editing && !reentryEditorB.machine.didReturn,
               "Re-entered editor must remain active after stale reply")
        expect(reentryEditorB.machine.draft.value.title == "Reopened Draft",
               "Re-entered editor draft must survive stale reply")

        // 12. Stale delete reply from a popped detail must not pop a newer selected item's route.
        let staleRoutePersist = GatedSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let staleRouteStore = LiveSyncUpsStore(
            persistence: staleRoutePersist,
            clock: clock,
            speech: ScriptedSpeechRecognizer()
        )
        let staleRouteRoot = SyncUpsRootFlowRuntime(syncUpsStore: staleRouteStore, meetingClock: clock)
        await staleRouteRoot.runOnEnter()
        staleRouteRoot.dispatch(.openSyncUp(staleEngId))
        guard let staleEngRoute = staleRouteRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let staleEngDetail) = staleRouteRoot.makeChildRuntime(for: staleEngRoute) else {
            fail("Expected eng detail route for stale route reply test")
        }
        staleEngDetail.dispatch(.deleteSyncUp)
        guard let staleDeleteModal = staleEngDetail.machine.activeModal,
              case .syncUpsDeleteAlertFlow(let staleDeleteAlert) = staleEngDetail.makeModalRuntime(for: staleDeleteModal) else {
            fail("Expected delete alert for stale route reply test")
        }
        staleRoutePersist.armNextSaveGate()
        staleDeleteAlert.dispatch(.deleteConfirmed)
        await staleRoutePersist.waitForSaveGate()
        // Simulate system back removing eng's route, then open a different sync-up.
        staleRouteRoot.syncNavigationPathCount(0)
        staleRouteRoot.dispatch(.openSyncUp(staleDesignId))
        guard let staleDesignRoute = staleRouteRoot.machine.navigationPath.last else {
            fail("Expected newly opened design detail route")
        }
        if case .syncUpsDetailFlow(let openedId) = staleDesignRoute {
            expect(openedId == staleDesignId, "Expected newly opened design detail route")
        } else {
            fail("Expected newly opened detail route")
        }
        guard case .syncUpsDetailFlow(let staleDesignDetail) = staleRouteRoot.makeChildRuntime(for: staleDesignRoute) else {
            fail("Expected design detail runtime while eng delete is outstanding")
        }
        staleRoutePersist.releaseSaveGate()
        await staleEngDetail.waitForIdle()
        expect(staleEngDetail.machine.didReturn, "Expected eng delete call to finish and return")
        expect(staleRouteRoot.machine.navigationPath.count == 1,
               "CRITICAL: stale delete completion for eng popped newer design route, path=\(staleRouteRoot.machine.navigationPath)")
        if case .syncUpsDetailFlow(let remainingId) = staleRouteRoot.machine.navigationPath.last {
            expect(remainingId == staleDesignId, "CRITICAL: newer detail route was replaced by stale reply")
        } else {
            fail("CRITICAL: stale delete completion removed the newer detail route")
        }
        expect(staleDesignDetail.machine.phase == .detail && !staleDesignDetail.machine.didReturn,
               "Stale eng delete reply must not change design detail state")

        // 13. Stale recording completion must not pop a different child route in detail.
        let staleChildPersist = GatedSyncUpsPersistence(seed: StebeSampleData.defaultSyncUps)
        let staleChildStore = LiveSyncUpsStore(
            persistence: staleChildPersist,
            clock: clock,
            speech: ScriptedSpeechRecognizer()
        )
        let staleChildRoot = SyncUpsRootFlowRuntime(syncUpsStore: staleChildStore, meetingClock: clock)
        await staleChildRoot.runOnEnter()
        staleChildRoot.dispatch(.openSyncUp(staleEngId))
        guard let staleChildRoute = staleChildRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let staleChildDetail) = staleChildRoot.makeChildRuntime(for: staleChildRoute) else {
            fail("Expected detail route for stale child reply test")
        }
        staleChildDetail.dispatch(.startMeeting)
        guard let staleRecRoute = staleChildDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let staleRecording) = staleChildDetail.makeChildRuntime(for: staleRecRoute) else {
            fail("Expected recording route for stale child reply test")
        }
        await staleRecording.runOnEnter()
        expect(staleRecording.machine.phase == .recording, "Expected recording active for stale child reply test")
        staleRecording.dispatch(.endMeeting)
        guard let staleEndModal = staleRecording.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let staleEndAlert) = staleRecording.makeModalRuntime(for: staleEndModal) else {
            fail("Expected end-meeting alert for stale child reply test")
        }
        staleChildPersist.armNextSaveGate()
        staleEndAlert.dispatch(.saveAndEnd)
        await staleChildPersist.waitForSaveGate()
        // Pop the recording route and open a transcript instead.
        staleChildDetail.syncNavigationPathCount(0)
        let transcriptMeetingId = Id<Meeting>(rawValue: "m1")
        staleChildDetail.dispatch(.openMeeting(transcriptMeetingId))
        expect(staleChildDetail.machine.navigationPath.count == 1, "Expected transcript route before releasing stale recording reply")
        staleChildPersist.releaseSaveGate()
        await staleRecording.waitForIdle()
        expect(staleRecording.machine.didReturn, "Expected recording save to finish and return")
        expect(staleChildDetail.machine.navigationPath.count == 1,
               "CRITICAL: stale recording completion popped newer transcript route, path=\(staleChildDetail.machine.navigationPath)")
        if case .syncUpsTranscriptFlow(let remainingMeetingId) = staleChildDetail.machine.navigationPath.last {
            expect(remainingMeetingId == transcriptMeetingId, "CRITICAL: stale recording reply changed newer child route")
        } else {
            fail("CRITICAL: stale recording completion removed newer transcript route")
        }

        // 14. Nested dismissal: modals and alerts close only their own layer and leave the route active.
        let nestedStore = InMemorySyncUpsStore(seed: StebeSampleData.defaultSyncUps)
        let nestedRoot = SyncUpsRootFlowRuntime(syncUpsStore: nestedStore, meetingClock: clock)
        await nestedRoot.runOnEnter()
        nestedRoot.dispatch(.openSyncUp(staleEngId))
        guard let nestedDetailRoute = nestedRoot.machine.navigationPath.last,
              case .syncUpsDetailFlow(let nestedDetail) = nestedRoot.makeChildRuntime(for: nestedDetailRoute) else {
            fail("Expected detail route for nested dismissal test")
        }
        nestedDetail.dispatch(.editSyncUp)
        guard let nestedEditorModal = nestedDetail.machine.activeModal,
              case .syncUpEditorFlow(let nestedEditor) = nestedDetail.makeModalRuntime(for: nestedEditorModal) else {
            fail("Expected editor modal inside detail")
        }
        nestedEditor.machine.draft.value.title = "Nested Cancel Draft"
        nestedEditor.dispatch(.cancelEdit)
        expect(nestedDetail.machine.activeModal == nil, "Expected editor cancel to dismiss only the modal")
        expect(nestedDetail.machine.phase == .detail && !nestedDetail.machine.didReturn,
               "Editor cancel must leave detail phase active")
        expect(nestedRoot.machine.navigationPath.count == 1,
               "Editor cancel inside detail must not pop detail route")
        nestedDetail.dispatch(.deleteSyncUp)
        guard let nestedDeleteModal = nestedDetail.machine.activeModal,
              case .syncUpsDeleteAlertFlow(let nestedDeleteAlert) = nestedDetail.makeModalRuntime(for: nestedDeleteModal) else {
            fail("Expected delete alert inside detail")
        }
        nestedDeleteAlert.dispatch(.deleteCancelled)
        expect(nestedDetail.machine.activeModal == nil, "Expected delete cancel to dismiss alert only")
        expect(nestedDetail.machine.phase == .detail && !nestedDetail.machine.didReturn,
               "Delete cancel must leave detail active")
        expect(nestedRoot.machine.navigationPath.count == 1 && nestedStore.syncUps.count == 3,
               "Delete cancel must preserve detail route and item")
        nestedDetail.dispatch(.startMeeting)
        guard let nestedRecRoute = nestedDetail.machine.navigationPath.last,
              case .syncUpsRecordingFlow(let nestedRecording) = nestedDetail.makeChildRuntime(for: nestedRecRoute) else {
            fail("Expected recording route for nested end-alert test")
        }
        await nestedRecording.runOnEnter()
        let meetingsBeforeDiscard = nestedStore.meetings(syncUpId: staleEngId).count
        nestedRecording.dispatch(.endMeeting)
        guard let nestedEndModal1 = nestedRecording.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let nestedEndAlert1) = nestedRecording.makeModalRuntime(for: nestedEndModal1) else {
            fail("Expected first end-meeting alert")
        }
        nestedEndAlert1.dispatch(.resumeMeeting)
        expect(nestedRecording.machine.activeModal == nil && nestedRecording.machine.phase == .recording,
               "Resume must dismiss only end alert")
        nestedRecording.dispatch(.endMeeting)
        guard let nestedEndModal2 = nestedRecording.machine.activeModal,
              case .syncUpsEndMeetingAlertFlow(let nestedEndAlert2) = nestedRecording.makeModalRuntime(for: nestedEndModal2) else {
            fail("Expected second end-meeting alert")
        }
        // A stale event from the already-returned first alert runtime must not dismiss the re-entered alert.
        nestedEndAlert1.dispatch(.discardMeeting)
        expect(nestedRecording.machine.activeModal != nil && nestedRecording.machine.phase == .recording && !nestedRecording.machine.didReturn,
               "CRITICAL: stale old end-meeting alert runtime affected re-entered alert")
        nestedEndAlert2.dispatch(.discardMeeting)
        await nestedRecording.waitForIdle()
        expect(nestedRecording.machine.didReturn, "Expected discard to return recording flow")
        expect(nestedDetail.machine.navigationPath.isEmpty,
               "Expected end-meeting alert discard to pop only recording route")
        expect(nestedDetail.machine.phase == .detail && !nestedDetail.machine.didReturn,
               "End-meeting alert dismissal must leave detail active")
        expect(nestedRoot.machine.navigationPath.count == 1,
               "End-meeting alert discard must not pop detail route")
        expect(nestedStore.meetings(syncUpId: staleEngId).count == meetingsBeforeDiscard,
               "Discarded meeting must not be appended")

        print("PASS: SyncUps root-driven end-to-end execution verified")
    }
}
