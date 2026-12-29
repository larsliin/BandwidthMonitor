import SwiftUI

/// Traffic direction, used for consistent symbols, colors and labels.
enum TrafficDirection: CaseIterable {
    case download
    case upload

    var title: String {
        switch self {
        case .download: String(localized: "Download", comment: "Traffic direction")
        case .upload: String(localized: "Upload", comment: "Traffic direction")
        }
    }

    var systemImage: String {
        switch self {
        case .download: "arrow.down"
        case .upload: "arrow.up"
        }
    }

    var color: Color {
        switch self {
        case .download: .downloadSeries
        case .upload: .uploadSeries
        }
    }
}

/// A prominent live speed value with its unit, e.g. "12.4 MB/s".
struct SpeedReadout: View {
    let direction: TrafficDirection
    let bytesPerSecond: Double
    var size: Size = .large

    enum Size {
        case large
        case medium
    }

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let formatter = settings.rateFormatter
        // Right-aligned column: the caption sits flush with the trailing edge of the value.
        VStack(alignment: .trailing, spacing: size == .large ? 4 : 2) {
            Label {
                Text(direction.title)
            } icon: {
                Image(systemName: direction.systemImage)
                    .foregroundStyle(direction.color)
                    .fontWeight(.semibold)
            }
            .font(size == .large ? .subheadline : .caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)

            RateText(
                bytesPerSecond: bytesPerSecond,
                formatter: formatter,
                valueFont: .system(size: size == .large ? 34 : 22, weight: .regular),
                unitFont: size == .large ? .title3 : .callout,
                unitStyle: .secondary
            )
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(direction.title)
        .accessibilityValue(formatter.string(bytesPerSecond))
    }
}

/// A rate rendered as number + unit at a constant width.
///
/// A hidden placeholder as wide as the widest number and the widest unit reserves the space;
/// the actual value is right-aligned within it, so the view never changes width as values update
/// and its trailing edge stays flush with right-aligned captions above it.
struct RateText: View {
    let bytesPerSecond: Double
    let formatter: RateFormatter
    var valueFont: Font = .title3
    var unitFont: Font = .title3
    var unitStyle: HierarchicalShapeStyle = .primary

    var body: some View {
        let parts = formatter.parts(bytesPerSecond)
        ZStack(alignment: .trailingLastTextBaseline) {
            line(value: Text(formatter.widestValue)) {
                ForEach(formatter.unitLabels, id: \.self) { label in
                    Text(label)
                }
            }
            .hidden()

            line(value: Text(parts.value).contentTransition(.numericText(value: bytesPerSecond))) {
                Text(parts.unit)
                    .foregroundStyle(unitStyle)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .animation(.snappy(duration: 0.25), value: parts)
    }

    private func line(value: some View, @ViewBuilder unit: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            value
                .font(valueFont.monospacedDigit())
            ZStack(alignment: .leading) {
                unit()
            }
            .font(unitFont)
        }
    }
}

/// One column of a `SpeedPanel`: what is measured, its live rate, and an optional detail line.
struct SpeedPanelItem: Identifiable {
    let id: String
    let title: Text
    let systemImage: String
    var tint: Color?
    let bytesPerSecond: Double
    var detail: Text?

    init(id: String, title: Text, systemImage: String, tint: Color? = nil, bytesPerSecond: Double, detail: Text? = nil) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.bytesPerSecond = bytesPerSecond
        self.detail = detail
    }

    init(_ direction: TrafficDirection, bytesPerSecond: Double, detail: Text? = nil) {
        self.init(
            id: direction.title,
            title: Text(direction.title),
            systemImage: direction.systemImage,
            tint: direction.color,
            bytesPerSecond: bytesPerSecond,
            detail: detail
        )
    }
}

/// Live rates as equal-width, leading-aligned columns separated by hairlines.
///
/// The panel always spans the available width, so it reads as one unit at any window size.
/// When the columns get too narrow for the preferred type size it steps down to a smaller one
/// rather than wrapping. Column widths are based on the widest possible value, so the layout
/// never switches size just because a number changed.
struct SpeedPanel: View {
    let items: [SpeedPanelItem]
    var size: SpeedReadout.Size = .large

