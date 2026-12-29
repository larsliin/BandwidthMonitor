import Foundation

/// Broad classification of a network interface, used for labels and symbols.
nonisolated enum InterfaceKind: Sendable, Hashable {
    case wifi
    case ethernet
    case thunderbolt
    case usb
    case bridge
    case cellular
    case vpn
    case loopback
    case other

    var localizedName: String {
        switch self {
        case .wifi: String(localized: "Wi-Fi", comment: "Interface type")
        case .ethernet: String(localized: "Ethernet", comment: "Interface type")
        case .thunderbolt: String(localized: "Thunderbolt", comment: "Interface type")
        case .usb: String(localized: "USB", comment: "Interface type")
        case .bridge: String(localized: "Bridge", comment: "Interface type")
        case .cellular: String(localized: "Cellular", comment: "Interface type")
        case .vpn: String(localized: "VPN / Tunnel", comment: "Interface type")
        case .loopback: String(localized: "Loopback", comment: "Interface type")
        case .other: String(localized: "Other", comment: "Interface type")
        }
    }

    var systemImage: String {
        switch self {
        case .wifi: "wifi"
        case .ethernet: "cable.connector.horizontal"
        case .thunderbolt: "bolt.horizontal"
        case .usb: "cable.connector"
        case .bridge: "point.3.connected.trianglepath.dotted"
        case .cellular: "antenna.radiowaves.left.and.right"
        case .vpn: "lock.shield"
        case .loopback: "arrow.triangle.2.circlepath"
        case .other: "network"
        }
    }

    /// Physical adapters are shown by default; virtual ones are only shown on request.
    var isPhysical: Bool {
        switch self {
        case .wifi, .ethernet, .thunderbolt, .usb, .cellular: true
        case .bridge, .vpn, .loopback, .other: false
        }
    }
}

/// Connection state of a single interface.
nonisolated enum InterfaceStatus: Sendable, Hashable {
    case active
    case connected
    case noAddress
    case inactive

    var localizedName: String {
        switch self {
        case .active: String(localized: "Active", comment: "Interface status: carries the default route")
        case .connected: String(localized: "Connected", comment: "Interface status")
        case .noAddress: String(localized: "No Address", comment: "Interface status: link up but no IP address")
        case .inactive: String(localized: "Inactive", comment: "Interface status")
        }
    }
}

/// Descriptive (slow-changing) information about a network interface.
nonisolated struct NetworkInterfaceInfo: Sendable, Hashable, Identifiable {
    /// BSD name, e.g. `en0`.
    let bsdName: String
    /// Human-readable name from SystemConfiguration, e.g. "Wi-Fi" or "Thunderbolt Ethernet Slot 1".
    let displayName: String
    let kind: InterfaceKind
    let isUp: Bool
    let isRunning: Bool
    let ipv4Addresses: [String]
    let ipv6Addresses: [String]
    let hardwareAddress: String?
    /// Link speed in bits per second, when the driver reports one.
    let linkSpeed: UInt64?

    var id: String { bsdName }
    var hasAddress: Bool { !ipv4Addresses.isEmpty || !ipv6Addresses.isEmpty }
    /// Display name with the BSD name, e.g. "Wi-Fi (en0)".
    var nameWithIdentifier: String { "\(displayName) (\(bsdName))" }
}
