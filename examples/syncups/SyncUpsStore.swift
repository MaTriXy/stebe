import Foundation
import Observation

/// Live SyncUps datastore conforming directly to the Stebe-emitted `SyncUpsStore` protocol
/// and `.proto`-generated `SyncUp`, `Meeting`, `SyncUpsData`, `Id<T>`, and `Draft<T>` types.
@MainActor
@Observable
public final class LiveSyncUpsStore: SyncUpsStore {
    private let persistence: any Persistence
    private let clock: any MeetingClock
    private let speech: any SpeechRecognizer
    private let settings: any SystemSettings
    private var catalog: SyncUpsData
    private var loadFailedDueToCorruption: Bool = false
    private var speakerIndices: [Id<SyncUp>: Int] = [:]
    private var startedEpochBySyncUp: [Id<SyncUp>: Int] = [:]
    private var endedEpochBySyncUp: [Id<SyncUp>: Int] = [:]
    private var nextIdSequence: Int = 1
    public let catalogQueue = StebeSerialQueue()

    public convenience init() {
        self.init(
            persistence: FilePersistence(),
            clock: SystemMeetingClock(),
            speech: LiveSpeechRecognizer(),
            settings: LiveSystemSettings(),
            initialData: SyncUpsData()
        )
    }

    public init(
        persistence: any Persistence,
        clock: any MeetingClock,
        speech: any SpeechRecognizer,
        settings: any SystemSettings = PreviewSystemSettings(),
        initialData: SyncUpsData = SyncUpsData()
    ) {
        self.persistence = persistence
        self.clock = clock
        self.speech = speech
        self.settings = settings
        self.catalog = initialData
    }

    public var syncUps: [SyncUp] {
        catalog.syncUps
    }

    public func syncUp(syncUpId: Id<SyncUp>) -> SyncUp {
        catalog.syncUps.first(where: { $0.id == syncUpId }) ?? SyncUp()
    }

    public func draftSyncUp(syncUpId: Id<SyncUp>?) -> Draft<SyncUp> {
        if let id = syncUpId, !id.isEmpty, let existing = catalog.syncUps.first(where: { $0.id == id }) {
            return Draft(existing)
        }
        return Draft(SyncUp(durationMinutes: 5, theme: .poppy))
    }

