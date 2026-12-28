import Foundation
import Observation

/// Live SyncUps datastore conforming directly to the Stebe-emitted `SyncUpsStore` protocol
/// and `.proto`-generated `SyncUp`, `Meeting`, `SyncUpsData`, and `Draft<T>` types.
@MainActor
@Observable
public final class LiveSyncUpsStore: SyncUpsStore {
    private let persistence: any Persistence
    private let clock: any MeetingClock
    private let speech: any SpeechRecognizer
    private let openSettingsHandler: @MainActor () async throws(SettingsFailure) -> Void
    private var catalog: SyncUpsData
    private var speakerIndices: [String: Int] = [:]
    private var elapsedBySyncUp: [String: Int] = [:]
    private var startedEpochBySyncUp: [String: Int] = [:]
    private var nextIdSequence: Int = 1

    public convenience init() {
        self.init(
            persistence: FilePersistence(),
            clock: SystemMeetingClock(),
            speech: LiveSpeechRecognizer(),
            initialData: SyncUpsData()
        )
    }

    public init(
        persistence: any Persistence,
        clock: any MeetingClock,
        speech: any SpeechRecognizer,
        initialData: SyncUpsData = SyncUpsData(),
        openSettings: @escaping @MainActor () async throws(SettingsFailure) -> Void = { throw .unavailable }
    ) {
        self.persistence = persistence
        self.clock = clock
        self.speech = speech
        self.openSettingsHandler = openSettings
        self.catalog = initialData
    }

    public var syncUps: [SyncUp] {
        catalog.syncUps
    }

    public func syncUp(syncUpId: String) -> SyncUp {
        catalog.syncUps.first(where: { $0.id == syncUpId }) ?? SyncUp()
    }

    public func draftSyncUp(syncUpId: String) -> Draft<SyncUp> {
        if !syncUpId.isEmpty, let existing = catalog.syncUps.first(where: { $0.id == syncUpId }) {
            return Draft(existing)
        }
        return Draft(SyncUp(durationMinutes: 5, theme: .poppy))
    }

