import Foundation
#if canImport(Speech)
import Speech
#endif

/// Deterministic in-memory persistence seeded from StebeSampleData.defaultSyncUps.
@MainActor
public final class InMemoryPersistence: Persistence {
    private var data: SyncUpsData

    public init(seed: SyncUpsData = StebeSampleData.defaultSyncUps) {
        self.data = seed
    }

    public func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData {
        data
    }

    public func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) {
        self.data = data
    }
}

/// Deterministic failing persistence used by the `failingPersistence` appworld.
@MainActor
public final class FailingPersistence: Persistence {
    private let loadFailure: SyncUpLoadFailure
    private let saveFailure: SyncUpWriteFailure

    public init(
        loadFailure: SyncUpLoadFailure = .unreadable,
        saveFailure: SyncUpWriteFailure = .storageFull
    ) {
        self.loadFailure = loadFailure
        self.saveFailure = saveFailure
    }

    public func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData {
        throw loadFailure
    }

    public func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) {
        throw saveFailure
    }
}

/// Atomic JSON file persistence under Application Support (or an injected URL for tests).
@MainActor
public final class FilePersistence: Persistence {
    private let fileURL: URL

    public init(fileURL: URL = FilePersistence.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public nonisolated static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("SyncUps/syncups.json", isDirectory: false)
    }

    public func loadCatalog() async throws(SyncUpLoadFailure) -> SyncUpsData {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SyncUpsData()
        }
        let raw: Data
        do {
            raw = try Data(contentsOf: fileURL)
        } catch {
            throw .unreadable
        }
        do {
            return try JSONDecoder().decode(SyncUpsData.self, from: raw)
        } catch {
            throw .corruptFile
        }
    }

    public func saveCatalog(data: SyncUpsData) async throws(SyncUpWriteFailure) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(data)
            try encoded.write(to: fileURL, options: [.atomic])
        } catch {
            let nsError = error as NSError
            if (nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC))
                || (nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError) {
                throw .storageFull
            }
            throw .writeFailed
        }
    }
}

@MainActor
public final class SystemMeetingClock: MeetingClock {
    public init() {}
    public var nowEpochSeconds: Int { Int(Date().timeIntervalSince1970) }
}

@MainActor
public final class FixedMeetingClock: MeetingClock {
    public let nowEpochSeconds: Int
    public init(seconds: Int = 1_797_840_000) { self.nowEpochSeconds = seconds }
}

@MainActor
public final class ScriptedSpeechRecognizer: SpeechRecognizer {
    private let mode: Result<SpeechAuthStatus, SpeechPermission>
    public init(result: Result<SpeechAuthStatus, SpeechPermission> = .success(.authorized)) {
        self.mode = result
    }
    public func permission() async throws(SpeechPermission) -> SpeechAuthStatus {
        try mode.get()
    }
}

@MainActor
public final class LiveSpeechRecognizer: SpeechRecognizer {
    public init() {}
    public func permission() async throws(SpeechPermission) -> SpeechAuthStatus {
        #if canImport(Speech)
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        switch status {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied: throw .denied
        case .restricted: throw .restricted
        @unknown default: throw .denied
        }
        #else
        throw .restricted
        #endif
    }
}

/// Preview datastore wired directly to `StebeSampleData.defaultSyncUps`.
@MainActor
public final class InMemorySyncUpsStore: SyncUpsStore {
    private let backing: LiveSyncUpsStore

    public init(seed: SyncUpsData = StebeSampleData.defaultSyncUps) {
        self.backing = LiveSyncUpsStore(
            persistence: InMemoryPersistence(seed: seed),
            clock: FixedMeetingClock(),
            speech: ScriptedSpeechRecognizer(),
            initialData: SyncUpsData()
        )
    }

    public var syncUps: [SyncUp] { backing.syncUps }
    public func syncUp(syncUpId: String) -> SyncUp { backing.syncUp(syncUpId: syncUpId) }
    public func draftSyncUp(syncUpId: String) -> Draft<SyncUp> { backing.draftSyncUp(syncUpId: syncUpId) }
    public func draftMeeting(syncUpId: String) -> Draft<Meeting> { backing.draftMeeting(syncUpId: syncUpId) }
    public func recordingStartedEpochSeconds(syncUpId: String) -> Int { backing.recordingStartedEpochSeconds(syncUpId: syncUpId) }
    public func recordingElapsedSeconds(syncUpId: String) -> Int { backing.recordingElapsedSeconds(syncUpId: syncUpId) }
    public func recordingRemainingSeconds(syncUpId: String) -> Int { backing.recordingRemainingSeconds(syncUpId: syncUpId) }
    public func recordingSpeakerIndex(syncUpId: String) -> Int { backing.recordingSpeakerIndex(syncUpId: syncUpId) }
    public func recordingSpeakerTotal(syncUpId: String) -> Int { backing.recordingSpeakerTotal(syncUpId: syncUpId) }
    public func recordingHasMoreSpeakers(syncUpId: String) -> Bool { backing.recordingHasMoreSpeakers(syncUpId: syncUpId) }
    public func meetings(syncUpId: String) -> [Meeting] { backing.meetings(syncUpId: syncUpId) }
    public func meeting(meetingId: String) -> Meeting { backing.meeting(meetingId: meetingId) }
    public func load() async throws(SyncUpLoadFailure) { try await backing.load() }
    public func refresh() async throws(SyncUpsStoreRefreshFailure) { try await backing.refresh() }
    public func requestSpeechPermission() async throws(SyncUpsStoreRequestSpeechPermissionFailure) { try await backing.requestSpeechPermission() }
    public func openSettings() async throws(SettingsFailure) { try await backing.openSettings() }
    public func startRecording(syncUpId: String) async throws(SyncUpsStoreStartRecordingFailure) { try await backing.startRecording(syncUpId: syncUpId) }
    public func discardRecording(syncUpId: String) async throws(SyncUpsStoreDiscardRecordingFailure) { try await backing.discardRecording(syncUpId: syncUpId) }
    public func advanceSpeaker(syncUpId: String) async throws(SyncUpsStoreAdvanceSpeakerFailure) { try await backing.advanceSpeaker(syncUpId: syncUpId) }
    public func saveSyncUp(draft: Draft<SyncUp>) async throws(SyncUpWriteFailure) { try await backing.saveSyncUp(draft: draft) }
    public func deleteSyncUp(syncUpId: String) async throws(SyncUpsStoreDeleteSyncUpFailure) { try await backing.deleteSyncUp(syncUpId: syncUpId) }
    public func appendMeeting(draft: Draft<Meeting>) async throws(MeetingWriteFailure) { try await backing.appendMeeting(draft: draft) }
    public func deleteMeeting(meetingId: String) async throws(SyncUpsStoreDeleteMeetingFailure) { try await backing.deleteMeeting(meetingId: meetingId) }
}

