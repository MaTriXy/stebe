import Foundation

/// Domain theme for a sync-up, matching `syncups.proto`.
public enum SyncUpTheme: String, Codable, CaseIterable, Sendable {
    case poppy
    case navy
    case teal
}

/// Speech authorization state matching `syncups.proto`.
public enum SpeechAuthStatus: String, Codable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

/// Attendee value embedded in a sync-up or archived meeting.
public struct Attendee: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Persisted sync-up record matching `SyncUp` in `syncups.proto`.
public struct SyncUp: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var revision: UInt64
    public var title: String
    public var durationMinutes: Int
    public var theme: SyncUpTheme
    public var attendees: [Attendee]

    public init(
        id: String,
        revision: UInt64,
        title: String,
        durationMinutes: Int,
        theme: SyncUpTheme,
        attendees: [Attendee]
    ) {
        self.id = id
        self.revision = revision
        self.title = title
        self.durationMinutes = durationMinutes
        self.theme = theme
        self.attendees = attendees
    }
}

/// Archived meeting record matching `Meeting` in `syncups.proto`.
public struct Meeting: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let syncUpId: String
    public let dateISO8601: String
    public let durationSeconds: Int
    public let attendees: [Attendee]
    public let transcript: String

    public init(
        id: String,
        syncUpId: String,
        dateISO8601: String,
        durationSeconds: Int,
        attendees: [Attendee],
        transcript: String
    ) {
        self.id = id
        self.syncUpId = syncUpId
        self.dateISO8601 = dateISO8601
        self.durationSeconds = durationSeconds
        self.attendees = attendees
        self.transcript = transcript
    }
}

/// Root persisted fixture matching `SyncUpsData` in `syncups.proto`.
public struct SyncUpsData: Codable, Equatable, Sendable {
    public var syncUps: [SyncUp]
    public var meetings: [Meeting]

    public init(syncUps: [SyncUp] = [], meetings: [Meeting] = []) {
        self.syncUps = syncUps
        self.meetings = meetings
    }
}

/// Affine form lease: a new or editing draft is committed or discarded exactly once.
public struct Draft<Value: Equatable & Sendable>: Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        case new
        case existing
    }

    public let origin: Origin
    public let original: Value?
    public var proposed: Value
    private var discharged: Bool

    public init(new value: Value) {
        self.origin = .new
        self.original = nil
        self.proposed = value
        self.discharged = false
    }

    public init(editing value: Value) {
        self.origin = .existing
        self.original = value
        self.proposed = value
        self.discharged = false
    }

    public var isDischarged: Bool {
        discharged
    }

    public mutating func commit() -> Value? {
        guard !discharged else { return nil }
        discharged = true
        return proposed
    }

    public mutating func discard() {
        guard !discharged else { return }
        discharged = true
        if let original {
            proposed = original
        }
    }
}

/// Closed load failure enum for reading persisted sync-ups.
public enum SyncUpLoadFailure: Error, Equatable, Sendable {
    case unreadable
    case corruptFile
}

/// Closed write failure enum for saving sync-ups.
public enum SyncUpWriteFailure: Error, Equatable, Sendable {
    case storageFull
    case invalidTitle
    case writeFailed
}

/// Closed write failure enum for saving recorded meetings.
public enum MeetingWriteFailure: Error, Equatable, Sendable {
    case teamRemoved
    case writeFailed
}

/// Closed speech recognition authorization failure enum.
public enum SpeechPermission: Error, Equatable, Sendable {
    case denied
    case restricted
}

/// Closed settings capability failure enum.
public enum SettingsFailure: Error, Equatable, Sendable {
    case unavailable
}

/// Inline narrowable refresh failure set for the sync-up datastore.
public enum RefreshFailure: Error, Equatable, Sendable {
    case offline
    case timeout
}

/// Inline narrowable speech permission request failure set.
public enum SpeechPermissionRequestFailure: Error, Equatable, Sendable {
    case denied
    case restricted
}

/// Inline narrowable delete-sync-up failure set.
public enum DeleteSyncUpFailure: Error, Equatable, Sendable {
    case alreadyRemoved
    case writeFailed
}

/// Inline narrowable delete-meeting failure set.
public enum DeleteMeetingFailure: Error, Equatable, Sendable {
    case alreadyRemoved
    case writeFailed
}

/// External persistence capability for the sync-up catalogue.
public protocol PersistenceCapability: Sendable {
    func loadSyncUps() async -> Result<SyncUpsData, SyncUpLoadFailure>
    func saveSyncUps(_ data: SyncUpsData) async -> Result<Void, SyncUpWriteFailure>
}

/// External deterministic clock capability driving meeting timers.
public protocol MeetingClockCapability: Sendable {
    func nowEpochSeconds() -> Int
}

/// External speech recognition authorization capability.
public protocol SpeechRecognizerCapability: Sendable {
    func permission() async -> Result<SpeechAuthStatus, SpeechPermission>
}

/// Observable sync-up datastore contract shared with Stebe screenflows.
public protocol SyncUpsStoreProtocol: Sendable {
    func syncUps() async -> [SyncUp]
    func meetings(syncUpId: String) async -> [Meeting]
    func load() async -> Result<Void, SyncUpLoadFailure>
    func refresh() async -> Result<Void, RefreshFailure>
    func requestSpeechPermission() async -> Result<SpeechAuthStatus, SpeechPermissionRequestFailure>
    func openSettings() async -> Result<Void, SettingsFailure>
    func saveSyncUp(_ draft: Draft<SyncUp>) async -> Result<SyncUp, SyncUpWriteFailure>
    func deleteSyncUp(syncUpId: String) async -> Result<Void, DeleteSyncUpFailure>
    func appendMeeting(_ draft: Draft<Meeting>) async -> Result<Meeting, MeetingWriteFailure>
    func deleteMeeting(meetingId: String) async -> Result<Void, DeleteMeetingFailure>
}

