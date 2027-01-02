import ActivityKit
import Foundation

struct TripActivity: ActivityAttributes {
    let tripID: UUID
    let stopID: UUID

    struct ContentState: Codable, Hashable {
        let title: String
        let startedAt: Date
        let departure: Date
    }
}
