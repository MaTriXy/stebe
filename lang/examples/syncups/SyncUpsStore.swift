import Foundation
import Observation

// Deterministic preview/in-memory service implementations. Live OS adapters live in Adapters/LiveAdapters.swift.

public struct FixedClock: Clock {
    public let iso: String

    public init(_ iso: String) {
        self.iso = iso
    }

    public func nowIso() -> String {
        iso
    }

    public func sleepOneSecond() async -> Bool {
        false
    }
}

public actor SteppingClock: Clock {
    private var remainingTicks: Int
    public nonisolated let iso: String

    public init(_ iso: String, ticks: Int) {
        self.iso = iso
        self.remainingTicks = ticks
    }

    public nonisolated func nowIso() -> String {
        iso
    }

    public func sleepOneSecond() async -> Bool {
        await Task.yield()
        guard remainingTicks > 0 else { return false }
        remainingTicks -= 1
        return true
    }
}

public struct InMemoryPersistence: Persistence {
    public init() {}

    public func loadSyncUps() throws -> [SyncUp]? {
        nil
    }

    public func saveSyncUps(items: [SyncUp]) throws {}
}

public struct FailingPersistence: Persistence {
    public init() {}

    public func loadSyncUps() throws -> [SyncUp]? {
        throw CocoaError(.fileReadCorruptFile)
    }

    public func saveSyncUps(items: [SyncUp]) throws {}
}

public struct PreviewSystemSettings: SystemSettings {
    public init() {}

    public func openAppSettings() {}
}

public struct PreviewSpeechRecognizer: SpeechRecognizer {
    public let status: SpeechAuthStatus
    public let chunks: [String]
    public let shouldFail: Bool

    public init(
        status: SpeechAuthStatus = .authorized,
        chunks: [String] = [],
        shouldFail: Bool = false
    ) {
        self.status = status
        self.chunks = chunks
        self.shouldFail = shouldFail
    }

    public func authorizationStatus() -> SpeechAuthStatus {
        status
    }

    public func requestAuthorization() async -> SpeechAuthStatus {
        status == .notDetermined ? .authorized : status
    }

    public func startTranscription() async -> AsyncThrowingStream<String, Error> {
        let emitChunks = chunks
        let failAtEnd = shouldFail
        return AsyncThrowingStream { continuation in
            for chunk in emitChunks {
                continuation.yield(chunk)
            }
            if failAtEnd {
                continuation.finish(throwing: CocoaError(.featureUnsupported))
            } else {
                continuation.finish()
            }
        }
    }
}

public struct ScriptedSpeechRecognizer: SpeechRecognizer {
    public let transcript: String

    public init(_ transcript: String) {
        self.transcript = transcript
    }

    public func authorizationStatus() -> SpeechAuthStatus { .authorized }
    public func requestAuthorization() async -> SpeechAuthStatus { .authorized }
    public func startTranscription() async -> AsyncThrowingStream<String, Error> {
        let text = transcript
        return AsyncThrowingStream { continuation in
            continuation.yield(text)
            continuation.finish()
        }
    }
}

public struct DeniedSpeechRecognizer: SpeechRecognizer {
    public init() {}

    public func authorizationStatus() -> SpeechAuthStatus { .denied }
    public func requestAuthorization() async -> SpeechAuthStatus { .denied }
    public func startTranscription() async -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

public struct RestrictedSpeechRecognizer: SpeechRecognizer {
    public init() {}

    public func authorizationStatus() -> SpeechAuthStatus { .restricted }
    public func requestAuthorization() async -> SpeechAuthStatus { .restricted }
    public func startTranscription() async -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

public final class PreviewSoundPlayer: SoundPlayer, @unchecked Sendable {
    private let lock = NSLock()
    private var _loadedFiles: [String] = []
    private var _playCount: Int = 0

    public init() {}

    public var loadedFiles: [String] {
        lock.lock(); defer { lock.unlock() }
        return _loadedFiles
    }

    public var playCount: Int {
        lock.lock(); defer { lock.unlock() }
        return _playCount
    }

