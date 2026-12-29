import Foundation
import os

/// Unified-logging wrapper. Errors are always logged; info and debug messages only when
/// diagnostic logging is enabled in Settings.
nonisolated final class DiagnosticLog: Sendable {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "NetworkMonitor", category: "Monitor")
    private let enabled = OSAllocatedUnfairLock(initialState: false)

    var isEnabled: Bool {
        get { enabled.withLock { $0 } }
        set { enabled.withLock { $0 = newValue } }
    }

    func info(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let text = message()
        logger.info("\(text, privacy: .public)")
    }

    func debug(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let text = message()
        logger.debug("\(text, privacy: .public)")
    }

    func error(_ message: @autoclosure () -> String) {
        let text = message()
        logger.error("\(text, privacy: .public)")
    }
}
