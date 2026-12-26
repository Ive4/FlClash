import ConcordIos
import Darwin
import Foundation
import Network
import NetworkExtension

private let kSystemControlDomain: Int32 = 2
private let kUtunOptIfName: Int32 = 2

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let session = ConcordSession()
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.follow.clash.tunnel-path-monitor")
    private var virtualDnsSet: Set<String> = []
    private var coreListening = false

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let config = resolveStartConfig(options: options)
        let ipv4Cidr = (config["ipv4Address"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "172.19.0.1/30"
        let ipv6Enabled = (config["ipv6"] as? Bool) ?? false
        let ipv6Cidr = (config["ipv6Address"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "fdfe:dcba:9876::1/126"
        let mtu = clampMtu((config["mtu"] as? NSNumber)?.intValue ?? 1500)
        let dns = (config["dns"] as? [String]).flatMap { $0.isEmpty ? nil : $0 }
            ?? (ipv6Enabled ? ["172.19.0.2", "fdfe:dcba:9876::2"] : ["172.19.0.2"])
        let dnsHijacking = (config["dnsHijacking"] as? Bool) ?? false
        let routes = (config["routes"] as? [String]) ?? ["0.0.0.0/0"]
        let excludedRoutes = (config["excludedRoutes"] as? [String]) ?? []
        let systemProxy = (config["systemProxy"] as? Bool) ?? false
        let proxyPort = (config["port"] as? NSNumber)?.intValue ?? 7890
        let bypassDomain = (config["bypassDomain"] as? [String]) ?? []
        let congestion = (config["congestionController"] as? String) ?? ""
        let hostCredential = (config["hostCredential"] as? String) ?? ""
        let controllerSecret = (config["controllerSecret"] as? String) ?? ""
        let socketPath = (config["socketPath"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? FlClashShared.extensionSocketPath()
        let token = (config["token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? FlClashShared.generateHexToken()

        virtualDnsSet = Set(dns)
        let underlyingDns = SystemDnsReader.readServers(excluding: virtualDnsSet)
        let settings = buildNetworkSettings(
            ipv4Cidr: ipv4Cidr,
            ipv6Enabled: ipv6Enabled,
            ipv6Cidr: ipv6Cidr,
            mtu: mtu,
            dns: dns,
            routes: routes,
            excludedRoutes: excludedRoutes,
            systemProxy: systemProxy,
            proxyPort: proxyPort,
            bypassDomain: bypassDomain
        )

        setTunnelNetworkSettings(settings) { [weak self] settingsError in
            guard let self = self else { return }
            if let settingsError = settingsError {
                self.failStart(settingsError, completionHandler: completionHandler)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try self.bootCore(
                        ipv4Cidr: ipv4Cidr,
                        ipv6Enabled: ipv6Enabled,
                        ipv6Cidr: ipv6Cidr,
                        mtu: mtu,
                        dns: dns,
                        dnsHijacking: dnsHijacking,
                        congestion: congestion,
                        underlyingDns: underlyingDns,
                        hostCredential: hostCredential,
                        controllerSecret: controllerSecret,
                        socketPath: socketPath,
                        token: token
                    )
                    self.startPathMonitor()
                    FlClashTunnelState.write(
                        FlClashTunnelState(
                            running: true,
                            startedAt: Int64(Date().timeIntervalSince1970 * 1000),
                            socketPath: socketPath,
                            token: token,
                            lastError: ""
                        )
                    )
                    FlClashDiagnosticLog.append("PacketTunnel started mtu=\(mtu)")
                    completionHandler(nil)
                } catch {
                    self.failStart(error, completionHandler: completionHandler)
                }
            }
        }
    }

    private func bootCore(
        ipv4Cidr: String,
        ipv6Enabled: Bool,
        ipv6Cidr: String,
        mtu: Int,
        dns: [String],
        dnsHijacking: Bool,
        congestion: String,
        underlyingDns: [String],
        hostCredential: String,
        controllerSecret: String,
        socketPath: String,
        token: String
    ) throws {
        var coreOptions = ConcordIosOptions(
            worker_threads: 2,
            memory_limit: 44 * 1024 * 1024,
            memory_safety_margin: 6 * 1024 * 1024
        )
        let startResult = concord_start(&coreOptions)
        guard startResult == 0 else {
            throw NSError(
                domain: "FlClash.PacketTunnel",
                code: Int(startResult),
                userInfo: [NSLocalizedDescriptionKey: "concord_start failed: \(startResult)"]
            )
        }
        installMemoryPressureSource()

        guard let tunFd = findTunnelFileDescriptor() else {
            throw NSError(
                domain: "FlClash.PacketTunnel",
                code: -10,
                userInfo: [NSLocalizedDescriptionKey: "Unable to obtain utun file descriptor"]
            )
        }
        let duplicatedFd = dup(tunFd)
        guard duplicatedFd >= 0 else {
            throw NSError(
                domain: "FlClash.PacketTunnel",
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "dup(tunFd) failed: \(errno)"]
            )
        }
        let handle = concord_adopt_fd(duplicatedFd)
        guard handle != 0 else {
            throw NSError(
                domain: "FlClash.PacketTunnel",
                code: -11,
                userInfo: [NSLocalizedDescriptionKey: "concord_adopt_fd returned 0"]
            )
        }

        let listenCode = socketPath.withCString { pathPtr in
            token.withCString { tokenPtr in
                concord_listen(pathPtr, tokenPtr)
            }
        }
        if listenCode == 0 {
            coreListening = true
        } else {
            FlClashDiagnosticLog.append("concord_listen returned \(listenCode)")
        }

        try session.open()
        _ = try session.call(
            "core.hello",
            params: [
                "protocol": ["min": 1, "max": 1],
                "client": ["name": "FlClash-PacketTunnel", "version": "1.0"],
            ]
        )
        let homePath = FlClashShared.homeDirectoryURL().path
        _ = try session.call("core.init", params: ["home": homePath])

        var platformInput: [String: Any] = [:]
        if !hostCredential.isEmpty {
            platformInput["hostCredential"] = hostCredential
        }
        if !controllerSecret.isEmpty {
            platformInput["secret"] = controllerSecret
        }
        do {
            _ = try session.call(
                "config.apply",
                params: [
                    "source": [
                        "replay": [
                            "platform": platformInput,
                        ],
                    ],
                ]
            )
        } catch {
            FlClashDiagnosticLog.append("config.apply replay skipped: \(error.localizedDescription)")
        }

        if !underlyingDns.isEmpty {
            _ = try? session.call(
                "network.update",
                params: [
                    "dnsServers": underlyingDns,
                    "interfaceChanged": false,
                ]
            )
        }
        _ = try session.call("engine.start")

        var addresses = [ipv4Cidr]
        if ipv6Enabled {
            addresses.append(ipv6Cidr)
        }
        var tunParams: [String: Any] = [
            "source": ["kind": "inherited", "handle": handle],
            "mtu": mtu,
            "address": addresses,
            "dns": dnsHijacking ? ["0.0.0.0"] : dns,
        ]
        if !congestion.isEmpty {
            tunParams["congestionController"] = congestion
        }
        _ = try session.call("tun.start", params: tunParams)
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        FlClashDiagnosticLog.append("PacketTunnel stopping reason=\(reason.rawValue)")
        pathMonitor?.cancel()
        pathMonitor = nil
        memoryPressureSource?.cancel()
        memoryPressureSource = nil

        _ = try? session.call("tun.stop", timeout: 3)
        _ = try? session.call("engine.stop", timeout: 3)
        session.close()
        if coreListening {
            concord_listen_stop()
            coreListening = false
        }
        FlClashTunnelState.write(.empty)
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        let message = String(data: messageData, encoding: .utf8)
        if message == "status" {
            let payload = try? JSONEncoder().encode(FlClashTunnelState.read())
            completionHandler?(payload)
            return
        }
        completionHandler?(nil)
    }

    private func installMemoryPressureSource() {
        memoryPressureSource?.cancel()
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak source] in
            guard let event = source?.data else { return }
            let level: Int32
            if event.contains(.critical) {
                level = 3
            } else if event.contains(.warning) {
                level = 2
            } else {
                level = 0
            }
            concord_memory_pressure(level)
        }
        memoryPressureSource = source
        source.resume()
    }

    private func startPathMonitor() {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            guard let self = self else { return }
            let dnsServers = SystemDnsReader.readServers(excluding: self.virtualDnsSet)
            var params: [String: Any] = ["interfaceChanged": true]
            if !dnsServers.isEmpty {
                params["dnsServers"] = dnsServers
            }
            _ = try? self.session.call("network.update", params: params, timeout: 5)
        }
        pathMonitor = monitor
        monitor.start(queue: monitorQueue)
    }

    private func resolveStartConfig(options: [String: NSObject]?) -> [String: Any] {
        if let rawData = options?["configJson"] as? Data,
           let parsed = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] {
            return parsed
        }
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration {
            return config
        }
        return [:]
    }

    private func buildNetworkSettings(
        ipv4Cidr: String,
        ipv6Enabled: Bool,
        ipv6Cidr: String,
        mtu: Int,
        dns: [String],
        routes: [String],
        excludedRoutes: [String],
        systemProxy: Bool,
        proxyPort: Int,
        bypassDomain: [String]
    ) -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: mtu)

        let v4Parts = parseCidr(ipv4Cidr, defaultPrefix: 30)
        let ipv4Settings = NEIPv4Settings(
            addresses: [v4Parts.address],
            subnetMasks: [ipv4SubnetMask(prefixLength: v4Parts.prefix)]
        )
        var includedV4: [NEIPv4Route] = []
        var includedV6: [NEIPv6Route] = []
        for route in routes {
            if route.contains(":") {
                guard ipv6Enabled else { continue }
                let parsed = parseCidr(route, defaultPrefix: 128)
                includedV6.append(
                    NEIPv6Route(
                        destinationAddress: parsed.address,
                        networkPrefixLength: NSNumber(value: parsed.prefix)
                    )
                )
            } else {
                let parsed = parseCidr(route, defaultPrefix: 32)
                includedV4.append(
                    NEIPv4Route(
                        destinationAddress: parsed.address,
                        subnetMask: ipv4SubnetMask(prefixLength: parsed.prefix)
                    )
                )
            }
        }
        if includedV4.isEmpty {
            includedV4.append(.default())
        }
        ipv4Settings.includedRoutes = includedV4

        var excludedV4: [NEIPv4Route] = []
        var excludedV6: [NEIPv6Route] = []
        for route in excludedRoutes {
            if route.contains(":") {
                guard ipv6Enabled else { continue }
                let parsed = parseCidr(route, defaultPrefix: 128)
                excludedV6.append(
                    NEIPv6Route(
                        destinationAddress: parsed.address,
                        networkPrefixLength: NSNumber(value: parsed.prefix)
                    )
                )
            } else {
                let parsed = parseCidr(route, defaultPrefix: 32)
                excludedV4.append(
                    NEIPv4Route(
                        destinationAddress: parsed.address,
                        subnetMask: ipv4SubnetMask(prefixLength: parsed.prefix)
                    )
                )
            }
        }
        if !excludedV4.isEmpty {
            ipv4Settings.excludedRoutes = excludedV4
        }
        settings.ipv4Settings = ipv4Settings

        if ipv6Enabled {
            let v6Parts = parseCidr(ipv6Cidr, defaultPrefix: 126)
            let ipv6Settings = NEIPv6Settings(
                addresses: [v6Parts.address],
                networkPrefixLengths: [NSNumber(value: v6Parts.prefix)]
            )
            ipv6Settings.includedRoutes = includedV6.isEmpty ? [.default()] : includedV6
            if !excludedV6.isEmpty {
                ipv6Settings.excludedRoutes = excludedV6
            }
            settings.ipv6Settings = ipv6Settings
        }

        let dnsSettings = NEDNSSettings(servers: dns)
        dnsSettings.matchDomains = [""]
        settings.dnsSettings = dnsSettings

        if systemProxy && proxyPort > 0 {
            let proxySettings = NEProxySettings()
            proxySettings.httpEnabled = true
            proxySettings.httpServer = NEProxyServer(address: "127.0.0.1", port: proxyPort)
            proxySettings.httpsEnabled = true
            proxySettings.httpsServer = NEProxyServer(address: "127.0.0.1", port: proxyPort)
            proxySettings.matchDomains = [""]
            if !bypassDomain.isEmpty {
                proxySettings.exceptionList = bypassDomain
            }
            settings.proxySettings = proxySettings
        }
        return settings
    }

    private func findTunnelFileDescriptor() -> Int32? {
        if let fd = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, fd >= 0 {
            return fd
        }
        var nameBuffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        for fd: Int32 in 0..<1024 {
            var length = socklen_t(nameBuffer.count)
            let rc = getsockopt(fd, kSystemControlDomain, kUtunOptIfName, &nameBuffer, &length)
            if rc == 0 {
                let name = String(cString: nameBuffer)
                if name.hasPrefix("utun") {
                    return fd
                }
            }
        }
        return nil
    }

    private func parseCidr(_ cidr: String, defaultPrefix: Int) -> (address: String, prefix: Int) {
        let parts = cidr.split(separator: "/", maxSplits: 1)
        let address = parts.first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        if parts.count > 1, let prefix = Int(parts[1].trimmingCharacters(in: .whitespaces)) {
            return (address, prefix)
        }
        return (address, defaultPrefix)
    }

    private func ipv4SubnetMask(prefixLength: Int) -> String {
        let clamped = max(0, min(32, prefixLength))
        let mask: UInt32 = clamped == 0 ? 0 : (~UInt32(0)) << (32 - clamped)
        return "\((mask >> 24) & 0xff).\((mask >> 16) & 0xff).\((mask >> 8) & 0xff).\(mask & 0xff)"
    }

    private func clampMtu(_ configured: Int) -> Int {
        if configured <= 0 {
            return 1500
        }
        return max(576, min(4096, configured))
    }

    private func failStart(_ error: Error, completionHandler: @escaping (Error?) -> Void) {
        let message = error.localizedDescription
        FlClashDiagnosticLog.append("PacketTunnel start failed: \(message)")
        FlClashTunnelState.write(
            FlClashTunnelState(
                running: false,
                startedAt: 0,
                socketPath: "",
                token: "",
                lastError: message
            )
        )
        completionHandler(error)
    }
}
