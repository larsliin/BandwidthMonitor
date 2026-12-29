import SwiftUI

/// The primary dashboard: live speeds, the last minute of traffic, and key statistics.
struct OverviewView: View {
    @Environment(NetworkMonitor.self) private var monitor
    @Environment(UsageStore.self) private var usageStore
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if monitor.status == .disconnected {
                    StatusBanner(
                        systemImage: "wifi.slash",
                        title: "Not Connected",
                        message: "No network connection is available. Monitoring will resume automatically."
                    )
                }

                liveSpeeds
                liveGraph
                Divider()
                statistics
            }
            .pageContent()
        }
    }

    // MARK: - Live speeds

    /// Download, upload and combined rates as one full-width panel. Each column carries a
    /// secondary figure underneath so the related numbers stay together.
    private var liveSpeeds: some View {
        let formatter = settings.rateFormatter
        return SpeedPanel(items: [
            SpeedPanelItem(
                .download,
                bytesPerSecond: monitor.downloadRate,
                detail: Text("Peak \(formatter.string(monitor.peakDownload))", comment: "Highest rate this session")
            ),
            SpeedPanelItem(
                .upload,
                bytesPerSecond: monitor.uploadRate,
                detail: Text("Peak \(formatter.string(monitor.peakUpload))", comment: "Highest rate this session")
            ),
            SpeedPanelItem(
                id: "combined",
                title: Text("Combined"),
                systemImage: "arrow.up.arrow.down",
                bytesPerSecond: monitor.combinedRate,
                detail: Text("\((monitor.sessionReceived + monitor.sessionSent).formattedBytes) this session", comment: "Total bytes transferred since launch")
            ),
        ])
    }

    // MARK: - Graph

    private var liveGraph: some View {
        DashboardSection("Live Traffic") {
            HStack(spacing: 16) {
                ChartLegend()
                Text("Last 60 seconds")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } content: {
            let now = monitor.samples.last?.date ?? .now
            TrafficChart(
                samples: monitor.series(for: .minute, now: now),
                domain: now.addingTimeInterval(-GraphTimeRange.minute.seconds)...now
            )
            .adaptiveChartHeight(min: 240, fraction: 0.42)
        }
    }

    // MARK: - Statistics

    private var statistics: some View {
        let today = usageStore.today
        return StatColumns {
            StatGroup("Today") {
                DetailRow(title: "Downloaded", value: today.bytesReceived.formattedBytes)
                Divider()
                DetailRow(title: "Uploaded", value: today.bytesSent.formattedBytes)
            }
            StatGroup("This Session") {
                DetailRow(title: "Downloaded", value: monitor.sessionReceived.formattedBytes)
                Divider()
                DetailRow(title: "Uploaded", value: monitor.sessionSent.formattedBytes)
                Divider()
                DetailRow(title: "Started", value: monitor.sessionStart.formatted(date: .omitted, time: .shortened))
            }
            StatGroup("Connection") {
                DetailRow(title: "Type", value: monitor.activeInterface?.kind.localizedName ?? "—")
                Divider()
                DetailRow(title: "Interface", value: activeInterfaceName)
                Divider()
                DetailRow(title: "Link Speed", value: monitor.activeInterface?.linkSpeed?.formattedLinkSpeed ?? "—")
                Divider()
                DetailRow(title: "Connected For", value: uptime)
                    .help(Text("Measured since Network Monitor last observed the connection becoming available."))
            }
        }
    }

    private var activeInterfaceName: String {
        guard monitor.status != .disconnected, let interface = monitor.activeInterface else { return "—" }
        return interface.nameWithIdentifier
    }

    private var uptime: String {
        guard let since = monitor.connectedSince else { return "—" }
        return Date.now.timeIntervalSince(since).formattedElapsed
    }
}

/// A titled column of detail rows.
struct StatGroup<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .padding(.bottom, 2)
            VStack(spacing: 0) {
                content
            }
        }
        .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
    }
}

/// An unobtrusive inline notice for the disconnected state.
struct StatusBanner: View {
    let systemImage: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

#Preview {
    OverviewView()
        .appEnvironment(AppEnvironment.shared)
        .frame(width: 900, height: 700)
}