    var body: some View {
        if size == .large {
            ViewThatFits(in: .horizontal) {
                row(.large)
                row(.medium)
            }
        } else {
            row(size)
        }
    }

    private func row(_ size: SpeedReadout.Size) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .padding(.horizontal, size == .large ? 24 : 18)
                }
                SpeedPanelColumn(item: item, size: size)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SpeedPanelColumn: View {
    let item: SpeedPanelItem
    let size: SpeedReadout.Size

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let formatter = settings.rateFormatter
        let parts = formatter.parts(item.bytesPerSecond)
        let valueFont = Font.system(size: size == .large ? 34 : 24, weight: .regular).monospacedDigit()
        let unitFont: Font = size == .large ? .title3 : .callout

        VStack(alignment: .leading, spacing: size == .large ? 4 : 2) {
            HStack(spacing: 5) {
                Image(systemName: item.systemImage)
                    .foregroundStyle(item.tint ?? .secondary)
                    .fontWeight(.semibold)
                item.title
            }
            .font(size == .large ? .subheadline : .caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)

            // The hidden widest value fixes the column's ideal width; the live value is
            // leading-aligned on top of it.
            ZStack(alignment: .leadingFirstTextBaseline) {
                valueLine(Text(formatter.widestValue), unit: ZStack {
                    ForEach(formatter.unitLabels, id: \.self) { Text($0) }
                }, valueFont: valueFont, unitFont: unitFont)
                .hidden()

                valueLine(
                    Text(parts.value).contentTransition(.numericText(value: item.bytesPerSecond)),
                    unit: Text(parts.unit).foregroundStyle(.secondary),
                    valueFont: valueFont,
                    unitFont: unitFont
                )
            }
            .lineLimit(1)
            .animation(.snappy(duration: 0.25), value: parts)

            if let detail = item.detail {
                detail
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(formatter.string(item.bytesPerSecond))
        .accessibilityHint(item.detail ?? Text(verbatim: ""))
    }

    private func valueLine(_ value: some View, unit: some View, valueFont: Font, unitFont: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            value.font(valueFont)
            unit.font(unitFont)
        }
    }
}

/// A secondary statistic: small caption above a value.
struct StatValue: View {
    let title: LocalizedStringKey
    let value: String
    var systemImage: String?
    var tint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            StatCaption(title: title, systemImage: systemImage, tint: tint)

            Text(value)
                .font(.title3.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Small caption with an optional tinted symbol, used by `StatValue`.
private struct StatCaption: View {
    let title: LocalizedStringKey
    let systemImage: String?
    let tint: Color?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(tint ?? .secondary)
                    .imageScale(.small)
            }
            Text(title)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// A restrained section: small header, content, and generous spacing.
struct DashboardSection<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title and accessory share a row when there's room; in narrow windows the
            // accessory moves below the title instead of being compressed.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    titleText
                    Spacer(minLength: 16)
                    accessory
                }
                VStack(alignment: .leading, spacing: 8) {
                    titleText
                    accessory
                }
            }
            content
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.headline)
            .lineLimit(1)
    }
}

/// Shared layout metrics for the main window's scrolling pages.
enum PageLayout {
    /// Widest the page content grows; beyond this it is centered so lines stay readable
    /// in large windows and full screen.
    static let maxContentWidth: CGFloat = 1400
}

extension View {
    /// Pads scrolling page content, caps it at a readable width and centers it horizontally.
    func pageContent(padding: CGFloat = 28) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: PageLayout.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
    }

    /// Sizes a chart relative to the visible height of its enclosing scroll view, so charts
    /// grow with the window (e.g. in full screen) but never shrink below `minHeight`.
    func adaptiveChartHeight(min minHeight: CGFloat, fraction: CGFloat) -> some View {
        containerRelativeFrame(.vertical) { length, _ in
            max(minHeight, (length * fraction).rounded())
        }
    }
}

/// Groups of statistics in as many equal-width columns as fit (e.g. 3 → 2 → 1), wrapping
/// the rest onto further rows.
struct StatColumns<Content: View>: View {
    var spacing: CGFloat = 36
    @ViewBuilder var content: Content