    public func load(fileName: String) {
        lock.lock()
        _loadedFiles.append(fileName)
        lock.unlock()
    }

    public func play() {
        lock.lock()
        _playCount += 1
        lock.unlock()
    }
}

public enum SyncUpFormFocus: Hashable, Sendable {
    case title
    case attendee(String)
}

// App-specific domain projections and pure-Foundation draft mutations on Protobuf types.
public extension SyncUp {
    var duration: Duration {
        Duration.seconds(Int(max(durationMinutes, 1)) * 60)
    }

    var totalSeconds: Int {
        Int(max(durationMinutes, 1)) * 60
    }

    var secondsPerAttendee: Int {
        max(1, totalSeconds / max(attendees.count, 1))
    }

    var attendeeCount: Int {
        attendees.count
    }

    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title
    }

    func sheetTitle(isNew: Bool, newTitle: LocalizedStringResource) -> LocalizedStringResource {
        isNew ? newTitle : LocalizedStringResource(stringLiteral: displayTitle)
    }

    func ref(_ meeting: Meeting) -> SyncUpMeetingRef {
        SyncUpMeetingRef(syncUpId: id, meetingId: meeting.id)
    }

    private func nextAttendeeId() -> String {
        let existing = Set(attendees.map(\.id))
        var n = attendees.count + 1
        while existing.contains("\(id)-att-\(n)") { n += 1 }
        return "\(id)-att-\(n)"
    }

    @discardableResult
    mutating func deleteAttendees(_ offsets: IndexSet) -> String? {
        for index in offsets.sorted(by: >) {
            if attendees.indices.contains(index) {
                attendees.remove(at: index)
            }
        }
        if attendees.isEmpty {
            attendees.append(Attendee(id: nextAttendeeId(), name: ""))
        }
        guard let firstIndex = offsets.first else { return nil }
        let focusIndex = min(firstIndex, attendees.count - 1)
        return attendees[focusIndex].id
    }

    @discardableResult
    mutating func appendEmptyAttendee() -> String {
        let newId = nextAttendeeId()
        attendees.append(Attendee(id: newId, name: ""))
        return newId
    }
}

public extension Meeting {
    var date: Date {
        (try? Date(dateIso, strategy: .iso8601)) ?? Date(timeIntervalSince1970: 0)
    }
}

@Observable
@MainActor
public final class SyncUpsStore {
    public var syncUps: [SyncUp]
    public var hasLoadError: Bool = false
    public var loadErrorMessage: String = "The data couldn't be read because it isn't in the correct format."
    public var persistenceErrorMessage: String? = nil
    public var secondsElapsedBySyncUpId: [String: Int] = [:]
    public var liveTranscriptBySyncUpId: [String: String] = [:]
    public var settingsOpenCount: Int = 0
    private let fallbackCatalog: SyncUpsCatalog
    private let clock: any Clock
    private let persistence: any Persistence
    private let systemSettings: any SystemSettings
    private let speechRecognizer: any SpeechRecognizer
    private let soundPlayer: any SoundPlayer

    public init(
        catalog: SyncUpsCatalog? = nil,
        clock: any Clock,
        persistence: any Persistence,
        systemSettings: any SystemSettings = PreviewSystemSettings(),
        speechRecognizer: any SpeechRecognizer = PreviewSpeechRecognizer(),
        soundPlayer: any SoundPlayer = PreviewSoundPlayer()
    ) {
        let seed = catalog ?? SyncUpsCatalog(syncUps: [])
        self.fallbackCatalog = seed
        self.clock = clock
        self.persistence = persistence
        self.systemSettings = systemSettings
        self.speechRecognizer = speechRecognizer
        self.soundPlayer = soundPlayer
        do {
            if let loaded = try persistence.loadSyncUps() {
                self.syncUps = loaded
            } else {
                self.syncUps = seed.syncUps
            }
        } catch {
            // Never silently replace unreadable saved data with samples.
            self.syncUps = []
            self.hasLoadError = true
            self.loadErrorMessage = "Saved sync-ups could not be read: \(error.localizedDescription)"
        }
    }

