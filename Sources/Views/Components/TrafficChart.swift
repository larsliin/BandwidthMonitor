import Charts
import SwiftUI

/// Live download/upload throughput chart with interactive inspection.
struct TrafficChart: View {
    let samples: [BandwidthSample]
    let domain: ClosedRange<Date>
    /// Compact mode hides axes and inspection (used for the popover sparkline).
    var compact = false

    @Environment(AppSettings.self) private var settings
    @State private var selectedDate: Date?
    /// Becomes true once the pointer has rested on the chart for `tooltipDelay`.
    @State private var showsTooltip = false

    /// How long the pointer must hover before the tooltip appears.
    private static let tooltipDelay: Duration = .milliseconds(400)

    var body: some View {
        let yMax = Self.niceMaximum(for: visibleSamples.map { max($0.bytesInPerSecond, $0.bytesOutPerSecond) }.max() ?? 0)
        let formatter = RateFormatter(unit: settings.speedUnit, precision: 0)

        Chart {
            ForEach(plottedSamples) { sample in
                marks(for: sample, direction: .download, value: sample.bytesInPerSecond)
                marks(for: sample, direction: .upload, value: sample.bytesOutPerSecond)
            }

            if !compact, let selected = selectedSample {
                RuleMark(x: .value("Time", selected.date))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selected.date), y: .value("Rate", selected.bytesInPerSecond))
                    .foregroundStyle(TrafficDirection.download.color)
                    .symbolSize(40)
                PointMark(x: .value("Time", selected.date), y: .value("Rate", selected.bytesOutPerSecond))
                    .foregroundStyle(TrafficDirection.upload.color)
                    .symbolSize(40)
                if showsTooltip {
                    // The tooltip is pinned to the higher of the two dots so it never covers the
                    // other one, and is kept inside the plot area (which is clipped).
                    PointMark(x: .value("Time", selected.date), y: .value("Rate", max(selected.bytesInPerSecond, selected.bytesOutPerSecond)))
                        .opacity(0)
                        .annotation(
                            position: .automatic,
                            spacing: 8,
                            overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                        ) {
                            ChartTooltip(
                                title: selected.date.formatted(timeFormat),
                                download: settings.rateFormatter.string(selected.bytesInPerSecond),
                                upload: settings.rateFormatter.string(selected.bytesOutPerSecond)
                            )
                        }
                }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...yMax)
        .chartLegend(.hidden)
        .chartXAxis {
            if compact {
                AxisMarks { _ in }
            } else {
                // Grid lines and labels sit at fixed fractions of the visible window, so they
                // stay put on screen while the data scrolls underneath. Labels show time
                // relative to now ("−50s" … "Now") rather than clock time, which would change
                // every sample.
                AxisMarks(values: staticGridDates) { value in
                    if settings.showsChartGrid {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    }
                    if let date = value.as(Date.self) {
                        // Pin the edge labels inside the plot so they aren't clipped or nudged.
                        let anchor: UnitPoint = value.index == 0 ? .topLeading
                            : value.index == value.count - 1 ? .topTrailing : .top
                        AxisValueLabel(anchor: anchor, collisionResolution: .disabled) {
                            relativeLabel(for: date)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .chartYAxis {
            if compact {
                AxisMarks { _ in }
            } else {
                AxisMarks(position: .leading, values: [0, yMax / 2, yMax]) { value in
                    if settings.showsChartGrid {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    }
                    AxisValueLabel {
                        if let rate = value.as(Double.self) {
                            // Reserve the widest possible label so the plot area (and its
                            // grid) doesn't shift sideways when the scale changes.
                            ZStack(alignment: .trailing) {
                                Text(formatter.widestSample).hidden()
                                Text(formatter.string(rate))
                            }
                            .monospacedDigit()
                        }
                    }
                }
            }
        }
        .chartXSelection(value: compact ? .constant(nil) : $selectedDate)
        // Keyed on the hovered position: every pointer move hides the tooltip and restarts the
        // delay, so it only reappears once the pointer has come to rest (or never, if it left).
        .task(id: selectedDate) {
            showsTooltip = false
            guard selectedDate != nil else { return }
            try? await Task.sleep(for: Self.tooltipDelay)
            if !Task.isCancelled { showsTooltip = true }
        }
        .chartPlotStyle { plot in
            plot.clipped()
        }
        .overlay {
            if samples.isEmpty, !compact {
                Text("Waiting for data…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(Text("Network activity graph"))
        .accessibilityValue(accessibilitySummary)
    }

    @ChartContentBuilder
    private func marks(for sample: BandwidthSample, direction: TrafficDirection, value: Double) -> some ChartContent {
        let interpolation: InterpolationMethod = settings.smoothsCharts ? .monotone : .linear
        if settings.chartStyle == .area {
            AreaMark(
                x: .value("Time", sample.date),
                y: .value("Rate", value),
                series: .value("Direction", direction.title),
                stacking: .unstacked
            )
            .foregroundStyle(direction.color.opacity(compact ? 0.12 : 0.14))
            .interpolationMethod(interpolation)
        }
        LineMark(
            x: .value("Time", sample.date),
            y: .value("Rate", value),
            series: .value("Direction", direction.title)
        )
        .foregroundStyle(direction.color)
        .lineStyle(StrokeStyle(lineWidth: compact ? 1.5 : 2, lineCap: .round, lineJoin: .round))
        .interpolationMethod(interpolation)
    }

    /// The samples to draw, padded with zero-rate points before the first real sample so the
    /// chart starts as a flat, full-width baseline instead of growing in from one side.
    /// Inspection and the accessibility summary use the real `samples` only.
    private var plottedSamples: [BandwidthSample] {
        guard let first = samples.first else {
            return [.zero(at: domain.lowerBound), .zero(at: domain.upperBound)]
        }
        guard first.date > domain.lowerBound else { return samples }
        // End the flat run one sample interval before the first real sample, so the line
        // stays flat until data begins rather than sloping across the whole gap.
        let spacing = samples.count > 1 ? samples[1].date.timeIntervalSince(first.date) : 1
        let flatEnd = max(domain.lowerBound, first.date.addingTimeInterval(-max(spacing, 0.001)))
        var padding: [BandwidthSample] = [.zero(at: domain.lowerBound)]
        if flatEnd > domain.lowerBound {
            padding.append(.zero(at: flatEnd))
        }
        return padding + samples
    }

    /// Evenly spaced dates relative to the domain (not the clock), giving a stationary grid.
    private var staticGridDates: [Date] {
        let divisions = 6
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        return (0...divisions).map { domain.lowerBound.addingTimeInterval(span * Double($0) / Double(divisions)) }
    }

    /// Axis label for a grid date: "Now" at the right edge, otherwise the time before now
    /// (e.g. "−50s", "−2m 30s", "−4h").
    private func relativeLabel(for date: Date) -> Text {
        let seconds = domain.upperBound.timeIntervalSince(date).rounded()
        guard seconds > 0 else {
            return Text("Now", comment: "Chart axis label for the current time")
        }
        let duration = Duration.seconds(seconds)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
        return Text("−\(duration)", comment: "Chart axis label: time before now, e.g. −50s")
    }

    /// Time labels include seconds for windows up to 15 minutes.
    private var timeFormat: Date.FormatStyle {
        domain.upperBound.timeIntervalSince(domain.lowerBound) <= 900
            ? .dateTime.hour().minute().second()
            : .dateTime.hour().minute()
    }

    /// Samples inside the visible domain (excludes any leading anchor that sits off-screen).
    private var visibleSamples: [BandwidthSample] {
        samples.filter { domain.contains($0.date) }
    }

    /// The sample nearest to the hovered position.
    private var selectedSample: BandwidthSample? {
        guard let selectedDate else { return nil }
        return visibleSamples.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    private var accessibilitySummary: Text {
        let formatter = settings.rateFormatter
        let visible = visibleSamples
        let peakIn = visible.map(\.bytesInPerSecond).max() ?? 0
        let peakOut = visible.map(\.bytesOutPerSecond).max() ?? 0
        return Text("Peak download \(formatter.string(peakIn)), peak upload \(formatter.string(peakOut))")
    }

    /// Rounds a maximum up to a 1–2–5 step so axis labels are tidy; never below 1 KB/s.
    static func niceMaximum(for value: Double) -> Double {
        // 2 KB/s keeps the midpoint axis label (1 KB/s) whole, since rates never show B/s.
        let floorValue = 2000.0
        let target = max(value * 1.1, floorValue)
        let magnitude = pow(10, floor(log10(target)))
        for step in [1.0, 2.0, 5.0, 10.0] where step * magnitude >= target {
            return step * magnitude
        }
        return 10 * magnitude
    }
}

#Preview {
    let now = Date.now
    let samples = (0..<60).map { offset in
        let x = Double(offset)
        return BandwidthSample(
            date: now.addingTimeInterval(-60 + x),
            bytesInPerSecond: 2_000_000 + 1_500_000 * sin(x / 6) + Double(offset % 7) * 120_000,
            bytesOutPerSecond: 300_000 + 200_000 * cos(x / 9)
        )
    }
    return TrafficChart(samples: samples, domain: now.addingTimeInterval(-60)...now)
        .frame(width: 640, height: 240)
        .padding()
        .environment(AppSettings())
}
