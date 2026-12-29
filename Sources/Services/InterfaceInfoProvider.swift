import Darwin
import Foundation
import SystemConfiguration

/// Collects descriptive information (names, types, addresses) about network interfaces.
///
/// This is more expensive than reading counters, so the monitor only calls it when the
/// network configuration changes or periodically at a low rate.
nonisolated struct InterfaceInfoProvider: Sendable {
    /// Builds interface descriptions for every interface present in `counters`.
    @concurrent
    func interfaces(for counters: [String: InterfaceCounters]) async -> [NetworkInterfaceInfo] {
        let systemInterfaces = Self.systemConfigurationInterfaces()
        let addresses = Self.addresses()

        return counters.values.map { counter in
            let system = systemInterfaces[counter.name]
            let kind = Self.kind(for: counter, systemType: system?.type, displayName: system?.displayName)
            let ip = addresses[counter.name]
            return NetworkInterfaceInfo(
                bsdName: counter.name,
                displayName: system?.displayName ?? Self.fallbackDisplayName(for: counter.name, kind: kind),
                kind: kind,
                isUp: counter.isUp,
                isRunning: counter.isRunning,
                ipv4Addresses: ip?.v4 ?? [],
                ipv6Addresses: Self.sortedIPv6(ip?.v6 ?? []),
                hardwareAddress: counter.hardwareAddress,
                linkSpeed: counter.baudRate > 0 ? counter.baudRate : nil
            )
        }
        .sorted(by: Self.displayOrder)
    }

    /// The interface that currently carries the default route, according to the dynamic store.
    @concurrent
    func primaryInterfaceName() async -> String? {
        guard let store = SCDynamicStoreCreate(nil, "NetworkMonitor" as CFString, nil, nil) else { return nil }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            if let value = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
               let name = value["PrimaryInterface"] as? String {
                return name
            }
        }
        return nil
    }

    // MARK: - Ordering

    private static func displayOrder(_ lhs: NetworkInterfaceInfo, _ rhs: NetworkInterfaceInfo) -> Bool {
        if lhs.kind.isPhysical != rhs.kind.isPhysical { return lhs.kind.isPhysical }
        if lhs.hasAddress != rhs.hasAddress { return lhs.hasAddress }
        return lhs.bsdName.localizedStandardCompare(rhs.bsdName) == .orderedAscending
    }

    /// Global addresses first, link-local (`fe80::`) last.
    private static func sortedIPv6(_ addresses: [String]) -> [String] {
        addresses.sorted { lhs, rhs in
            let lhsLocal = lhs.hasPrefix("fe80")
            let rhsLocal = rhs.hasPrefix("fe80")
            if lhsLocal != rhsLocal { return !lhsLocal }
            return lhs < rhs
        }
    }

    // MARK: - Classification

    private static func kind(for counter: InterfaceCounters, systemType: String?, displayName: String?) -> InterfaceKind {
        let name = counter.name
        if counter.isLoopback || name.hasPrefix("lo") { return .loopback }
        if ["utun", "ipsec", "ppp", "gif", "stf"].contains(where: name.hasPrefix) { return .vpn }
        if name.hasPrefix("bridge") { return .bridge }
        if name.hasPrefix("pdp_ip") { return .cellular }

        if let systemType {
            let lowercasedName = displayName?.lowercased() ?? ""
            switch systemType {
            case "IEEE80211": // kSCNetworkInterfaceTypeIEEE80211
                return .wifi
            case "Bridge": // kSCNetworkInterfaceTypeBridge (not exported to Swift)
                return .bridge
            case "WWAN": // kSCNetworkInterfaceTypeWWAN
                return .cellular
            case "Ethernet": // kSCNetworkInterfaceTypeEthernet
                if lowercasedName.contains("thunderbolt") { return .thunderbolt }
                if lowercasedName.contains("usb") || lowercasedName.contains("iphone") { return .usb }
                return .ethernet
            default:
                break
            }
        }

        // Ethernet-type interfaces without a SystemConfiguration service (e.g. AWDL) are virtual.
        if Int32(counter.type) == IFT_ETHER, name.hasPrefix("en") { return .ethernet }
        return .other
    }

    private static func fallbackDisplayName(for name: String, kind: InterfaceKind) -> String {
        switch true {
        case name.hasPrefix("awdl"): String(localized: "Apple Wireless Direct Link", comment: "Interface display name")
        case name.hasPrefix("llw"): String(localized: "Low-Latency WLAN", comment: "Interface display name")
        case name.hasPrefix("utun"): String(localized: "Tunnel", comment: "Interface display name")
        case name.hasPrefix("anpi"): String(localized: "Apple Network Interface", comment: "Interface display name")
        case name.hasPrefix("ap"): String(localized: "Wi-Fi Access Point", comment: "Interface display name")
        default: kind.localizedName
        }
    }

    // MARK: - System sources

    private static func systemConfigurationInterfaces() -> [String: (type: String, displayName: String?)] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
        var result: [String: (type: String, displayName: String?)] = [:]
        for interface in interfaces {
            guard let bsdName = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let type = SCNetworkInterfaceGetInterfaceType(interface) as String?
            else { continue }
            result[bsdName] = (type, SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?)
        }
        return result
    }

    private static func addresses() -> [String: (v4: [String], v6: [String])] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [:] }
        defer { freeifaddrs(head) }

        var result: [String: (v4: [String], v6: [String])] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = pointer.pointee.ifa_addr else { continue }
            let family = Int32(address.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let length = socklen_t(address.pointee.sa_len)
            guard getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }

            let name = String(cString: pointer.pointee.ifa_name)
            var text = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // Strip the scope suffix ("fe80::1%en0") since the interface is already known.
            if let percent = text.firstIndex(of: "%") { text = String(text[..<percent]) }

            var entry = result[name] ?? ([], [])
            if family == AF_INET { entry.v4.append(text) } else { entry.v6.append(text) }
            result[name] = entry
        }
        return result
    }
}
