import CoreWLAN
import Darwin
import Foundation
import SystemConfiguration

struct NetworkSnapshot: Sendable {
    var isPowered = false
    var name = "연결 안 됨"
    var ipAddress = "—"
    var wifiRate = 0.0
    var wifiRSSI = 0
    var ethernetName = "이더넷"
    var ethernetConnected = false
    var ethernetSpeed = "—"
    var receivedBytes: UInt64 = 0
    var sentBytes: UInt64 = 0
}

enum MacNetwork {
    static func network() -> NetworkSnapshot {
        let interface = CWWiFiClient.shared().interface()
        let powered = interface?.powerOn() ?? false
        let connected = powered && (interface?.transmitRate() ?? 0) > 0
        let ethernet = ethernetSnapshot()
        let traffic = trafficCounters()
        return NetworkSnapshot(
            isPowered: powered,
            name: connected ? (interface?.ssid() ?? "Wi‑Fi 연결됨") : "연결 안 됨",
            ipAddress: connected || ethernet.connected ? primaryIPAddress() : "—",
            wifiRate: powered ? (interface?.transmitRate() ?? 0) : 0,
            wifiRSSI: powered ? (interface?.rssiValue() ?? 0) : 0,
            ethernetName: ethernet.name,
            ethernetConnected: ethernet.connected,
            ethernetSpeed: ethernet.speed,
            receivedBytes: traffic.received,
            sentBytes: traffic.sent
        )
    }

    static func setWiFiPower(_ enabled: Bool) throws {
        guard let interface = CWWiFiClient.shared().interface() else { throw ServiceError("Wi‑Fi 인터페이스를 찾을 수 없습니다.") }
        try interface.setPower(enabled)
    }

    private static func primaryIPAddress() -> String {
        guard let store = SCDynamicStoreCreate(nil, "BetterMac" as CFString, nil, nil),
              let value = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = value["PrimaryInterface"] as? String,
              let details = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(interface)/IPv4" as CFString) as? [String: Any],
              let addresses = details["Addresses"] as? [String] else { return "—" }
        return addresses.first ?? "—"
    }

    private static func trafficCounters() -> (received: UInt64, sent: UInt64) {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return (0, 0) }
        defer { freeifaddrs(pointer) }
        var received: UInt64 = 0, sent: UInt64 = 0
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            let interface = item.pointee
            let name = String(cString: interface.ifa_name)
            if name.hasPrefix("en"),
               interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               (interface.ifa_flags & UInt32(IFF_UP)) != 0,
               let raw = interface.ifa_data {
                let data = raw.assumingMemoryBound(to: if_data.self).pointee
                received += UInt64(data.ifi_ibytes)
                sent += UInt64(data.ifi_obytes)
            }
            current = interface.ifa_next
        }
        return (received, sent)
    }

    private static func ethernetSnapshot() -> (name: String, connected: Bool, speed: String) {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        for interface in interfaces {
            guard SCNetworkInterfaceGetInterfaceType(interface) as String? == kSCNetworkInterfaceTypeEthernet as String,
                  let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let link = SCDynamicStoreCopyValue(nil, "State:/Network/Interface/\(name)/Link" as CFString) as? [String: Any],
                  link[kSCPropNetLinkActive as String] as? Bool == true else { continue }
            var active: Unmanaged<CFDictionary>?
            SCNetworkInterfaceCopyMediaOptions(interface, nil, &active, nil, false)
            let media = active?.takeRetainedValue() as? [String: Any]
            let type = media?[kSCPropNetEthernetMediaSubType as String] as? String
            let options = media?[kSCPropNetEthernetMediaOptions as String] as? [String] ?? []
            let speed = type.map { formattedEthernetMedia(([$0] + options).joined(separator: " ")) }
            return ("Ethernet (\(name))", true, speed ?? "연결됨")
        }
        return ("이더넷", false, "—")
    }

    private static func formattedEthernetMedia(_ rawValue: String) -> String {
        let lowercased = rawValue.lowercased()
        var parts: [String] = []

        if let baseRange = lowercased.range(of: "base") {
            let numeric = lowercased[..<baseRange.lowerBound].filter { $0.isNumber || $0 == "." }
            if let megabits = Double(numeric) {
                if megabits >= 1_000 {
                    let format = megabits.truncatingRemainder(dividingBy: 1_000) == 0 ? "%.0f Gbps" : "%.1f Gbps"
                    parts.append(String(format: format, megabits / 1_000))
                } else {
                    parts.append(String(format: "%.0f Mbps", megabits))
                }
            }
        }

        if lowercased.contains("full-duplex") { parts.append("전이중") }
        else if lowercased.contains("half-duplex") { parts.append("반이중") }

        return parts.isEmpty ? rawValue : parts.joined(separator: " · ")
    }
}
