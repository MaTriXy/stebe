import Foundation

// Store-level model check for SyncUpsStore with deterministic Clock and Persistence services.

@main
struct ExerciseSyncUpsEditing {
    @MainActor
    static func main() async {
        let fixedIso = "2026-12-25T09:41:00Z"
        let store = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: InMemoryPersistence()
        )

        // 1. Sample decoded from default_syncups.textproto has 3 real distinct sync-ups.
        precondition(store.syncUps.count == 3, "expected 3 sync-ups from default_syncups.textproto")
        precondition(store.syncUp(id: "design")?.title == "Design")
        precondition(store.syncUp(id: "design")?.durationMinutes == Int32(1))
        precondition(store.syncUp(id: "eng")?.title == "Engineering")
        precondition(store.syncUp(id: "eng")?.durationMinutes == Int32(10))
        precondition(store.syncUp(id: "eng")?.theme == .periwinkle)
        precondition(store.syncUp(id: "prod")?.title == "Product")

        // 2. Missing ID returns nil rather than fabricating a new record.
        precondition(store.beginEditingSyncUp(id: "does-not-exist") == nil, "missing ID must return nil")

        // 3. Edit Engineering via the shared updateSyncUp path (list entry), including attendee mutations.
        var listDraft = store.beginEditingSyncUp(id: "eng")!
        precondition(listDraft.id == "eng" && listDraft.title == "Engineering")
        listDraft.title = "Platform Engineering"
        listDraft.durationMinutes = Int32(15)
        listDraft.theme = .sky
        let addedId = listDraft.appendEmptyAttendee()
        precondition(addedId == listDraft.attendees.last?.id, "appendEmptyAttendee must return new attendee ID for focus")
        listDraft.attendees[listDraft.attendees.count - 1].name = "Blob IV"
        let focusAfterDelete = listDraft.deleteAttendees(IndexSet(integer: 0))
        precondition(listDraft.attendees.count == 2)
        precondition(focusAfterDelete == listDraft.attendees[0].id, "deleteAttendees must return nearest remaining attendee ID for focus")
        listDraft.attendees.insert(Attendee(id: "e1", name: "Blob"), at: 0)
        precondition(store.commitExistingSyncUp(listDraft), "updating existing Engineering must succeed")

        let afterListEdit = store.syncUp(id: "eng")!
        precondition(afterListEdit.title == "Platform Engineering")
        precondition(afterListEdit.durationMinutes == Int32(15))
        precondition(afterListEdit.theme == .sky)
        precondition(afterListEdit.attendeeCount == 3)
        precondition(store.syncUp(id: "design")?.title == "Design", "editing Engineering must not mutate Design")
        precondition(store.syncUp(id: "prod")?.title == "Product", "editing Engineering must not mutate Product")

        // 4. Edit Engineering again via detail entry -> updates both detail and list.
        var detailDraft = store.beginEditingSyncUp(id: "eng")!
        precondition(detailDraft.title == "Platform Engineering")
        detailDraft.title = "Core Platform"
        store.updateSyncUp(detailDraft)
        precondition(store.syncUp(id: "eng")?.title == "Core Platform")
        precondition(store.syncUps.first(where: { $0.id == "eng" })?.title == "Core Platform")

        // 5. Discarding a draft leaves store untouched.
        var cancelledDraft = store.beginEditingSyncUp(id: "eng")!
        cancelledDraft.title = "Discarded Title"
        cancelledDraft.durationMinutes = Int32(29)
        precondition(store.syncUp(id: "eng")?.title == "Core Platform")
        precondition(store.syncUp(id: "eng")?.durationMinutes == Int32(15))

        // 6. Recording Engineering uses injected Clock and appends a meeting with exact fixed timestamp.
        let engBeforeRec = store.syncUp(id: "eng")!
        precondition(store.currentSpeaker(for: engBeforeRec, speakerIndex: 0) == "Blob")
        store.nextSpeaker("eng")
        precondition(store.currentSpeaker(for: engBeforeRec, speakerIndex: 1) == "Blob Jr")
        store.saveMeeting(for: "eng")
        precondition(store.syncUp(id: "eng")?.meetings.count == 1)
        precondition(store.syncUp(id: "eng")?.meetings.first?.dateIso == fixedIso, "saveMeeting must use injected Clock")
        precondition(store.syncUp(id: "design")?.meetings.count == 1)

