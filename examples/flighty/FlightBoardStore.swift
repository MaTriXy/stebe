import Foundation
import Observation

@MainActor
@Observable
public final class LiveFlightBoardStore: FlightBoardStore {
    public private(set) var flights: [FlightLeg]
    public private(set) var refreshCount: Int = 0
    public init(initial: [FlightLeg] = StebeSampleData.defaultFlights.flights) { self.flights = initial }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) {
        refreshCount += 1
        flights = flights.sorted { $0.code < $1.code }
    }
}

@MainActor
public final class InMemoryFlightBoardStore: FlightBoardStore {
    private let backing = LiveFlightBoardStore()
    public init() {}
    public var flights: [FlightLeg] { backing.flights }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) {
        try await backing.refreshFlights()
    }
}

@MainActor
public final class OfflineFlightBoardStore: FlightBoardStore {
    public init() {}
    public var flights: [FlightLeg] { StebeSampleData.defaultFlights.flights }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) { throw .offline }
}
