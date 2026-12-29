import Foundation

/// Cumulative kernel statistics for a single network interface at a point in time.
///
/// Byte counters are the 64-bit values from `if_data64`, accumulated by the kernel
/// since the interface was attached (typically since boot).
nonisolated struct InterfaceCounters: Sendable, Hashable {
    /// BSD name, e.g. `en0`.
    let name: String
    let index: UInt16
    /// `IFT_*` interface type from `<net/if_types.h>`.
    let type: UInt8
    /// `IFF_*` flags.
    let flags: Int32
    /// Link speed reported by the driver, in bits per second (0 when unknown).
    let baudRate: UInt64
    let bytesReceived: UInt64
    let bytesSent: UInt64
    let packetsReceived: UInt64
    let packetsSent: UInt64
    /// Link-layer (MAC) address, when the interface has one.
    let hardwareAddress: String?

    var isUp: Bool { flags & IFF_UP != 0 }
    var isRunning: Bool { flags & IFF_RUNNING != 0 }
    var isLoopback: Bool { flags & IFF_LOOPBACK != 0 }
}

/// A complete snapshot of all interface counters, taken at `timestamp`.
nonisolated struct CountersSnapshot: Sendable {
    let timestamp: ContinuousClock.Instant
    let date: Date
    let interfaces: [String: InterfaceCounters]
}