/// Failing-persistence datastore for deterministic failure-recovery testing.
@MainActor
public final class FailingSyncUpsStore: SyncUpsStore {
    private let backing: LiveSyncUpsStore

    public init(
        loadFailure: SyncUpLoadFailure = .unreadable,
        saveFailure: SyncUpWriteFailure = .storageFull
    ) {
        self.backing = LiveSyncUpsStore(
            persistence: FailingPersistence(loadFailure: loadFailure, saveFailure: saveFailure),
            clock: FixedMeetingClock(),
            speech: ScriptedSpeechRecognizer(result: .failure(.denied))
        )
    }

    public var syncUps: [SyncUp] { backing.syncUps }
    public func syncUp(syncUpId: String) -> SyncUp { backing.syncUp(syncUpId: syncUpId) }
    public func draftSyncUp(syncUpId: String) -> Draft<SyncUp> { backing.draftSyncUp(syncUpId: syncUpId) }
    public func draftMeeting(syncUpId: String) -> Draft<Meeting> { backing.draftMeeting(syncUpId: syncUpId) }
    public func recordingStartedEpochSeconds(syncUpId: String) -> Int { backing.recordingStartedEpochSeconds(syncUpId: syncUpId) }
    public func recordingElapsedSeconds(syncUpId: String) -> Int { backing.recordingElapsedSeconds(syncUpId: syncUpId) }
    public func recordingRemainingSeconds(syncUpId: String) -> Int { backing.recordingRemainingSeconds(syncUpId: syncUpId) }
    public func recordingSpeakerIndex(syncUpId: String) -> Int { backing.recordingSpeakerIndex(syncUpId: syncUpId) }
    public func recordingSpeakerTotal(syncUpId: String) -> Int { backing.recordingSpeakerTotal(syncUpId: syncUpId) }
    public func recordingHasMoreSpeakers(syncUpId: String) -> Bool { backing.recordingHasMoreSpeakers(syncUpId: syncUpId) }
    public func meetings(syncUpId: String) -> [Meeting] { backing.meetings(syncUpId: syncUpId) }
    public func meeting(meetingId: String) -> Meeting { backing.meeting(meetingId: meetingId) }
    public func load() async throws(SyncUpLoadFailure) { try await backing.load() }
    public func refresh() async throws(SyncUpsStoreRefreshFailure) { try await backing.refresh() }
    public func requestSpeechPermission() async throws(SyncUpsStoreRequestSpeechPermissionFailure) { try await backing.requestSpeechPermission() }
    public func openSettings() async throws(SettingsFailure) { try await backing.openSettings() }
    public func startRecording(syncUpId: String) async throws(SyncUpsStoreStartRecordingFailure) { try await backing.startRecording(syncUpId: syncUpId) }
    public func discardRecording(syncUpId: String) async throws(SyncUpsStoreDiscardRecordingFailure) { try await backing.discardRecording(syncUpId: syncUpId) }
    public func advanceSpeaker(syncUpId: String) async throws(SyncUpsStoreAdvanceSpeakerFailure) { try await backing.advanceSpeaker(syncUpId: syncUpId) }
    public func saveSyncUp(draft: Draft<SyncUp>) async throws(SyncUpWriteFailure) { try await backing.saveSyncUp(draft: draft) }
    public func deleteSyncUp(syncUpId: String) async throws(SyncUpsStoreDeleteSyncUpFailure) { try await backing.deleteSyncUp(syncUpId: syncUpId) }
    public func appendMeeting(draft: Draft<Meeting>) async throws(MeetingWriteFailure) { try await backing.appendMeeting(draft: draft) }
    public func deleteMeeting(meetingId: String) async throws(SyncUpsStoreDeleteMeetingFailure) { try await backing.deleteMeeting(meetingId: meetingId) }
}
