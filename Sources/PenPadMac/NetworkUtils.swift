import Foundation
import Darwin

struct NetworkInterfaceAddress: Equatable {
    let name: String
    let address: String
}

enum NetworkUtils {
    private static let priorityOrder = ["en0", "en1", "bridge100"]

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
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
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
                    if !ip.hasPrefix("169.254.") && ip != "0.0.0.0" {
                        results.append(NetworkInterfaceAddress(name: name, address: ip))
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

        return unique.sorted { lhs, rhs in
            let lIdx = priorityOrder.firstIndex(of: lhs.name) ?? priorityOrder.count
            let rIdx = priorityOrder.firstIndex(of: rhs.name) ?? priorityOrder.count
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.name < rhs.name
        }
    }

    static func primaryIPv4() -> String {
        return localIPv4Addresses().first?.address ?? "127.0.0.1"
    }
}