/// Live store implementation owning atomic persistence, validation, and meeting archives.
public actor LiveSyncUpsStore: SyncUpsStoreProtocol {
    private let persistence: any PersistenceCapability
    private let clock: any MeetingClockCapability
    private let speech: any SpeechRecognizerCapability
    private let openSettingsHandler: @Sendable () async -> Result<Void, SettingsFailure>
    private var data: SyncUpsData

    public init(
        persistence: any PersistenceCapability,
        clock: any MeetingClockCapability,
        speech: any SpeechRecognizerCapability,
        initialData: SyncUpsData = SyncUpsData(),
        openSettings: @escaping @Sendable () async -> Result<Void, SettingsFailure> = { .failure(.unavailable) }
    ) {
        self.persistence = persistence
        self.clock = clock
        self.speech = speech
        self.openSettingsHandler = openSettings
        self.data = initialData
    }

    public func syncUps() async -> [SyncUp] {
        data.syncUps
    }

    public func meetings(syncUpId: String) async -> [Meeting] {
        data.meetings.filter { $0.syncUpId == syncUpId }
    }

    public func load() async -> Result<Void, SyncUpLoadFailure> {
        switch await persistence.loadSyncUps() {
        case .success(let loaded):
            data = loaded
            return .success(())
        case .failure(let failure):
            return .failure(failure)
        }
    }

    public func refresh() async -> Result<Void, RefreshFailure> {
        switch await persistence.loadSyncUps() {
        case .success(let loaded):
            data = loaded
            return .success(())
        case .failure(.unreadable):
            return .failure(.offline)
        case .failure(.corruptFile):
            return .failure(.timeout)
        }
    }

    public func requestSpeechPermission() async -> Result<SpeechAuthStatus, SpeechPermissionRequestFailure> {
        switch await speech.permission() {
        case .success(let status):
            return .success(status)
        case .failure(.denied):
            return .failure(.denied)
        case .failure(.restricted):
            return .failure(.restricted)
        }
    }

    public func openSettings() async -> Result<Void, SettingsFailure> {
        await openSettingsHandler()
    }

    public func saveSyncUp(_ draft: Draft<SyncUp>) async -> Result<SyncUp, SyncUpWriteFailure> {
        var lease = draft
        guard var proposed = lease.commit() else {
            return .failure(.writeFailed)
        }
        let trimmedTitle = proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return .failure(.invalidTitle)
        }
        proposed.title = trimmedTitle
        guard (1...30).contains(proposed.durationMinutes) else {
            return .failure(.invalidTitle)
        }

        var next = data
        let saved: SyncUp
        if let index = next.syncUps.firstIndex(where: { $0.id == proposed.id }) {
            let current = next.syncUps[index]
            proposed.revision = current.revision + 1
            next.syncUps[index] = proposed
            saved = proposed
        } else {
            if proposed.id.isEmpty {
                proposed = SyncUp(
                    id: makeID(prefix: "syncup"),
                    revision: 1,
                    title: proposed.title,
                    durationMinutes: proposed.durationMinutes,
                    theme: proposed.theme,
                    attendees: proposed.attendees
                )
            } else {
                proposed.revision = max(proposed.revision, 1)
            }
            next.syncUps.append(proposed)
            saved = proposed
        }

        switch await persistence.saveSyncUps(next) {
        case .success:
            data = next
            return .success(saved)
        case .failure(let failure):
            return .failure(failure)
        }
    }

    public func deleteSyncUp(syncUpId: String) async -> Result<Void, DeleteSyncUpFailure> {
        guard data.syncUps.contains(where: { $0.id == syncUpId }) else {
            return .failure(.alreadyRemoved)
        }
        var next = data
        next.syncUps.removeAll { $0.id == syncUpId }
        next.meetings.removeAll { $0.syncUpId == syncUpId }
        switch await persistence.saveSyncUps(next) {
        case .success:
            data = next
            return .success(())
        case .failure:
            return .failure(.writeFailed)
        }
    }

    public func appendMeeting(_ draft: Draft<Meeting>) async -> Result<Meeting, MeetingWriteFailure> {
        var lease = draft
        guard var proposed = lease.commit() else {
            return .failure(.writeFailed)
        }
        guard data.syncUps.contains(where: { $0.id == proposed.syncUpId }) else {
            return .failure(.teamRemoved)
        }
        if proposed.id.isEmpty {
            proposed = Meeting(
                id: makeID(prefix: "meeting"),
                syncUpId: proposed.syncUpId,
                dateISO8601: proposed.dateISO8601,
                durationSeconds: proposed.durationSeconds,
                attendees: proposed.attendees,
                transcript: proposed.transcript
            )
        }
        var next = data
        next.meetings.append(proposed)
        switch await persistence.saveSyncUps(next) {
        case .success:
            data = next
            return .success(proposed)
        case .failure:
            return .failure(.writeFailed)
        }
    }

    public func deleteMeeting(meetingId: String) async -> Result<Void, DeleteMeetingFailure> {
        guard data.meetings.contains(where: { $0.id == meetingId }) else {
            return .failure(.alreadyRemoved)
        }
        var next = data
        next.meetings.removeAll { $0.id == meetingId }
        switch await persistence.saveSyncUps(next) {
        case .success:
            data = next
            return .success(())
        case .failure:
            return .failure(.writeFailed)
        }
    }

    private func makeID(prefix: String) -> String {
        "\(prefix)-\(clock.nowEpochSeconds())-\(UUID().uuidString.prefix(8))"
    }
}
