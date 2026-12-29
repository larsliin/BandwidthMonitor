import AppKit
import SwiftUI

/// The status item content. Multi-line layouts can't be expressed directly in a `MenuBarExtra`
/// label, so the content is rendered to a template image, which the system tints for light,
/// dark and accent-colored menu bars.
struct MenuBarLabel: View {
    @Environment(NetworkMonitor.self) private var monitor
    @Environment(AppSettings.self) private var settings
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if settings.menuBarDisplay == .icon {
                Image(nsImage: Self.glyphImage(scale: renderScale))
            } else {
                Image(nsImage: numbersImage)
            }
        }
        .accessibilityLabel(Text("Network Monitor"))
        .accessibilityValue(Text(accessibilityValue))
    }

    private var formatter: RateFormatter {
        RateFormatter(unit: settings.speedUnit, precision: settings.menuBarPrecision)
    }

    private var renderScale: CGFloat {
        max(displayScale, NSScreen.main?.backingScaleFactor ?? 2)
    }

    private var numbersImage: NSImage {
        let content = MenuBarLabelContent(
            download: monitor.downloadRate,
            upload: monitor.uploadRate,
            formatter: formatter
        )
        return Self.templateImage(of: content, scale: renderScale)
    }

    /// The static glyph never changes, so it is rendered once per scale.
    private static var glyphCache: [CGFloat: NSImage] = [:]

    private static func glyphImage(scale: CGFloat) -> NSImage {
        if let cached = glyphCache[scale] { return cached }
        let glyph = MenuBarGlyph()
            .frame(height: 22)
        let image = templateImage(of: glyph, scale: scale)
        glyphCache[scale] = image
        return image
    }

    private static func templateImage(of content: some View, scale: CGFloat) -> NSImage {
        let renderer = ImageRenderer(content: content.foregroundStyle(.black))
        renderer.scale = scale
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        return image
    }

    private var accessibilityValue: String {
        let down = formatter.string(monitor.downloadRate)
        let up = formatter.string(monitor.uploadRate)
        return String(localized: "Download \(down), upload \(up)", comment: "Menu bar accessibility value")
    }
}

/// The two-line speed readout drawn into the menu bar template image. Kept deliberately small
/// and light so it sits quietly next to the system's own status items.
struct MenuBarLabelContent: View {
    let download: Double
    let upload: Double
    let formatter: RateFormatter

    var body: some View {
        VStack(alignment: .trailing, spacing: -2) {
            line(symbol: "arrow.up", value: upload)
            line(symbol: "arrow.down", value: download)
        }
        .padding(.horizontal, 1)
        .frame(height: 22)
        .fixedSize()
    }

    /// Value right-aligned within a fixed-width slot (sized for the widest possible value),
    /// so the status item never changes width as numbers update. The direction arrow is
    /// drawn at reduced opacity so the numbers carry the emphasis.
    private func line(symbol: String, value: Double) -> some View {
        HStack(spacing: 2) {
            ZStack(alignment: .trailing) {
                Text(formatter.widestSample).hidden()
                Text(formatter.string(value))
            }
            .font(.system(size: 9, weight: .regular).monospacedDigit())
            Image(systemName: symbol)
                .font(.system(size: 6.5, weight: .medium))
                .frame(width: 7)
                .opacity(0.55)
        }
        .lineLimit(1)
    }
}

/// The app's static menu bar mark: a fine ring with a single smooth wave through its center.
/// Drawn with precise, consistent hairline weights to sit alongside SF Symbols in the menu bar.
struct MenuBarGlyph: View {
    private static let size: CGFloat = 16
    private static let ringWidth: CGFloat = 1.2
    private static let waveWidth: CGFloat = 1.4

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let ringInset = Self.ringWidth / 2
            context.stroke(
                Path(ellipseIn: rect.insetBy(dx: ringInset, dy: ringInset)),
                with: .foreground,
                lineWidth: Self.ringWidth
            )
            context.stroke(
                Self.wave(in: rect),
                with: .foreground,
                style: StrokeStyle(lineWidth: Self.waveWidth, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: Self.size, height: Self.size)
    }

    /// One full sine period, built from two cubic segments, spanning the ring's inner width.
    private static func wave(in rect: CGRect) -> Path {
        let midY = rect.midY
        let left = rect.minX + rect.width * 0.24
        let right = rect.maxX - rect.width * 0.24
        let center = (left + right) / 2
        let amplitude = rect.height * 0.17
        // Handle length that approximates a sine half-period with a cubic curve.
        let handle = (center - left) * 0.36

        var path = Path()
        path.move(to: CGPoint(x: left, y: midY))
        path.addCurve(
            to: CGPoint(x: center, y: midY),
            control1: CGPoint(x: left + handle, y: midY - amplitude * 1.33),
            control2: CGPoint(x: center - handle, y: midY - amplitude * 1.33)
        )
        path.addCurve(
            to: CGPoint(x: right, y: midY),
            control1: CGPoint(x: center + handle, y: midY + amplitude * 1.33),
            control2: CGPoint(x: right - handle, y: midY + amplitude * 1.33)
        )
        return path
    }
}

#Preview {
    VStack(spacing: 12) {
        MenuBarLabelContent(download: 12_345_678, upload: 456_789, formatter: RateFormatter())
            .padding(.horizontal, 8)
            .background(.quaternary)
        MenuBarGlyph()
            .scaleEffect(6)
            .frame(width: 120, height: 120)
    }
    .padding()
}
