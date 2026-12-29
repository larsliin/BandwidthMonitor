import Darwin
import Foundation

/// Reads per-interface statistics from the kernel routing socket table.
///
/// Uses `sysctl(NET_RT_IFLIST2)`, which returns `if_msghdr2` records carrying 64-bit
/// `if_data64` counters. (The `if_data` exposed by `getifaddrs` has 32-bit counters that
/// wrap every 4 GB, which is unsuitable for long-running totals.)
nonisolated struct InterfaceCountersReader: Sendable {
    /// Interface name prefixes that are virtual or mirror traffic already counted on a physical
    /// interface (loopback, tunnels, AWDL, bridges, hotspot, VM networking, …).
    private static let excludedPrefixes = [
        "lo", "utun", "ipsec", "ppp", "gif", "stf", "awdl", "llw", "bridge", "ap", "anpi", "vmenet", "pktap", "XHC", "fw",
    ]

    /// Whether an interface contributes to aggregate totals in automatic mode.
    static func countsTowardTotals(_ name: String) -> Bool {
        !excludedPrefixes.contains(where: name.hasPrefix)
    }

    func read() -> CountersSnapshot {
        let timestamp = ContinuousClock.now
        let date = Date.now
        return CountersSnapshot(timestamp: timestamp, date: date, interfaces: readInterfaces())
    }

    /// Runs `read()` off the main actor.
    @concurrent
    func readInBackground() async -> CountersSnapshot {
        read()
    }

    private func readInterfaces() -> [String: InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [:] }

        // Leave headroom in case an interface appears between the two calls.
        var buffer = [UInt8](repeating: 0, count: length + 1024)
        length = buffer.count
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return [:] }

        var result: [String: InterfaceCounters] = [:]
        buffer.withUnsafeBytes { raw in
            let headerSize = MemoryLayout<if_msghdr>.size
            let messageSize = MemoryLayout<if_msghdr2>.size
            var offset = 0

            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0, offset + messageLength <= length else { break }
                defer { offset += messageLength }

                guard Int32(header.ifm_type) == RTM_IFINFO2, messageLength >= messageSize else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)

                // An `RTM_IFINFO2` message is followed by the interface's `sockaddr_dl`.
                let link = Self.parseLinkAddress(raw, at: offset + messageSize, end: offset + messageLength)
                guard let name = link.name ?? Self.name(forIndex: message.ifm_index) else { continue }

                let data = message.ifm_data
                result[name] = InterfaceCounters(
                    name: name,
                    index: message.ifm_index,
                    type: data.ifi_type,
                    flags: message.ifm_flags,
                    baudRate: data.ifi_baudrate,
                    bytesReceived: data.ifi_ibytes,
                    bytesSent: data.ifi_obytes,
                    packetsReceived: data.ifi_ipackets,
                    packetsSent: data.ifi_opackets,
                    hardwareAddress: link.hardwareAddress
                )
            }
        }
        return result
    }

    /// Extracts the interface name and MAC address from a `sockaddr_dl`.
    private static func parseLinkAddress(_ raw: UnsafeRawBufferPointer, at offset: Int, end: Int) -> (name: String?, hardwareAddress: String?) {
        // sockaddr_dl: len(1) family(1) index(2) type(1) nlen(1) alen(1) slen(1) data[...]
        let dataOffset = 8
        guard offset + dataOffset <= end else { return (nil, nil) }
        let family = raw[offset + 1]
        guard Int32(family) == AF_LINK else { return (nil, nil) }

        let nameLength = Int(raw[offset + 5])
        let addressLength = Int(raw[offset + 6])
        let nameStart = offset + dataOffset
        guard nameStart + nameLength + addressLength <= end else { return (nil, nil) }

        let name = nameLength > 0
            ? String(decoding: raw[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            : nil

        var hardwareAddress: String?
        if addressLength == 6 {
            let bytes = raw[(nameStart + nameLength)..<(nameStart + nameLength + addressLength)]
            if bytes.contains(where: { $0 != 0 }) {
                hardwareAddress = bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
            }
        }
        return (name, hardwareAddress)
    }

    private static func name(forIndex index: UInt16) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
        guard if_indextoname(UInt32(index), &buffer) != nil else { return nil }
        return String(cString: buffer)
    }
}