    var body: some View {
        AdaptiveColumnsLayout(columnSpacing: spacing, rowSpacing: 24) {
            content
        }
    }
}

/// Lays subviews out in equal-width columns. The column count is the largest that keeps every
/// column at least as wide as the widest subview's ideal width; rows are top-aligned.
struct AdaptiveColumnsLayout: Layout {
    var columnSpacing: CGFloat
    var rowSpacing: CGFloat

    struct Arrangement {
        var columns: Int
        var columnWidth: CGFloat
        var rowHeights: [CGFloat]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let arrangement = arrange(width: proposal.width, subviews: subviews)
        let width = CGFloat(arrangement.columns) * arrangement.columnWidth
            + CGFloat(arrangement.columns - 1) * columnSpacing
        let height = arrangement.rowHeights.reduce(0, +)
            + CGFloat(arrangement.rowHeights.count - 1) * rowSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let arrangement = arrange(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, rowHeight) in arrangement.rowHeights.enumerated() {
            for column in 0..<arrangement.columns {
                let index = row * arrangement.columns + column
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(column) * (arrangement.columnWidth + columnSpacing)
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(width: arrangement.columnWidth, height: rowHeight)
                )
            }
            y += rowHeight + rowSpacing
        }
    }

    private func arrange(width: CGFloat?, subviews: Subviews) -> Arrangement {
        let count = subviews.count
        let minimumColumnWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0

        let columns: Int
        let columnWidth: CGFloat
        if let width, width.isFinite {
            // As many columns as fit at their minimum width, but never more than there are views.
            let fitting = Int((width + columnSpacing) / (minimumColumnWidth + columnSpacing))
            columns = max(1, min(count, fitting))
            columnWidth = max(0, (width - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns))
        } else {
            // Ideal size: everything side by side.
            columns = count
            columnWidth = minimumColumnWidth
        }

        let rows = (count + columns - 1) / columns
        let rowHeights = (0..<rows).map { row in
            (0..<columns).compactMap { column -> CGFloat? in
                let index = row * columns + column
                guard index < count else { return nil }
                return subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
            }.max() ?? 0
        }
        return Arrangement(columns: columns, columnWidth: columnWidth, rowHeights: rowHeights)
    }
}

/// Key–value row with a subtle separator, for detail lists.
struct DetailRow: View {
    let title: LocalizedStringKey
    let value: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 16)
            Text(value)
                .font(monospaced ? .body.monospaced() : .body.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)
                .layoutPriority(1)
        }
        .padding(.vertical, 6)
    }
}

/// Legend entry: color swatch beside a text-colored label.
struct LegendItem: View {
    let direction: TrafficDirection

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(direction.color)
                .frame(width: 10, height: 3)
            Text(direction.title)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .lineLimit(1)
        .fixedSize()
    }
}

struct ChartLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            LegendItem(direction: .download)
            LegendItem(direction: .upload)
        }
    }
}

/// Hover callout for charts: a caption followed by download and upload values.
struct ChartTooltip: View {
    let title: String
    let download: String
    let upload: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            row(.download, download)
            row(.upload, upload)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
    }

    private func row(_ direction: TrafficDirection, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: direction.systemImage)
                .foregroundStyle(direction.color)
                .fontWeight(.semibold)
            Text(value)
                .monospacedDigit()
        }
        .font(.callout)
    }
}

#Preview("Speed Panel") {
    VStack(alignment: .leading, spacing: 32) {
        SpeedPanel(items: [
            SpeedPanelItem(.download, bytesPerSecond: 12_400_000, detail: Text(verbatim: "Peak 48,2 MB/s")),
            SpeedPanelItem(.upload, bytesPerSecond: 860_000, detail: Text(verbatim: "Peak 3,1 MB/s")),
            SpeedPanelItem(id: "total", title: Text(verbatim: "Combined"), systemImage: "arrow.up.arrow.down", bytesPerSecond: 13_260_000),
        ])
        SpeedPanel(items: [
            SpeedPanelItem(.download, bytesPerSecond: 12_400_000),
            SpeedPanelItem(.upload, bytesPerSecond: 860_000),
        ], size: .medium)
        ChartLegend()
    }
    .padding(32)
    .frame(width: 720)
    .environment(AppSettings())
}
