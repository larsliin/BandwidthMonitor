import Foundation
import SwiftData

/// Bytes transferred during one clock hour, persisted between launches.
@Model
final class HourlyUsage {
    /// Start of the hour this record covers (local calendar).
    @Attribute(.unique) var hourStart: Date
    var bytesReceived: Int64
    var bytesSent: Int64

    init(hourStart: Date, bytesReceived: Int64 = 0, bytesSent: Int64 = 0) {
        self.hourStart = hourStart
        self.bytesReceived = bytesReceived
        self.bytesSent = bytesSent
    }
}

/// A plain value used by charts and exports, decoupled from the persistence model.
nonisolated struct UsagePoint: Sendable, Identifiable, Hashable {
    let start: Date
    var bytesReceived: Int64 = 0
    var bytesSent: Int64 = 0

    var id: Date { start }
    var total: Int64 { bytesReceived + bytesSent }

    mutating func add(received: Int64, sent: Int64) {
        bytesReceived += received
        bytesSent += sent
    }
}
