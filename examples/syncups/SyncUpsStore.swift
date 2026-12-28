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
        guard !trimmed.isEmpty, (1...60).contains(proposed.durationMinutes) else {
            throw .invalidTitle
        }
        proposed.title = trimmed
        var next = catalog
        if let idx = next.syncUps.firstIndex(where: { $0.id == proposed.id && !proposed.id.isEmpty }) {
            proposed.revision = next.syncUps[idx].revision + 1
            next.syncUps[idx] = proposed
        } else {
            if proposed.id.isEmpty {
                proposed.id = "syncup-\(clock.nowEpochSeconds)-\(UUID().uuidString.prefix(8))"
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
            proposed.id = "meeting-\(clock.nowEpochSeconds)-\(UUID().uuidString.prefix(8))"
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
