import Foundation
import Observation

@MainActor
@Observable
public final class LiveFlightBoardStore: FlightBoardStore {
    public private(set) var flights: [FlightLeg]
    public init(initial: [FlightLeg] = StebeSampleData.defaultFlights.flights) { self.flights = initial }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) {}
}

@MainActor
public final class InMemoryFlightBoardStore: FlightBoardStore {
    public init() {}
    public var flights: [FlightLeg] { StebeSampleData.defaultFlights.flights }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) {}
}

@MainActor
public final class OfflineFlightBoardStore: FlightBoardStore {
    public init() {}
    public var flights: [FlightLeg] { StebeSampleData.defaultFlights.flights }
    public func refreshFlights() async throws(FlightBoardStoreRefreshFlightsFailure) { throw .offline }
}
