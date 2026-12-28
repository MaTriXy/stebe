import Foundation
#if canImport(Speech)
import Speech
#endif

/// Deterministic in-memory persistence seeded with validated fixture data.
public actor InMemoryPersistence: PersistenceCapability {
    private var data: SyncUpsData

    public init(seed: SyncUpsData = SyncUpsData()) {
        self.data = seed
    }

    public func loadSyncUps() async -> Result<SyncUpsData, SyncUpLoadFailure> {
        .success(data)
    }

    public func saveSyncUps(_ data: SyncUpsData) async -> Result<Void, SyncUpWriteFailure> {
        self.data = data
        return .success(())
    }
}

/// Deterministic failing persistence used by the failingPersistence appworld.
public actor FailingPersistence: PersistenceCapability {
    private let loadFailure: SyncUpLoadFailure
    private let saveFailure: SyncUpWriteFailure

    public init(
        loadFailure: SyncUpLoadFailure = .corruptFile,
        saveFailure: SyncUpWriteFailure = .writeFailed
    ) {
        self.loadFailure = loadFailure
        self.saveFailure = saveFailure
    }

    public func loadSyncUps() async -> Result<SyncUpsData, SyncUpLoadFailure> {
        .failure(loadFailure)
    }

    public func saveSyncUps(_ data: SyncUpsData) async -> Result<Void, SyncUpWriteFailure> {
        .failure(saveFailure)
    }
}

/// Atomic JSON file persistence under Application Support.
public actor FilePersistence: PersistenceCapability {
    private let fileURL: URL

    public init(fileURL: URL = FilePersistence.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("SyncUps/syncups.json", isDirectory: false)
    }

    public func loadSyncUps() async -> Result<SyncUpsData, SyncUpLoadFailure> {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .success(SyncUpsData())
        }
        let raw: Data
        do {
            raw = try Data(contentsOf: fileURL)
        } catch {
            return .failure(.unreadable)
        }
        do {
            let decoded = try JSONDecoder().decode(SyncUpsData.self, from: raw)
            return .success(decoded)
        } catch {
            return .failure(.corruptFile)
        }
    }

    public func saveSyncUps(_ data: SyncUpsData) async -> Result<Void, SyncUpWriteFailure> {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(data)
            try encoded.write(to: fileURL, options: [.atomic])
            return .success(())
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC) {
                return .failure(.storageFull)
            }
            if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError {
                return .failure(.storageFull)
            }
            return .failure(.writeFailed)
        }
    }
}

/// Wall-clock MeetingClock capability backed by the system clock.
public struct SystemMeetingClock: MeetingClockCapability {
    public init() {}

    public func nowEpochSeconds() -> Int {
        Int(Date().timeIntervalSince1970)
    }
}

/// Deterministic fixed clock for preview and test worlds.
public struct FixedMeetingClock: MeetingClockCapability {
    private let seconds: Int

    public init(seconds: Int = 1_797_840_000) {
        self.seconds = seconds
    }

    public func nowEpochSeconds() -> Int {
        seconds
    }
}

/// Deterministic scripted speech permission adapter for preview worlds.
public struct ScriptedSpeechRecognizer: SpeechRecognizerCapability {
    private let result: Result<SpeechAuthStatus, SpeechPermission>

    public init(result: Result<SpeechAuthStatus, SpeechPermission> = .success(.authorized)) {
        self.result = result
    }

    public func permission() async -> Result<SpeechAuthStatus, SpeechPermission> {
        result
    }
}

/// Live speech authorization adapter using the Speech framework.
public struct LiveSpeechRecognizer: SpeechRecognizerCapability {
    public init() {}

    public func permission() async -> Result<SpeechAuthStatus, SpeechPermission> {
        #if canImport(Speech)
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { authorization in
                continuation.resume(returning: authorization)
            }
        }
        switch status {
        case .authorized:
            return .success(.authorized)
        case .denied:
            return .failure(.denied)
        case .restricted:
            return .failure(.restricted)
        case .notDetermined:
            return .success(.notDetermined)
        @unknown default:
            return .failure(.denied)
        }
        #else
        return .failure(.restricted)
        #endif
    }
}

