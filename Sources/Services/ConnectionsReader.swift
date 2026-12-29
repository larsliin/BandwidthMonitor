import Darwin
import Foundation

/// Reads the system's TCP and UDP sockets from the kernel PCB tables (`net.inet.{tcp,udp}.pcblist_n`),
/// the same source `netstat` uses.
///
/// The `_n` record format is a sequence of tagged, length-prefixed structures (`xinpcb_n`,
/// `xsocket_n`, `xtcpcb_n`, …), each 64-bit aligned. Their layouts are not exported in the
/// public SDK headers, so only the stable leading fields are read here, with bounds checks on
/// every access. Records that are too short are skipped rather than misread.
nonisolated struct ConnectionsReader: Sendable {
    // `xso_kind` tags.
    private static let kindSocket: UInt32 = 0x001
    private static let kindInpcb: UInt32 = 0x010
    private static let kindTcpcb: UInt32 = 0x020

    // Field offsets (structures are declared under `#pragma pack(4)`).
    private enum Inpcb {
        static let handle = 8           // u_int64_t xi_inpp
        static let foreignPort = 16     // u_short inp_fport (network order)
        static let localPort = 18       // u_short inp_lport (network order)
        static let versionFlags = 44    // u_char inp_vflag (INP_IPV4 = 0x1, INP_IPV6 = 0x2)
        static let foreignAddress = 48  // 16-byte union (in_addr_4in6 / in6_addr)
        static let localAddress = 64
        static let minimumLength = 80
    }

    private enum Socket {
        static let lastPID = 68         // pid_t so_last_pid
        static let effectivePID = 72    // pid_t so_e_pid
        static let minimumLength = 76
    }

    private enum Tcpcb {
        static let state = 36           // int t_state
        static let minimumLength = 40
    }

    @concurrent
    func readInBackground() async -> [NetworkConnection] {
        read(.tcp) + read(.udp)
    }

    func read(_ transport: TransportProtocol) -> [NetworkConnection] {
        let name = transport == .tcp ? "net.inet.tcp.pcblist_n" : "net.inet.udp.pcblist_n"
        var length = 0
        guard sysctlbyname(name, nil, &length, nil, 0) == 0, length > 0 else { return [] }

        var buffer = [UInt8](repeating: 0, count: length + length / 4)
        length = buffer.count
        guard sysctlbyname(name, &buffer, &length, nil, 0) == 0 else { return [] }

        return buffer.withUnsafeBytes { raw in
            Self.parse(UnsafeRawBufferPointer(rebasing: raw[0..<length]), transport: transport)
        }
    }

    private static func parse(_ raw: UnsafeRawBufferPointer, transport: TransportProtocol) -> [NetworkConnection] {
        func u32(_ offset: Int) -> UInt32 { raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }

        guard raw.count >= 4 else { return [] }
        // Skip the leading `xinpgen` header.
        var offset = Int(u32(0))
        var results: [NetworkConnection] = []
        var pending: PendingConnection?

        func finish() {
            if let connection = pending?.connection(transport: transport) { results.append(connection) }
            pending = nil
        }

        while offset + 8 <= raw.count {
            let length = Int(u32(offset))
            let kind = u32(offset + 4)
            guard length >= 8, offset + length <= raw.count else { break }

            switch kind {
            case kindInpcb where length >= Inpcb.minimumLength:
                finish()
                pending = PendingConnection(inpcb: raw, at: offset)
            case kindSocket where length >= Socket.minimumLength:
                let effective = raw.loadUnaligned(fromByteOffset: offset + Socket.effectivePID, as: Int32.self)
                let last = raw.loadUnaligned(fromByteOffset: offset + Socket.lastPID, as: Int32.self)
                pending?.pid = effective > 0 ? effective : last
            case kindTcpcb where length >= Tcpcb.minimumLength:
                pending?.tcpState = raw.loadUnaligned(fromByteOffset: offset + Tcpcb.state, as: Int32.self)
            default:
                break
            }
            // Each record is rounded up to an 8-byte boundary.
            offset += (length + 7) & ~7
        }
        finish()
        return results
    }

    private struct PendingConnection {
        let handle: UInt64
        let family: AddressFamily
        let localAddress: String
        let localPort: UInt16
        let remoteAddress: String
        let remotePort: UInt16
        var pid: Int32 = 0
        var tcpState: Int32?

        init?(inpcb raw: UnsafeRawBufferPointer, at offset: Int) {
            let versionFlags = raw[offset + Inpcb.versionFlags]
            let isIPv6 = versionFlags & 0x2 != 0
            guard isIPv6 || versionFlags & 0x1 != 0 else { return nil }

            handle = raw.loadUnaligned(fromByteOffset: offset + Inpcb.handle, as: UInt64.self)
            family = isIPv6 ? .ipv6 : .ipv4
            localPort = UInt16(bigEndian: raw.loadUnaligned(fromByteOffset: offset + Inpcb.localPort, as: UInt16.self))
            remotePort = UInt16(bigEndian: raw.loadUnaligned(fromByteOffset: offset + Inpcb.foreignPort, as: UInt16.self))
            localAddress = Self.address(raw, at: offset + Inpcb.localAddress, ipv6: isIPv6)
            remoteAddress = Self.address(raw, at: offset + Inpcb.foreignAddress, ipv6: isIPv6)
        }

        func connection(transport: TransportProtocol) -> NetworkConnection? {
            let state = tcpState.flatMap(TCPState.init(rawValue:))
            if transport == .tcp, state == nil { return nil }
            return NetworkConnection(
                id: handle,
                transport: transport,
                family: family,
                localAddress: localAddress,
                localPort: localPort,
                remoteAddress: remoteAddress,
                remotePort: remotePort,
                tcpState: state,
                pid: pid
            )
        }

        /// Formats the 16-byte address union. IPv4 addresses live in the last 4 bytes (`in_addr_4in6`).
        private static func address(_ raw: UnsafeRawBufferPointer, at offset: Int, ipv6: Bool) -> String {
            let bytes = Array(raw[offset..<(offset + 16)])
            if bytes.allSatisfy({ $0 == 0 }) { return "*" }

            var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let result: UnsafePointer<CChar>? = bytes.withUnsafeBytes { source in
                guard let base = source.baseAddress else { return nil }
                return ipv6
                    ? inet_ntop(AF_INET6, base, &text, socklen_t(text.count))
                    : inet_ntop(AF_INET, base + 12, &text, socklen_t(text.count))
            }
            guard result != nil else { return "?" }
            return String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }
}
