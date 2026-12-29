import Foundation

/// Live and deterministic OS capability adapters for Apple Reminders.
@MainActor
public final class SystemReminderClock: ReminderClock {
    public init() {}
    public var nowIso: String {
        ISO8601DateFormatter().string(from: Date())
    }
    public var tomorrowIso: String {
        ISO8601DateFormatter().string(from: tomorrowDate)
    }
    public var tomorrowDate: Date {
        Date().addingTimeInterval(86_400)
    }
}

@MainActor
public final class FixedReminderClock: ReminderClock {
    public let nowIso: String
    public let tomorrowIso: String
    public let tomorrowDate: Date
    public init(nowIso: String = "2026-12-28T12:00:00Z", tomorrowIso: String = "2026-12-29T12:00:00Z") {
        self.nowIso = nowIso
        self.tomorrowIso = tomorrowIso
        self.tomorrowDate = ISO8601DateFormatter().date(from: tomorrowIso) ?? Date(timeIntervalSince1970: 1_798_545_600)
    }
}

@MainActor
public final class InMemoryReminderPersistence: ReminderPersistence {
    private var catalog: RemindersCatalog
    public var forcedSaveFailure: ReminderPersistenceSaveCatalogFailure?

    public init(
        catalog: RemindersCatalog = StebeSampleData.defaultReminders,
        forcedSaveFailure: ReminderPersistenceSaveCatalogFailure? = nil
    ) {
        self.catalog = catalog
        self.forcedSaveFailure = forcedSaveFailure
    }

    public func loadCatalog() -> RemindersCatalog { catalog }

    public func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
        if let err = forcedSaveFailure { throw err }
        self.catalog = catalog
    }
}

@MainActor
public final class FileReminderPersistence: ReminderPersistence {
    private let fileURL: URL

    public init(fileURL: URL = FileReminderPersistence.defaultURL()) {
        self.fileURL = fileURL
    }

    public nonisolated static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("StebeReminders/catalog.json")
    }

    public func loadCatalog() -> RemindersCatalog {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return StebeSampleData.defaultReminders
        }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(RemindersCatalog.self, from: data) else {
            return RemindersCatalog()
        }
        return decoded
    }

    public func saveCatalog(catalog: RemindersCatalog) async throws(ReminderPersistenceSaveCatalogFailure) {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(catalog)
            try encoded.write(to: fileURL, options: [.atomic])
        } catch {
            throw .storageFull
        }
    }
}
