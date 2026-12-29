import Foundation
import Observation
import SwiftData

/// Persists hourly transfer totals with SwiftData.
///
/// Byte counts are accumulated in memory and written in batches (every minute, on sleep,
/// and on quit) so continuous monitoring doesn't cause constant disk writes.
@Observable
final class UsageStore {
    /// Bytes recorded since the last flush, keyed by hour start.
    private var pending: [Date: UsagePoint] = [:]
    /// Incremented whenever persisted data changes, so views can re-query.
    private(set) var revision = 0
    /// Persisted totals for today (excluding `pending`), cached to avoid fetching every tick.
    private var persistedToday = UsagePoint(start: .distantPast)

    @ObservationIgnored private let container: ModelContainer?
    @ObservationIgnored private var context: ModelContext? { container?.mainContext }
    @ObservationIgnored private let calendar = Calendar.current
    @ObservationIgnored private var lastFlush = Date.now
    @ObservationIgnored private let log: DiagnosticLog

    static let flushInterval: TimeInterval = 60

    init(log: DiagnosticLog) {
        self.log = log
        do {
            container = try ModelContainer(for: HourlyUsage.self)
        } catch {
            log.error("Could not open usage store: \(error.localizedDescription)")
            container = try? ModelContainer(for: HourlyUsage.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        refreshTodayCache()
    }

    // MARK: - Recording

    func record(received: UInt64, sent: UInt64, at date: Date) {
        guard received > 0 || sent > 0 else { return }
        let hour = hourStart(for: date)
        pending[hour, default: UsagePoint(start: hour)].add(received: Int64(clamping: received), sent: Int64(clamping: sent))

        if date.timeIntervalSince(lastFlush) >= Self.flushInterval {
            flush()
        }
    }

    /// Writes pending totals to disk.
    func flush() {
        lastFlush = .now
        guard !pending.isEmpty, let context else { return }

        for point in pending.values {
            let hour = point.start
            var descriptor = FetchDescriptor<HourlyUsage>(predicate: #Predicate { $0.hourStart == hour })
            descriptor.fetchLimit = 1
            if let existing = try? context.fetch(descriptor).first {
                existing.bytesReceived += point.bytesReceived
                existing.bytesSent += point.bytesSent
            } else {
                context.insert(HourlyUsage(hourStart: hour, bytesReceived: point.bytesReceived, bytesSent: point.bytesSent))
            }
        }

        do {
            try context.save()
            pending.removeAll()
            log.debug("Flushed usage records")
        } catch {
            log.error("Failed to save usage: \(error.localizedDescription)")
        }
        refreshTodayCache()
        revision += 1
    }

    // MARK: - Queries

    /// Today's totals including unsaved data.
    var today: UsagePoint {
        let start = calendar.startOfDay(for: .now)
        var result = persistedToday.start == start ? persistedToday : UsagePoint(start: start)
        for point in pending.values where point.start >= start {
            result.add(received: point.bytesReceived, sent: point.bytesSent)
        }
        return result
    }

    /// Hourly points within `interval`, merged with unsaved data. Hours without traffic are omitted.
    func hourlyPoints(in interval: DateInterval) -> [UsagePoint] {
        var byHour: [Date: UsagePoint] = [:]
        let start = interval.start
        let end = interval.end
        if let context {
            let descriptor = FetchDescriptor<HourlyUsage>(
                predicate: #Predicate { $0.hourStart >= start && $0.hourStart < end },
                sortBy: [SortDescriptor(\.hourStart)]
            )
            for record in (try? context.fetch(descriptor)) ?? [] {
                byHour[record.hourStart] = UsagePoint(start: record.hourStart, bytesReceived: record.bytesReceived, bytesSent: record.bytesSent)
            }
        }
        for point in pending.values where point.start >= start && point.start < end {
            byHour[point.start, default: UsagePoint(start: point.start)].add(received: point.bytesReceived, sent: point.bytesSent)
        }
        return byHour.values.sorted { $0.start < $1.start }
    }

    /// Points aggregated by `component` (`.day` or `.month`) for every period in `interval`, including empty ones.
    func points(in interval: DateInterval, by component: Calendar.Component) -> [UsagePoint] {
        var buckets: [Date: UsagePoint] = [:]
        var cursor = calendar.dateInterval(of: component, for: interval.start)?.start ?? interval.start
        while cursor < interval.end {
            buckets[cursor] = UsagePoint(start: cursor)
            guard let next = calendar.date(byAdding: component, value: 1, to: cursor) else { break }
            cursor = next
        }
        for point in hourlyPoints(in: interval) {
            guard let key = calendar.dateInterval(of: component, for: point.start)?.start else { continue }
            buckets[key, default: UsagePoint(start: key)].add(received: point.bytesReceived, sent: point.bytesSent)
        }
        return buckets.values.sorted { $0.start < $1.start }
    }

    /// The earliest recorded hour, if any.
    var firstRecordDate: Date? {
        guard let context else { return nil }
        var descriptor = FetchDescriptor<HourlyUsage>(sortBy: [SortDescriptor(\.hourStart)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor).first)?.hourStart
    }

    // MARK: - Maintenance

    /// Deletes records older than the retention period.
    func applyRetention(_ retention: RetentionPeriod) {
        guard retention != .forever, let context,
              let cutoff = calendar.date(byAdding: .day, value: -retention.rawValue, to: calendar.startOfDay(for: .now))
        else { return }
        do {
            try context.delete(model: HourlyUsage.self, where: #Predicate { $0.hourStart < cutoff })
            try context.save()
            revision += 1
            log.info("Applied retention of \(retention.rawValue) days")
        } catch {
            log.error("Retention cleanup failed: \(error.localizedDescription)")
        }
    }

    /// Removes all persisted and pending history.
    func clearAll() {
        pending.removeAll()
        guard let context else { return }
        do {
            try context.delete(model: HourlyUsage.self)
            try context.save()
        } catch {
            log.error("Clearing history failed: \(error.localizedDescription)")
        }
        refreshTodayCache()
        revision += 1
    }

    /// CSV of all hourly records: ISO 8601 hour start, bytes received, bytes sent.
    func exportCSV() -> String {
        flush()
        let all = hourlyPoints(in: DateInterval(start: .distantPast, end: .distantFuture))
        let formatter = ISO8601DateFormatter()
        var lines = ["hour_start,bytes_received,bytes_sent"]
        lines.reserveCapacity(all.count + 1)
        for point in all {
            lines.append("\(formatter.string(from: point.start)),\(point.bytesReceived),\(point.bytesSent)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Helpers

    private func hourStart(for date: Date) -> Date {
        calendar.dateInterval(of: .hour, for: date)?.start ?? date
    }

    private func refreshTodayCache() {
        let start = calendar.startOfDay(for: .now)
        guard let context, let end = calendar.date(byAdding: .day, value: 1, to: start) else { return }
        let descriptor = FetchDescriptor<HourlyUsage>(predicate: #Predicate { $0.hourStart >= start && $0.hourStart < end })
        let records = (try? context.fetch(descriptor)) ?? []
        persistedToday = UsagePoint(
            start: start,
            bytesReceived: records.reduce(0) { $0 + $1.bytesReceived },
            bytesSent: records.reduce(0) { $0 + $1.bytesSent }
        )
    }
}