    public var isSpeechDenied: Bool {
        speechRecognizer.authorizationStatus() == .denied
    }

    public var isSpeechRestricted: Bool {
        speechRecognizer.authorizationStatus() == .restricted
    }

    @discardableResult
    private func persistIfConfigured() -> Bool {
        do {
            try persistence.saveSyncUps(items: syncUps)
            persistenceErrorMessage = nil
            return true
        } catch {
            persistenceErrorMessage = "Could not save sync-ups: \(error.localizedDescription)"
            return false
        }
    }

    public func reloadSyncUps() async throws(ReloadSyncUpsError) {
        do {
            if let loaded = try persistence.loadSyncUps() {
                syncUps = loaded
            }
            hasLoadError = false
        } catch {
            hasLoadError = true
            loadErrorMessage = "Saved sync-ups could not be read: \(error.localizedDescription)"
            throw ReloadSyncUpsError.failed
        }
    }

    public func syncUp(id: String) -> SyncUp? {
        syncUps.first(where: { $0.id == id })
    }

    public func meetingRef(syncUpId: String, meetingId: String) -> SyncUpMeetingRef {
        SyncUpMeetingRef(syncUpId: syncUpId, meetingId: meetingId)
    }

    public func meeting(for ref: SyncUpMeetingRef) -> Meeting? {
        syncUp(id: ref.syncUpId)?.meetings.first(where: { $0.id == ref.meetingId })
    }

    public func meetingDate(for ref: SyncUpMeetingRef) -> Date {
        meeting(for: ref)?.date ?? Date(timeIntervalSince1970: 0)
    }

    private var nextGeneratedId: Int = 1

    private func nextId(_ prefix: String) -> String {
        while true {
            let candidate = "\(prefix)-\(nextGeneratedId)"
            nextGeneratedId += 1
            let exists = syncUps.contains(where: { s in
                s.id == candidate
                    || s.attendees.contains(where: { $0.id == candidate })
                    || s.meetings.contains(where: { $0.id == candidate })
            })
            if !exists { return candidate }
        }
    }

    public func beginNewSyncUp() -> SyncUp {
        let syncId = nextId("syncup")
        return SyncUp(
            id: syncId,
            title: "",
            durationMinutes: 5,
            theme: .bubblegum,
            attendees: [Attendee(id: nextId("att"), name: "")],
            meetings: []
        )
    }

    public func beginEditingSyncUp(id: String) -> SyncUp? {
        guard let target = syncUp(id: id) else { return nil }
        return prepareEditDraft(target)
    }

    public func prepareEditDraft(_ syncUp: SyncUp) -> SyncUp {
        var draft = syncUp
        if draft.attendees.isEmpty {
            draft.attendees = [Attendee(id: nextId("att"), name: "")]
        }
        return draft
    }

