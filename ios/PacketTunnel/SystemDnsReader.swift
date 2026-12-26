import ConcordIos
import Darwin
import Foundation

enum SystemDnsReader {
    static func readServers(excluding virtualAddresses: Set<String> = []) -> [String] {
        guard let rawState = calloc(1, MemoryLayout<__res_9_state>.size) else {
            return []
        }
        defer {
            free(rawState)
        }
        let statePtr = rawState.assumingMemoryBound(to: __res_9_state.self)
        let status = res_9_ninit(statePtr)
        guard status == 0 else {
            return []
        }
        defer {
            res_9_ndestroy(statePtr)
        }

        let maxCount = Int(MAXNS)
        var servers = [res_9_sockaddr_union](repeating: res_9_sockaddr_union(), count: maxCount)
        let count = Int(res_9_getservers(statePtr, &servers, Int32(maxCount)))
        guard count > 0 else {
            return []
        }

        var results: [String] = []
        var seen: Set<String> = []
        for index in 0..<min(count, maxCount) {
            var entry = servers[index]
            let family = Int32(entry.sin.sin_family)
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let converted: UnsafePointer<CChar>?
            if family == AF_INET {
                converted = withUnsafePointer(to: &entry.sin.sin_addr) { ptr in
                    inet_ntop(AF_INET, ptr, &buffer, socklen_t(buffer.count))
                }
            } else if family == AF_INET6 {
                converted = withUnsafePointer(to: &entry.sin6.sin6_addr) { ptr in
                    inet_ntop(AF_INET6, ptr, &buffer, socklen_t(buffer.count))
                }
            } else {
                converted = nil
            }
            guard let converted = converted else {
                continue
            }
            let address = String(cString: converted)
            if address.isEmpty
                || address == "0.0.0.0"
                || address == "::"
                || address == "127.0.0.1"
                || address == "::1"
                || virtualAddresses.contains(address)
                || seen.contains(address) {
                continue
            }
            seen.insert(address)
            results.append(address)
        }
        return results
    }
}