        // 6b. Second Clock proves saveMeeting reads the injected Clock dynamically, not a hardcoded string.
        let altIso = "2027-01-15T14:30:00Z"
        let altClockStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(altIso),
            persistence: InMemoryPersistence()
        )
        altClockStore.saveMeeting(for: "eng")
        precondition(altClockStore.syncUp(id: "eng")?.meetings.first?.dateIso == altIso, "saveMeeting must reflect injected FixedClock")

        // 7. Editing metadata after recording preserves existing meetings.
        var postRecDraft = store.beginEditingSyncUp(id: "eng")!
        postRecDraft.title = "Core Platform v2"
        store.updateSyncUp(postRecDraft)
        precondition(store.syncUp(id: "eng")?.meetings.count == 1)

        // 8. Creating a new sync-up uses createSyncUp (distinct from updateSyncUp).
        var created = store.beginNewSyncUp()
        created.title = "Infra"
        created.durationMinutes = Int32(20)
        created.attendees = [Attendee(id: "i1", name: "Ada")]
        store.createSyncUp(created)
        precondition(store.syncUps.count == 4)

        // 9. Saving a vanished item via updateSyncUp does NOT re-insert it.
        var staleDraft = store.beginEditingSyncUp(id: "eng")!
        staleDraft.title = "Ghost Edit"
        store.deleteSyncUp(id: "eng")
        precondition(store.syncUps.count == 3)
        precondition(!store.commitExistingSyncUp(staleDraft), "saving a vanished sync-up must not re-insert it")
        precondition(store.syncUp(id: "eng") == nil)
        precondition(store.syncUps.count == 3)

        // 10. FilePersistence survives relaunch independently of InMemoryPersistence previews.
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("stebe-syncups-persist-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tmpDir.appendingPathComponent("syncups.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let liveStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: FilePersistence(url: storeURL)
        )
        var persistDraft = liveStore.beginEditingSyncUp(id: "eng")!
        persistDraft.title = "Engineering Persisted"
        persistDraft.durationMinutes = Int32(22)
        persistDraft.attendees.append(Attendee(id: "e4", name: "Charlie"))
        precondition(liveStore.commitExistingSyncUp(persistDraft))

        let relaunched = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: FilePersistence(url: storeURL)
        )
        precondition(relaunched.syncUp(id: "eng")?.title == "Engineering Persisted")
        precondition(relaunched.syncUp(id: "eng")?.durationMinutes == Int32(22))
        precondition(relaunched.syncUp(id: "eng")?.attendeeCount == 3)
        try! await relaunched.reloadSyncUps()
        precondition(!relaunched.hasLoadError)

        let isolatedPreview = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: InMemoryPersistence()
        )
        precondition(isolatedPreview.syncUp(id: "eng")?.title == "Engineering", "InMemoryPersistence preview must keep original sample data")

        // 11. Unreadable saved file sets hasLoadError, fails reloadSyncUps, and leaves file untouched on disk.
        let corruptURL = tmpDir.appendingPathComponent("corrupt.json")
        let corruptBytes = Data("{not valid json".utf8)
        try! corruptBytes.write(to: corruptURL)
        let corruptStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: FilePersistence(url: corruptURL)
        )
        precondition(corruptStore.hasLoadError, "corrupt saved file must set hasLoadError")
        precondition(corruptStore.syncUps.isEmpty, "corrupt saved file must not silently replace user data with samples")
        precondition((try? Data(contentsOf: corruptURL)) == corruptBytes, "corrupt saved file must remain untouched until user chooses recovery")
        var reloadThrew = false
        do {
            try await corruptStore.reloadSyncUps()
        } catch {
            reloadThrew = true
        }
        precondition(reloadThrew, "reloadSyncUps must throw on corrupt saved file")

        // 12. Write failure surfaces persistenceErrorMessage instead of failing silently.
        let unwritableURL = corruptURL.appendingPathComponent("syncups.json")
        let badSaveStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: FilePersistence(url: unwritableURL)
        )
        var failDraft = badSaveStore.beginEditingSyncUp(id: "eng")!
        failDraft.title = "Will Fail Disk Write"
        _ = badSaveStore.commitExistingSyncUp(failDraft)
        precondition(badSaveStore.persistenceErrorMessage != nil, "failed save must surface persistenceErrorMessage")

        // 13. Live recording session: 1s ticks advance elapsed/remaining, auto-advance speaker with chime,
        // stream real speech transcription into saved meeting, pause during modal, and auto-finish on last speaker.
        let sound = PreviewSoundPlayer()
        // Design has 1 min (60s) and 6 attendees -> 10s per speaker; 60 ticks finishes all 6 speakers.
        let sessionStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: SteppingClock(fixedIso, ticks: 65),
            persistence: InMemoryPersistence(),
            speechRecognizer: PreviewSpeechRecognizer(status: .authorized, chunks: ["Ship Gate 2", "Ship Gate 2 cleanly"]),
            soundPlayer: sound
        )
        var advancedCount = 0
        var autoFinished = false
        var speechFailed = false
        sessionStore.beginRecording("design")
        await sessionStore.runRecordingSession(
            syncUpId: "design",
            isModalPresented: { false },
            onAdvanceSpeaker: { id in
                advancedCount += 1
                sessionStore.nextSpeaker(id)
            },
            onAutoFinish: { autoFinished = true },
            onSpeechFailure: { speechFailed = true }
        )
        precondition(sound.loadedFiles == ["ding.wav"], "session must load ding.wav")
        precondition(advancedCount == 5, "6-attendee meeting must auto-advance 5 times, got \(advancedCount)")
        precondition(sound.playCount == 5, "chime must play once per speaker transition, got \(sound.playCount)")
        precondition(autoFinished, "final speaker timeout must auto-finish meeting")
        precondition(!speechFailed, "successful speech stream must not trigger failure")
        precondition(sessionStore.syncUp(id: "design")?.meetings.first?.transcript == "Ship Gate 2 cleanly",
                     "saved meeting must store real live transcript")

        // 14. Failing speech recognizer appends failure marker to partial transcript and invokes onSpeechFailure.
        let failSpeechStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: InMemoryPersistence(),
            speechRecognizer: PreviewSpeechRecognizer(status: .authorized, chunks: ["Partial words"], shouldFail: true),
            soundPlayer: PreviewSoundPlayer()
        )
        var failNotified = false
        failSpeechStore.beginRecording("eng")
        await failSpeechStore.runRecordingSession(
            syncUpId: "eng",
            isModalPresented: { false },
            onAdvanceSpeaker: { _ in },
            onAutoFinish: {},
            onSpeechFailure: { failNotified = true }
        )
        precondition(failNotified, "speech failure must invoke onSpeechFailure callback")
        precondition(failSpeechStore.liveTranscriptBySyncUpId["eng"] == "Partial words ❌",
                     "speech failure must append failure marker to non-empty transcript")

        // 15. Past meeting swipe-to-delete removes the selected meeting and persists.
        let meetingsBefore = sessionStore.syncUp(id: "design")!.meetings.count
        sessionStore.deleteMeetings(for: "design", offsets: IndexSet(integer: 0))
        precondition(sessionStore.syncUp(id: "design")!.meetings.count == meetingsBefore - 1)

        // 16. Cancelling a recording session while awaiting speech permission must never start transcription.
        final class DelayedAuthSpeechRecognizer: SpeechRecognizer, @unchecked Sendable {
            private let lock = NSLock()
            private var authContinuation: CheckedContinuation<SpeechAuthStatus, Never>?
            private var requestedWaiter: CheckedContinuation<Void, Never>?
            private var authRequested: Bool = false
            private var pendingStatus: SpeechAuthStatus?
            private var _startCount: Int = 0
            var startCount: Int { lock.withLock { _startCount } }
            func authorizationStatus() -> SpeechAuthStatus { .notDetermined }
            func waitUntilAuthRequested() async {
                await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                    let already = lock.withLock { () -> Bool in
                        if authRequested { return true }
                        requestedWaiter = waiter
                        return false
                    }
                    if already { waiter.resume() }
                }
            }
            func requestAuthorization() async -> SpeechAuthStatus {
                await withCheckedContinuation { cont in
                    let (waiter, immediate) = lock.withLock { () -> (CheckedContinuation<Void, Never>?, SpeechAuthStatus?) in
                        authRequested = true
                        let w = requestedWaiter
                        requestedWaiter = nil
                        if let status = pendingStatus {
                            pendingStatus = nil
                            return (w, status)
                        }
                        authContinuation = cont
                        return (w, nil)
                    }
                    waiter?.resume()
                    if let immediate { cont.resume(returning: immediate) }
                }
            }
            func resolveAuth(_ status: SpeechAuthStatus) {
                let cont = lock.withLock { () -> CheckedContinuation<SpeechAuthStatus, Never>? in
                    if let c = authContinuation {
                        authContinuation = nil
                        return c
                    }
                    pendingStatus = status
                    return nil
                }
                cont?.resume(returning: status)
            }
            func startTranscription() async -> AsyncThrowingStream<String, Error> {
                lock.withLock { _startCount += 1 }
                return AsyncThrowingStream { $0.finish() }
            }
        }
        let delayedSpeech = DelayedAuthSpeechRecognizer()
        let cancelStore = SyncUpsStore(
            catalog: StebeSample_defaultSyncUps.value,
            clock: FixedClock(fixedIso),
            persistence: InMemoryPersistence(),
            speechRecognizer: delayedSpeech,
            soundPlayer: PreviewSoundPlayer()
        )
        let sessionTask = Task { @MainActor in
            await cancelStore.runRecordingSession(
                syncUpId: "design",
                isModalPresented: { false },
                onAdvanceSpeaker: { _ in },
                onAutoFinish: {},
                onSpeechFailure: {}
            )
        }
        await delayedSpeech.waitUntilAuthRequested()
        sessionTask.cancel()
        delayedSpeech.resolveAuth(.authorized)
        await sessionTask.value
        precondition(delayedSpeech.startCount == 0, "cancelled session must not call startTranscription after delayed authorization")

        print("PASS: SyncUpsStore model checks passed (injected Clock/Persistence/Speech/Sound, recording session, timer auto-advance, chime, live transcript, failure recovery, cancellation, relaunch persistence).")
    }
}