    private func normalizedForSave(_ draft: SyncUp) -> SyncUp {
        var cleaned = draft
        cleaned.attendees.removeAll { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if cleaned.attendees.isEmpty {
            cleaned.attendees = [Attendee(id: nextId("att"), name: "")]
        }
        return cleaned
    }

    public func createSyncUp(_ draft: SyncUp) {
        let cleaned = normalizedForSave(draft)
        guard !syncUps.contains(where: { $0.id == cleaned.id }) else { return }
        syncUps.append(cleaned)
        persistIfConfigured()
    }

    public func updateSyncUp(_ edited: SyncUp) {
        _ = commitExistingSyncUp(edited)
    }

    @discardableResult
    public func commitExistingSyncUp(_ edited: SyncUp) -> Bool {
        guard let idx = syncUps.firstIndex(where: { $0.id == edited.id }) else {
            // Do not re-insert a sync-up that vanished while the edit sheet was open.
            return false
        }
        var cleaned = normalizedForSave(edited)
        cleaned.meetings = syncUps[idx].meetings
        syncUps[idx] = cleaned
        persistIfConfigured()
        return true
    }

    public func deleteSyncUp(id: String) {
        syncUps.removeAll { $0.id == id }
        secondsElapsedBySyncUpId.removeValue(forKey: id)
        liveTranscriptBySyncUpId.removeValue(forKey: id)
        persistIfConfigured()
    }

    public typealias MeetingDeletion = (IndexSet) -> Void

    public func deleteMeetingsHandler(for syncUpId: String) -> MeetingDeletion {
        { [weak self] offsets in
            self?.deleteMeetings(for: syncUpId, offsets: offsets)
        }
    }

    public func deleteMeetings(for syncUpId: String, offsets: IndexSet) {
        guard let idx = syncUps.firstIndex(where: { $0.id == syncUpId }) else { return }
        for offset in offsets.sorted(by: >) {
            if syncUps[idx].meetings.indices.contains(offset) {
                syncUps[idx].meetings.remove(at: offset)
            }
        }
        persistIfConfigured()
    }

    public func loadSampleData() {
        syncUps = fallbackCatalog.syncUps
        secondsElapsedBySyncUpId = [:]
        liveTranscriptBySyncUpId = [:]
        hasLoadError = false
        _ = persistIfConfigured()
    }

    public func beginRecording(_ syncUpId: String) {
        secondsElapsedBySyncUpId[syncUpId] = 0
        liveTranscriptBySyncUpId[syncUpId] = ""
    }

    public func saveMeeting(for syncUpId: String) {
        guard let idx = syncUps.firstIndex(where: { $0.id == syncUpId }) else { return }
        let m = Meeting(
            id: nextId("meeting"),
            dateIso: clock.nowIso(),
            transcript: liveTranscriptBySyncUpId[syncUpId] ?? ""
        )
        syncUps[idx].meetings.insert(m, at: 0)
        secondsElapsedBySyncUpId[syncUpId] = 0
        liveTranscriptBySyncUpId[syncUpId] = ""
        persistIfConfigured()
    }

    public func nextSpeaker(_ syncUpId: String) {
        guard let target = syncUp(id: syncUpId) else { return }
        let perSpeaker = target.secondsPerAttendee
        let cur = secondsElapsedBySyncUpId[syncUpId] ?? 0
        let nextBoundary = ((cur / perSpeaker) + 1) * perSpeaker
        secondsElapsedBySyncUpId[syncUpId] = min(nextBoundary, target.totalSeconds)
        soundPlayer.play()
    }

    public func runRecordingSession(
        syncUpId: String,
        isModalPresented: @escaping @MainActor () -> Bool,
        onAdvanceSpeaker: @escaping @MainActor (String) -> Void,
        onAutoFinish: @escaping @MainActor () -> Void,
        onSpeechFailure: @escaping @MainActor () -> Void
    ) async {
        guard !Task.isCancelled else { return }
        beginRecording(syncUpId)
        soundPlayer.load(fileName: "ding.wav")
        let initialStatus = speechRecognizer.authorizationStatus()
        let authorization = initialStatus == .notDetermined
            ? await speechRecognizer.requestAuthorization()
            : initialStatus
        guard !Task.isCancelled else { return }

        let speechStream = authorization == .authorized
            ? await speechRecognizer.startTranscription()
            : nil
        guard !Task.isCancelled else { return }

        await withTaskGroup(of: Void.self) { group in
            if let speechStream {
                group.addTask {
                    await self.runSpeechTask(
                        syncUpId: syncUpId,
                        stream: speechStream,
                        onSpeechFailure: onSpeechFailure
                    )
                }
            }
            group.addTask {
                await self.runTimerTask(
                    syncUpId: syncUpId,
                    isModalPresented: isModalPresented,
                    onAdvanceSpeaker: onAdvanceSpeaker,
                    onAutoFinish: onAutoFinish
                )
            }
        }
    }

    private func runSpeechTask(
        syncUpId: String,
        stream: AsyncThrowingStream<String, Error>,
        onSpeechFailure: @escaping @MainActor () -> Void
    ) async {
        do {
            for try await text in stream {
                guard !Task.isCancelled else { break }
                liveTranscriptBySyncUpId[syncUpId] = text
            }
        } catch {
            if !Task.isCancelled {
                let existing = liveTranscriptBySyncUpId[syncUpId] ?? ""
                if !existing.isEmpty {
                    liveTranscriptBySyncUpId[syncUpId] = existing + " ❌"
                }
                onSpeechFailure()
            }
        }
    }

    private func runTimerTask(
        syncUpId: String,
        isModalPresented: @escaping @MainActor () -> Bool,
        onAdvanceSpeaker: @escaping @MainActor (String) -> Void,
        onAutoFinish: @escaping @MainActor () -> Void
    ) async {
        while await clock.sleepOneSecond() {
            await Task.yield()
            guard !Task.isCancelled else { break }
            if isModalPresented() { continue }
            guard let target = syncUp(id: syncUpId) else { break }
            let elapsed = (secondsElapsedBySyncUpId[syncUpId] ?? 0) + 1
            secondsElapsedBySyncUpId[syncUpId] = elapsed
            let perSpeaker = target.secondsPerAttendee
            if elapsed.isMultiple(of: perSpeaker) {
                let completedCount = elapsed / perSpeaker
                let totalSpeakers = max(target.attendees.count, 1)
                if completedCount >= totalSpeakers {
                    await Task.yield()
                    guard !Task.isCancelled else { break }
                    saveMeeting(for: syncUpId)
                    onAutoFinish()
                    break
                }
                // Advance flow speaker index + chime without double-jumping elapsed seconds.
                secondsElapsedBySyncUpId[syncUpId] = (completedCount - 1) * perSpeaker
                onAdvanceSpeaker(syncUpId)
            }
        }
    }

    public func completedSpeakers(for syncUp: SyncUp, speakerIndex: Int) -> Int {
        min(max(speakerIndex, 0) + 1, max(syncUp.attendees.count, 1))
    }

    public func totalSpeakers(for syncUp: SyncUp) -> Int {
        max(syncUp.attendees.count, 1)
    }

    public func currentSpeaker(for syncUp: SyncUp, speakerIndex: Int) -> String {
        guard !syncUp.attendees.isEmpty else { return "Someone" }
        let idx = min(max(speakerIndex, 0), syncUp.attendees.count - 1)
        let name = syncUp.attendees[idx].name
        return name.isEmpty ? "Someone" : name
    }

    public func speakerProgressText(for syncUp: SyncUp, speakerIndex: Int) -> String {
        "Speaker \(completedSpeakers(for: syncUp, speakerIndex: speakerIndex)) of \(totalSpeakers(for: syncUp))"
    }

    public func recordingProgress(for syncUp: SyncUp) -> Double {
        let total = max(syncUp.totalSeconds, 1)
        let elapsed = min(secondsElapsedBySyncUpId[syncUp.id] ?? 0, total)
        return Double(elapsed) / Double(total)
    }

    public func elapsedDuration(for syncUp: SyncUp) -> Duration {
        Duration.seconds(secondsElapsedBySyncUpId[syncUp.id] ?? 0)
    }

    public func remainingDuration(for syncUp: SyncUp) -> Duration {
        let elapsed = secondsElapsedBySyncUpId[syncUp.id] ?? 0
        return Duration.seconds(max(syncUp.totalSeconds - elapsed, 0))
    }

    public func openSettings() {
        settingsOpenCount += 1
        systemSettings.openAppSettings()
    }
}

#if STEBE_EXPORT_HOST || STEBE_JOURNEY_TEST
public extension SyncUpsStore {
    var sampleSyncUp: SyncUp {
        syncUps.first ?? beginNewSyncUp()
    }

    var sampleSyncUpId: String {
        sampleSyncUp.id
    }

    var sampleMeetingRef: SyncUpMeetingRef {
        let host = syncUps.first(where: { !$0.meetings.isEmpty }) ?? sampleSyncUp
        let meetingId = host.meetings.first?.id ?? "meeting-sample"
        return SyncUpMeetingRef(syncUpId: host.id, meetingId: meetingId)
    }
}
#endif
