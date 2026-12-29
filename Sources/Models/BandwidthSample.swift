import Foundation

/// Throughput measured over one sampling period (or the average of several, once aggregated).
nonisolated struct BandwidthSample: Sendable, Identifiable, Hashable {
    /// End of the measured period.
    let date: Date
    /// Download rate in bytes per second.
    let bytesInPerSecond: Double
    /// Upload rate in bytes per second.
    let bytesOutPerSecond: Double

    var id: Date { date }

    static func zero(at date: Date) -> BandwidthSample {
        BandwidthSample(date: date, bytesInPerSecond: 0, bytesOutPerSecond: 0)
    }
}

extension Array where Element == BandwidthSample {
    /// Averages samples into fixed-width time buckets so charts never draw more points than needed.
    ///
    /// - Parameters:
    ///   - range: The time window to keep. Samples outside it are dropped, except the last
    ///     sample before the window, which is kept as a leading anchor so the line continues
    ///     past the chart's left edge instead of dropping to zero there.
    ///   - maxPoints: Upper bound on the number of returned points (excluding the anchor).
    nonisolated func downsampled(in range: ClosedRange<Date>, maxPoints: Int) -> [BandwidthSample] {
        let leading = last { $0.date < range.lowerBound }.map { [$0] } ?? []
        let visible = filter { range.contains($0.date) }
        guard visible.count > maxPoints, maxPoints > 0 else { return leading + visible }

        let span = range.upperBound.timeIntervalSince(range.lowerBound)
        let bucketWidth = span / Double(maxPoints)
        var result: [BandwidthSample] = []
        result.reserveCapacity(maxPoints)

        var bucketIndex = -1
        var sumIn = 0.0, sumOut = 0.0, count = 0.0
        var bucketEnd = range.lowerBound

        func flush() {
            guard count > 0 else { return }
            result.append(BandwidthSample(date: bucketEnd, bytesInPerSecond: sumIn / count, bytesOutPerSecond: sumOut / count))
            sumIn = 0; sumOut = 0; count = 0
        }

        for sample in visible {
            let index = Int(sample.date.timeIntervalSince(range.lowerBound) / bucketWidth)
            if index != bucketIndex {
                flush()
                bucketIndex = index
            }
            sumIn += sample.bytesInPerSecond
            sumOut += sample.bytesOutPerSecond
            count += 1
            bucketEnd = sample.date
        }
        flush()
        return leading + result
    }
}