/// Preview datastore seeded from the validated .textproto fixture.
public actor InMemorySyncUpsStore: SyncUpsStoreProtocol {
    private let backing: LiveSyncUpsStore

    public init(seed: SyncUpsData = SyncUpsData()) {
        self.backing = LiveSyncUpsStore(
            persistence: InMemoryPersistence(seed: seed),
            clock: FixedMeetingClock(),
            speech: ScriptedSpeechRecognizer(),
            initialData: seed
        )
    }

    public func syncUps() async -> [SyncUp] {
        await backing.syncUps()
    }

    public func meetings(syncUpId: String) async -> [Meeting] {
        await backing.meetings(syncUpId: syncUpId)
    }

    public func load() async -> Result<Void, SyncUpLoadFailure> {
        await backing.load()
    }

    public func refresh() async -> Result<Void, RefreshFailure> {
        await backing.refresh()
    }

    public func requestSpeechPermission() async -> Result<SpeechAuthStatus, SpeechPermissionRequestFailure> {
        await backing.requestSpeechPermission()
    }

    public func openSettings() async -> Result<Void, SettingsFailure> {
        await backing.openSettings()
    }

    public func saveSyncUp(_ draft: Draft<SyncUp>) async -> Result<SyncUp, SyncUpWriteFailure> {
        await backing.saveSyncUp(draft)
    }

    public func deleteSyncUp(syncUpId: String) async -> Result<Void, DeleteSyncUpFailure> {
        await backing.deleteSyncUp(syncUpId: syncUpId)
    }

    public func appendMeeting(_ draft: Draft<Meeting>) async -> Result<Meeting, MeetingWriteFailure> {
        await backing.appendMeeting(draft)
    }

    public func deleteMeeting(meetingId: String) async -> Result<Void, DeleteMeetingFailure> {
        await backing.deleteMeeting(meetingId: meetingId)
    }
}

/// Failing-persistence datastore for deterministic write/load error worlds.
public actor FailingSyncUpsStore: SyncUpsStoreProtocol {
    private let backing: LiveSyncUpsStore

    public init() {
        self.backing = LiveSyncUpsStore(
            persistence: FailingPersistence(),
            clock: FixedMeetingClock(),
            speech: ScriptedSpeechRecognizer()
        )
    }

    public func syncUps() async -> [SyncUp] {
        await backing.syncUps()
    }

    public func meetings(syncUpId: String) async -> [Meeting] {
        await backing.meetings(syncUpId: syncUpId)
    }

    public func load() async -> Result<Void, SyncUpLoadFailure> {
        await backing.load()
    }

    public func refresh() async -> Result<Void, RefreshFailure> {
        await backing.refresh()
    }

    public func requestSpeechPermission() async -> Result<SpeechAuthStatus, SpeechPermissionRequestFailure> {
        await backing.requestSpeechPermission()
    }

    public func openSettings() async -> Result<Void, SettingsFailure> {
        await backing.openSettings()
    }

    public func saveSyncUp(_ draft: Draft<SyncUp>) async -> Result<SyncUp, SyncUpWriteFailure> {
        await backing.saveSyncUp(draft)
    }

    public func deleteSyncUp(syncUpId: String) async -> Result<Void, DeleteSyncUpFailure> {
        await backing.deleteSyncUp(syncUpId: syncUpId)
    }

    public func appendMeeting(_ draft: Draft<Meeting>) async -> Result<Meeting, MeetingWriteFailure> {
        await backing.appendMeeting(draft)
    }

    public func deleteMeeting(meetingId: String) async -> Result<Void, DeleteMeetingFailure> {
        await backing.deleteMeeting(meetingId: meetingId)
    }
}
