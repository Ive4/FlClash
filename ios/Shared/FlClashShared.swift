import Foundation

enum FlClashShared {
    static let defaultAppGroupIdentifier = "group.com.follow.clash"
    static let defaultTunnelBundleIdentifier = "com.follow.clash.PacketTunnel"
    static let maxUnixSocketPathBytes = 103
    static let stateFileName = "tunnel_state.json"
    static let diagnosticFileName = "ios_diagnostics.log"

    static var appGroupIdentifier: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "FlClashAppGroupIdentifier") as? String,
           !value.isEmpty,
           !value.hasPrefix("$(") {
            return value
        }
        return defaultAppGroupIdentifier
    }

    static var tunnelBundleIdentifier: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "FlClashTunnelBundleIdentifier") as? String,
           !value.isEmpty,
           !value.hasPrefix("$(") {
            return value
        }
        return defaultTunnelBundleIdentifier
    }

    static func containerURL() -> URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            return groupURL
        }
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
    }

    static func homeDirectoryURL() -> URL {
        let dir = containerURL().appendingPathComponent("FlClash", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func shortSocketPath(preferred: String? = nil, prefix: String = "c") -> String {
        let candidates: [String] = [
            preferred,
            containerURL().appendingPathComponent("\(prefix).sock").path,
            URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("\(prefix).sock").path,
            "/tmp/fc-\(prefix)-\(generateHexToken().prefix(8)).sock",
        ].compactMap { $0 }.filter { !$0.isEmpty }
        for path in candidates where path.utf8.count <= maxUnixSocketPathBytes {
            return path
        }
        return "/tmp/fc.sock"
    }

    static func extensionSocketPath() -> String {
        shortSocketPath(prefix: "c")
    }

    static func stateFileURL() -> URL {
        homeDirectoryURL().appendingPathComponent(stateFileName)
    }

    static func diagnosticFileURL() -> URL {
        homeDirectoryURL().appendingPathComponent(diagnosticFileName)
    }

    static func generateHexToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

struct FlClashTunnelState: Codable {
    var running: Bool
    var startedAt: Int64
    var socketPath: String
    var token: String
    var lastError: String

    static let empty = FlClashTunnelState(
        running: false,
        startedAt: 0,
        socketPath: "",
        token: "",
        lastError: ""
    )

    static func read() -> FlClashTunnelState {
        let url = FlClashShared.stateFileURL()
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(FlClashTunnelState.self, from: data) else {
            return .empty
        }
        return state
    }

    static func write(_ state: FlClashTunnelState) {
        let url = FlClashShared.stateFileURL()
        guard let data = try? JSONEncoder().encode(state) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }
}

enum FlClashDiagnosticLog {
    private static let maxBytes = 128 * 1024
    private static let queue = DispatchQueue(label: "com.follow.clash.diagnostic-log")
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func append(_ message: String) {
        queue.sync {
            let url = FlClashShared.diagnosticFileURL()
            let line = "\(formatter.string(from: Date())) \(message)\n"
            guard let lineData = line.data(using: .utf8) else {
                return
            }
            if let existing = try? Data(contentsOf: url), existing.count + lineData.count > maxBytes {
                let keep = maxBytes / 2
                let tail = existing.suffix(min(existing.count, keep))
                var combined = Data(tail)
                combined.append(lineData)
                try? combined.write(to: url, options: .atomic)
                return
            }
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(lineData)
            } else {
                try? lineData.write(to: url, options: .atomic)
            }
        }
    }

    static func readAll() -> String {
        queue.sync {
            let url = FlClashShared.diagnosticFileURL()
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else {
                return ""
            }
            return text
        }
    }
}