    public func draftMeeting(syncUpId: String) -> Draft<Meeting> {
        let su = syncUp(syncUpId: syncUpId)
        let started = startedEpochBySyncUp[syncUpId] ?? clock.nowEpochSeconds
        let liveDelta = max(0, clock.nowEpochSeconds - started)
        let recordedSeconds = max(elapsedBySyncUp[syncUpId] ?? 0, liveDelta, 1)
        let iso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(clock.nowEpochSeconds)))
        return Draft(Meeting(
            id: "",
            syncUpId: syncUpId,
            dateIso8601: iso,
            durationSeconds: recordedSeconds,
            attendees: su.attendees,
            transcript: ""
        ))
    }

    public func recordingStartedEpochSeconds(syncUpId: String) -> Int {
        startedEpochBySyncUp[syncUpId] ?? clock.nowEpochSeconds
    }

    public func startRecording(syncUpId: String) async throws(SyncUpsStoreStartRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        speakerIndices[syncUpId] = 0
        elapsedBySyncUp[syncUpId] = 0
        startedEpochBySyncUp[syncUpId] = clock.nowEpochSeconds
    }

    public func discardRecording(syncUpId: String) async throws(SyncUpsStoreDiscardRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        speakerIndices.removeValue(forKey: syncUpId)
        elapsedBySyncUp.removeValue(forKey: syncUpId)
        startedEpochBySyncUp.removeValue(forKey: syncUpId)
    }

    public func recordingElapsedSeconds(syncUpId: String) -> Int {
        elapsedBySyncUp[syncUpId] ?? 0
    }

    public func recordingRemainingSeconds(syncUpId: String) -> Int {
        let total = max(syncUp(syncUpId: syncUpId).durationMinutes * 60, 60)
        return max(total - recordingElapsedSeconds(syncUpId: syncUpId), 0)
    }

    public func recordingSpeakerIndex(syncUpId: String) -> Int {
        speakerIndices[syncUpId] ?? 0
    }

    public func recordingSpeakerTotal(syncUpId: String) -> Int {
        max(syncUp(syncUpId: syncUpId).attendees.count, 1)
    }

    public func recordingHasMoreSpeakers(syncUpId: String) -> Bool {
        recordingSpeakerIndex(syncUpId: syncUpId) + 1 < recordingSpeakerTotal(syncUpId: syncUpId)
    }

    public func advanceSpeaker(syncUpId: String) async throws(SyncUpsStoreAdvanceSpeakerFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        let nextIdx = recordingSpeakerIndex(syncUpId: syncUpId) + 1
        speakerIndices[syncUpId] = min(nextIdx, recordingSpeakerTotal(syncUpId: syncUpId) - 1)
        elapsedBySyncUp[syncUpId] = recordingElapsedSeconds(syncUpId: syncUpId) + 60
    }

    public func meetings(syncUpId: String) -> [Meeting] {
        catalog.meetings.filter { $0.syncUpId == syncUpId }
    }

    public func meeting(meetingId: String) -> Meeting {
        catalog.meetings.first(where: { $0.id == meetingId }) ?? Meeting()
    }

    public func load() async throws(SyncUpLoadFailure) {
        catalog = try await persistence.loadCatalog()
    }

    public func refresh() async throws(SyncUpsStoreRefreshFailure) {
        do {
            catalog = try await persistence.loadCatalog()
        } catch {
            switch error {
            case .unreadable: throw .offline
            case .corruptFile: throw .timeout
            }
        }
    }

    public func requestSpeechPermission() async throws(SyncUpsStoreRequestSpeechPermissionFailure) {
        do {
            _ = try await speech.permission()
        } catch {
            switch error {
            case .denied: throw .denied
            case .restricted: throw .restricted
            }
        }
    }

    public func openSettings() async throws(SettingsFailure) {
        try await openSettingsHandler()
    }

    public func saveSyncUp(draft: Draft<SyncUp>) async throws(SyncUpWriteFailure) {
        var proposed = draft.value
        let trimmed = proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        proposed.title = trimmed
        guard proposed.validateFieldConstraints().isEmpty, (1...60).contains(proposed.durationMinutes) else {
            throw .invalidTitle
        }
        var next = catalog
        if let idx = next.syncUps.firstIndex(where: { $0.id == proposed.id && !proposed.id.isEmpty }) {
            proposed.revision = next.syncUps[idx].revision + 1
            next.syncUps[idx] = proposed
        } else {
            if proposed.id.isEmpty {
                proposed.id = "syncup-\(clock.nowEpochSeconds)-\(nextIdSequence)"
                nextIdSequence += 1
            }
            proposed.revision = max(proposed.revision, 1)
            next.syncUps.append(proposed)
        }
        try await persistence.saveCatalog(data: next)
        catalog = next
    }

    public func deleteSyncUp(syncUpId: String) async throws(SyncUpsStoreDeleteSyncUpFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .alreadyRemoved
        }
        var next = catalog
        next.syncUps.removeAll { $0.id == syncUpId }
        next.meetings.removeAll { $0.syncUpId == syncUpId }
        do {
            try await persistence.saveCatalog(data: next)
        } catch {
            throw .writeFailed
        }
        catalog = next
    }

    public func appendMeeting(draft: Draft<Meeting>) async throws(MeetingWriteFailure) {
        var proposed = draft.value
        guard catalog.syncUps.contains(where: { $0.id == proposed.syncUpId }) else {
            throw .teamRemoved
        }
        if proposed.id.isEmpty {
            proposed.id = "meeting-\(clock.nowEpochSeconds)-\(nextIdSequence)"
            nextIdSequence += 1
        }
        var next = catalog
        next.meetings.append(proposed)
        do {
            try await persistence.saveCatalog(data: next)
        } catch {
            throw .writeFailed
        }
        catalog = next
    }

    public func deleteMeeting(meetingId: String) async throws(SyncUpsStoreDeleteMeetingFailure) {
        guard catalog.meetings.contains(where: { $0.id == meetingId }) else {
            throw .alreadyRemoved
        }
        var next = catalog
        next.meetings.removeAll { $0.id == meetingId }
        do {
            try await persistence.saveCatalog(data: next)
        } catch {
            throw .writeFailed
        }
        catalog = next
    }
}