    public func draftAddingAttendee(draft: Draft<SyncUp>, name: String) -> Draft<SyncUp> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return draft }
        var next = draft
        var candidate = Id<Attendee>(rawValue: "attendee-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        while next.value.attendees.contains(where: { $0.id == candidate }) {
            nextIdSequence += 1
            candidate = Id<Attendee>(rawValue: "attendee-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        }
        nextIdSequence += 1
        next.value.attendees.append(Attendee(id: candidate, name: trimmed))
        next.isDirty = true
        return next
    }

    public func draftRemovingAttendee(draft: Draft<SyncUp>, attendeeId: Id<Attendee>) -> Draft<SyncUp> {
        var next = draft
        next.value.attendees.removeAll { $0.id == attendeeId }
        next.isDirty = true
        return next
    }

    public func recordingAnchorDate(syncUpId: Id<SyncUp>) -> Date {
        Date(timeIntervalSince1970: TimeInterval(recordingStartedEpochSeconds(syncUpId: syncUpId)))
    }

    public func draftMeeting(syncUpId: Id<SyncUp>) -> Draft<Meeting> {
        let su = syncUp(syncUpId: syncUpId)
        let started = startedEpochBySyncUp[syncUpId] ?? clock.nowEpochSeconds
        let recordedSeconds = max(1, clock.nowEpochSeconds - started)
        let iso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(clock.nowEpochSeconds)))
        return Draft(Meeting(
            id: Id<Meeting>(),
            syncUpId: syncUpId,
            dateIso8601: iso,
            durationSeconds: recordedSeconds,
            attendees: su.attendees,
            transcript: ""
        ))
    }

    public func recordingStartedEpochSeconds(syncUpId: Id<SyncUp>) -> Int {
        startedEpochBySyncUp[syncUpId] ?? clock.nowEpochSeconds
    }

    public func startRecording(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreStartRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        speakerIndices[syncUpId] = 0
        startedEpochBySyncUp[syncUpId] = clock.nowEpochSeconds
        endedEpochBySyncUp.removeValue(forKey: syncUpId)
    }

    public func finishRecording(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreFinishRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        if endedEpochBySyncUp[syncUpId] == nil {
            endedEpochBySyncUp[syncUpId] = clock.nowEpochSeconds
        }
    }

    public func resumeRecording(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreResumeRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        endedEpochBySyncUp.removeValue(forKey: syncUpId)
    }

    public func discardRecording(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreDiscardRecordingFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        speakerIndices.removeValue(forKey: syncUpId)
        startedEpochBySyncUp.removeValue(forKey: syncUpId)
        endedEpochBySyncUp.removeValue(forKey: syncUpId)
    }

    public func recordingElapsedSeconds(syncUpId: Id<SyncUp>) -> Int {
        guard let started = startedEpochBySyncUp[syncUpId] else { return 0 }
        return max(0, clock.nowEpochSeconds - started)
    }

    public func recordingRemainingSeconds(syncUpId: Id<SyncUp>) -> Int {
        let total = max(syncUp(syncUpId: syncUpId).durationMinutes * 60, 60)
        return max(total - recordingElapsedSeconds(syncUpId: syncUpId), 0)
    }

    public func recordingSpeakerIndex(syncUpId: Id<SyncUp>) -> Int {
        speakerIndices[syncUpId] ?? 0
    }

    public func recordingSpeakerTotal(syncUpId: Id<SyncUp>) -> Int {
        max(syncUp(syncUpId: syncUpId).attendees.count, 1)
    }

    public func recordingSpeakerName(syncUpId: Id<SyncUp>) -> String {
        let attendees = syncUp(syncUpId: syncUpId).attendees
        let idx = recordingSpeakerIndex(syncUpId: syncUpId)
        if idx >= 0 && idx < attendees.count {
            return attendees[idx].name
        }
        return attendees.first?.name ?? ""
    }

    public func recordingHasMoreSpeakers(syncUpId: Id<SyncUp>) -> Bool {
        recordingSpeakerIndex(syncUpId: syncUpId) + 1 < recordingSpeakerTotal(syncUpId: syncUpId)
    }

    public func advanceSpeaker(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreAdvanceSpeakerFailure) {
        guard catalog.syncUps.contains(where: { $0.id == syncUpId }) else {
            throw .teamRemoved
        }
        let nextIdx = recordingSpeakerIndex(syncUpId: syncUpId) + 1
        speakerIndices[syncUpId] = min(nextIdx, recordingSpeakerTotal(syncUpId: syncUpId) - 1)
    }

    public func meetings(syncUpId: Id<SyncUp>) -> [Meeting] {
        catalog.meetings.filter { $0.syncUpId == syncUpId }
    }

    public func meeting(meetingId: Id<Meeting>) -> Meeting {
        catalog.meetings.first(where: { $0.id == meetingId }) ?? Meeting()
    }

    public func load() async throws(SyncUpLoadFailure) {
        do {
            catalog = try await persistence.loadCatalog()
            loadFailedDueToCorruption = false
        } catch {
            loadFailedDueToCorruption = true
            throw error
        }
    }

    public func refresh() async throws(SyncUpsStoreRefreshFailure) {
        do {
            catalog = try await persistence.loadCatalog()
            loadFailedDueToCorruption = false
        } catch {
            loadFailedDueToCorruption = true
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
        try await settings.openAppSettings()
    }

    private func allocateSyncUpId(in data: SyncUpsData) -> Id<SyncUp> {
        var candidate = Id<SyncUp>(rawValue: "syncup-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        while data.syncUps.contains(where: { $0.id == candidate }) {
            nextIdSequence += 1
            candidate = Id<SyncUp>(rawValue: "syncup-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        }
        nextIdSequence += 1
        return candidate
    }

    private func allocateMeetingId(in data: SyncUpsData) -> Id<Meeting> {
        var candidate = Id<Meeting>(rawValue: "meeting-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        while data.meetings.contains(where: { $0.id == candidate }) {
            nextIdSequence += 1
            candidate = Id<Meeting>(rawValue: "meeting-\(clock.nowEpochSeconds)-\(nextIdSequence)")
        }
        nextIdSequence += 1
        return candidate
    }

    public func saveSyncUp(draft: Draft<SyncUp>) async throws(SyncUpWriteFailure) {
        if loadFailedDueToCorruption {
            throw .writeFailed
        }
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
                proposed.id = allocateSyncUpId(in: next)
            }
            proposed.revision = max(proposed.revision, 1)
            next.syncUps.append(proposed)
        }
        try await persistence.saveCatalog(data: next)
        catalog = next
    }

    public func deleteSyncUp(syncUpId: Id<SyncUp>) async throws(SyncUpsStoreDeleteSyncUpFailure) {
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
        if let started = startedEpochBySyncUp[proposed.syncUpId] {
            let endEpoch = endedEpochBySyncUp[proposed.syncUpId] ?? clock.nowEpochSeconds
            proposed.durationSeconds = max(1, endEpoch - started)
            proposed.dateIso8601 = ISO8601DateFormatter().string(
                from: Date(timeIntervalSince1970: TimeInterval(endEpoch))
            )
        }
        if proposed.id.isEmpty {
            proposed.id = allocateMeetingId(in: catalog)
        }
        var next = catalog
        next.meetings.append(proposed)
        do {
            try await persistence.saveCatalog(data: next)
        } catch {
            throw .writeFailed
        }
        catalog = next
        startedEpochBySyncUp.removeValue(forKey: proposed.syncUpId)
        endedEpochBySyncUp.removeValue(forKey: proposed.syncUpId)
        speakerIndices.removeValue(forKey: proposed.syncUpId)
    }

    public func deleteMeeting(meetingId: Id<Meeting>) async throws(SyncUpsStoreDeleteMeetingFailure) {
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
