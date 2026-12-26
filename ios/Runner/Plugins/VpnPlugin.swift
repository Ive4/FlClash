import ConcordIos
import Flutter
import Foundation
import NetworkExtension

final class VpnPlugin: NSObject, FlutterPlugin {
    private let channel: FlutterMethodChannel
    private let lock = NSLock()
    private var localCoreStarted = false
    private var localSocketPath = ""
    private var localToken = ""
    private var statusObserver: NSObjectProtocol?
    private var currentManager: NETunnelProviderManager?

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.emitStatusChange()
        }
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.follow.clash/vpn",
            binaryMessenger: registrar.messenger()
        )
        let instance = VpnPlugin(channel: channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getSharedContainerPath":
            result(FlClashShared.homeDirectoryURL().path)
        case "startLocalCore":
            guard let args = call.arguments as? [String: Any],
                  let socketPath = args["socketPath"] as? String,
                  let token = args["token"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "Missing socketPath or token", details: nil))
                return
            }
            startLocalCore(socketPath: socketPath, token: token, result: result)
        case "startVpn":
            guard let args = call.arguments as? [String: Any] else {
                result(FlutterError(code: "INVALID_ARGS", message: "Missing startVpn arguments", details: nil))
                return
            }
            startVpn(options: args, result: result)
        case "stopVpn":
            stopVpn(result: result)
        case "getVpnStatus":
            fetchVpnStatus { status in
                result(status)
            }
        case "diagnostic":
            if let args = call.arguments as? [String: Any],
               let message = args["message"] as? String {
                FlClashDiagnosticLog.append("[flutter] \(message)")
            }
            result(nil)
        case "diagnostics":
            result(FlClashDiagnosticLog.readAll())
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startLocalCore(socketPath: String, token: String, result: @escaping FlutterResult) {
        lock.lock()
        defer { lock.unlock() }
        if localCoreStarted {
            result(["socketPath": localSocketPath, "token": localToken])
            return
        }
        let startCode = concord_start(nil)
        if startCode != 0 {
            result(FlutterError(code: "CONCORD_START_FAILED", message: "concord_start returned \(startCode)", details: nil))
            return
        }
        let resolvedSocketPath = FlClashShared.shortSocketPath(
            preferred: socketPath,
            prefix: "lc"
        )
        let listenCode = resolvedSocketPath.withCString { pathPtr in
            token.withCString { tokenPtr in
                concord_listen(pathPtr, tokenPtr)
            }
        }
        if listenCode != 0 {
            result(FlutterError(code: "CONCORD_LISTEN_FAILED", message: "concord_listen returned \(listenCode)", details: nil))
            return
        }
        localCoreStarted = true
        localSocketPath = resolvedSocketPath
        localToken = token
        FlClashDiagnosticLog.append("local core started at \(resolvedSocketPath)")
        result(["socketPath": resolvedSocketPath, "token": token])
    }

    private func loadOrCreateManager(completion: @escaping (NETunnelProviderManager?, Error?) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            if let error = error {
                completion(nil, error)
                return
            }
            let bundleId = FlClashShared.tunnelBundleIdentifier
            let existing = managers?.first { manager in
                (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == bundleId
            }
            let manager = existing ?? NETunnelProviderManager()
            self?.currentManager = manager
            completion(manager, nil)
        }
    }

    private func startVpn(options: [String: Any], result: @escaping FlutterResult) {
        let socketPath = (options["socketPath"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? FlClashShared.extensionSocketPath()
        let token = (options["token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? FlClashShared.generateHexToken()

        var config = options
        config["socketPath"] = socketPath
        config["token"] = token

        loadOrCreateManager { [weak self] manager, error in
            guard let self = self else { return }
            if let error = error {
                result(FlutterError(code: "VPN_LOAD_FAILED", message: error.localizedDescription, details: nil))
                return
            }
            guard let manager = manager else {
                result(FlutterError(code: "VPN_MANAGER_MISSING", message: "Unable to create NETunnelProviderManager", details: nil))
                return
            }
            let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
            proto.providerBundleIdentifier = FlClashShared.tunnelBundleIdentifier
            proto.serverAddress = "FlClash"
            proto.providerConfiguration = config
            manager.protocolConfiguration = proto
            manager.localizedDescription = "FlClash"
            manager.isEnabled = true

            manager.saveToPreferences { saveError in
                if let saveError = saveError {
                    result(FlutterError(code: "VPN_SAVE_FAILED", message: saveError.localizedDescription, details: nil))
                    return
                }
                manager.loadFromPreferences { loadError in
                    if let loadError = loadError {
                        result(FlutterError(code: "VPN_RELOAD_FAILED", message: loadError.localizedDescription, details: nil))
                        return
                    }
                    var startOptions: [String: NSObject] = [:]
                    if let data = try? JSONSerialization.data(withJSONObject: config) {
                        startOptions["configJson"] = data as NSData
                    }
                    do {
                        try (manager.connection as? NETunnelProviderSession)?.startVPNTunnel(options: startOptions)
                    } catch {
                        FlClashDiagnosticLog.append("startVPNTunnel failed: \(error.localizedDescription)")
                        result(FlutterError(code: "VPN_START_FAILED", message: error.localizedDescription, details: nil))
                        return
                    }
                    self.waitForTunnelConnected(
                        manager: manager,
                        socketPath: socketPath,
                        token: token,
                        deadline: Date().addingTimeInterval(20),
                        result: result
                    )
                }
            }
        }
    }

    private func waitForTunnelConnected(
        manager: NETunnelProviderManager,
        socketPath: String,
        token: String,
        deadline: Date,
        result: @escaping FlutterResult
    ) {
        let status = manager.connection.status
        if status == .connected {
            let state = FlClashTunnelState.read()
            result([
                "socketPath": state.socketPath.isEmpty ? socketPath : state.socketPath,
                "token": state.token.isEmpty ? token : state.token,
            ])
            return
        }
        if status == .disconnected || status == .invalid {
            let state = FlClashTunnelState.read()
            let message = state.lastError.isEmpty ? "VPN tunnel disconnected before becoming ready" : state.lastError
            result(FlutterError(code: "VPN_START_ABORTED", message: message, details: nil))
            return
        }
        if Date() >= deadline {
            result(FlutterError(code: "VPN_START_TIMEOUT", message: "Timed out waiting for VPN tunnel connection", details: nil))
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.waitForTunnelConnected(
                manager: manager,
                socketPath: socketPath,
                token: token,
                deadline: deadline,
                result: result
            )
        }
    }

    private func stopVpn(result: @escaping FlutterResult) {
        loadOrCreateManager { manager, error in
            if let error = error {
                result(FlutterError(code: "VPN_LOAD_FAILED", message: error.localizedDescription, details: nil))
                return
            }
            manager?.connection.stopVPNTunnel()
            FlClashDiagnosticLog.append("stopVPNTunnel requested")
            result(nil)
        }
    }

    private func fetchVpnStatus(completion: @escaping ([String: Any]) -> Void) {
        loadOrCreateManager { manager, _ in
            let connectionStatus = manager?.connection.status ?? .invalid
            let state = FlClashTunnelState.read()
            let isRunning = connectionStatus == .connected
            let isConnecting = connectionStatus == .connecting || connectionStatus == .reasserting
            completion([
                "running": isRunning,
                "connecting": isConnecting,
                "startedAt": isRunning ? state.startedAt : 0,
                "socketPath": isRunning ? state.socketPath : "",
                "token": isRunning ? state.token : "",
                "lastError": state.lastError,
            ])
        }
    }

    private func emitStatusChange() {
        fetchVpnStatus { [weak self] status in
            self?.channel.invokeMethod("vpnStatusChanged", arguments: status)
        }
    }

    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
