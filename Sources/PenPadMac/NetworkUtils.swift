import Foundation
import Darwin

struct NetworkInterfaceAddress: Equatable {
    let name: String
    let address: String
    let isUSB: Bool

    var displayLabel: String {
        if isUSB {
            return "🔌 USB-C (\(name)) — \(address)"
        }
        if name == "en0" {
            return "📶 Wi-Fi (\(name)) — \(address)"
        }
        return "\(name) — \(address)"
    }
}

enum NetworkUtils {
    private static let priorityOrder = ["en0", "en1", "bridge100"]
    private static let excludedPrefixes = ["utun", "ipsec", "ppp", "awdl", "llw", "anpi", "lo"]

    static func isExcludedInterface(_ name: String) -> Bool {
        return excludedPrefixes.contains { name.hasPrefix($0) }
    }

    static func isUSBCableCandidate(name: String, ip: String) -> Bool {
        return name.hasPrefix("en") && name != "en0" && ip.hasPrefix("169.254.")
    }

    static func sortInterfaces(_ items: [NetworkInterfaceAddress]) -> [NetworkInterfaceAddress] {
        return items.sorted { lhs, rhs in
            if lhs.isUSB != rhs.isUSB {
                return lhs.isUSB && !rhs.isUSB
            }
            let lIdx = priorityOrder.firstIndex(of: lhs.name) ?? priorityOrder.count
            let rIdx = priorityOrder.firstIndex(of: rhs.name) ?? priorityOrder.count
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.name < rhs.name
        }
    }

    static func localIPv4Addresses() -> [NetworkInterfaceAddress] {
        var results: [NetworkInterfaceAddress] = []
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return results
        }
        defer { freeifaddrs(ifaddrPtr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if !isExcludedInterface(name) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let res = getnameinfo(
                        addr,
                        socklen_t(addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    if res == 0 {
                        let ip = String(cString: hostname)
                        if ip != "0.0.0.0" {
                            let isUSB = isUSBCableCandidate(name: name, ip: ip)
                            // Allow 169.254.x.x only on non-en0 en* interfaces (iPad USB-C Ethernet)
                            if isUSB || !ip.hasPrefix("169.254.") {
                                results.append(NetworkInterfaceAddress(name: name, address: ip, isUSB: isUSB))
                            }
                        }
                    }
                }
            }
            ptr = interface.ifa_next
        }

        // Deduplicate while keeping order
        var seen = Set<String>()
        let unique = results.filter { item in
            let key = "\(item.name):\(item.address)"
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }

        return sortInterfaces(unique)
    }

    static func normalizeBonjourHost(_ raw: String) -> String? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !trimmed.isEmpty, trimmed.lowercased() != "localhost" else { return nil }
        if trimmed.lowercased().hasSuffix(".local") {
            return trimmed
        }
        let firstLabel = trimmed.split(separator: ".").first.map(String.init) ?? trimmed
        guard !firstLabel.isEmpty, firstLabel.lowercased() != "localhost" else { return nil }
        return "\(firstLabel).local"
    }

    static func localBonjourHost() -> String? {
        return normalizeBonjourHost(ProcessInfo.processInfo.hostName)
    }

    static func primaryIPv4() -> String {
        return localIPv4Addresses().first?.address ?? "127.0.0.1"
    }
}
