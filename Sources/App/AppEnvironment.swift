import AppKit
import Observation
import SwiftUI

/// Owns the app's long-lived services. Created once; shared by every scene so the menu bar
/// and the main window observe the same monitoring engine.
@Observable
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings: AppSettings
    let log: DiagnosticLog
    let usageStore: UsageStore
    let monitor: NetworkMonitor
    let launchAtLogin: LaunchAtLogin

    /// True at launch when the user chose not to open the main window automatically;
    /// the window dismisses itself on first appearance and clears this flag.
    var suppressInitialWindow: Bool

    private init() {
        let settings = AppSettings()
        let log = DiagnosticLog()
        log.isEnabled = settings.diagnosticLogging
        let usageStore = UsageStore(log: log)

        self.settings = settings
        self.log = log
        self.usageStore = usageStore
        self.monitor = NetworkMonitor(settings: settings, usageStore: usageStore, log: log)
        self.launchAtLogin = LaunchAtLogin()
        self.suppressInitialWindow = !settings.openWindowAtLaunch
    }

    /// Called once the application has finished launching.
    func applicationDidLaunch() {
        applySettings()
        observeSettings()
        usageStore.applyRetention(settings.retention)
        if settings.startMonitoringAutomatically {
            monitor.start()
        }
    }

    func applicationWillTerminate() {
        monitor.stop()
        usageStore.flush()
    }

    // MARK: - Dock presence

    /// The Dock icon (and app menu / Command-Tab entry) is shown only while the main
    /// window is open; with the window closed the app lives in the menu bar alone.
    /// Switching policy while a window is visible would deactivate the app, so the
    /// policy only changes as the window opens or closes.
    func mainWindowDidOpen() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate()
    }

    func mainWindowDidClose() {
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Settings side effects

    private func applySettings() {
        switch settings.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }

        log.isEnabled = settings.diagnosticLogging
    }

    /// Re-applies app-level settings whenever one of them changes.
    private func observeSettings() {
        withObservationTracking {
            _ = settings.appearance
            _ = settings.diagnosticLogging
            _ = settings.retention
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applySettings()
                self.usageStore.applyRetention(self.settings.retention)
                self.observeSettings()
            }
        }
    }
}

/// Bridges AppKit lifecycle events into `AppEnvironment`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppEnvironment.shared.applicationDidLaunch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppEnvironment.shared.applicationWillTerminate()
    }

    /// Monitoring continues in the menu bar after the main window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

extension View {
    /// Injects the shared services into a scene's view hierarchy.
    func appEnvironment(_ environment: AppEnvironment) -> some View {
        self
            .environment(environment)
            .environment(environment.settings)
            .environment(environment.monitor)
            .environment(environment.usageStore)
            .environment(environment.launchAtLogin)
    }
}
