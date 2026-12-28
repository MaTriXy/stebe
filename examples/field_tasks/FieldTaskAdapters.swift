import Foundation

@MainActor
public final class SystemFieldTaskClock: FieldTaskClock {
    public init() {}
    public var nowEpochSeconds: Int { Int(Date().timeIntervalSince1970) }
}

@MainActor
public final class FixedFieldTaskClock: FieldTaskClock {
    public init() {}
    public var nowEpochSeconds: Int { 1_800_000_000 }
}
