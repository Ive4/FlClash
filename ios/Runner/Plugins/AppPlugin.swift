import Foundation
import Flutter
import Network
import UIKit

final class AppPlugin: NSObject, FlutterPlugin {
    private let channel: FlutterMethodChannel
    private let registrar: FlutterPluginRegistrar
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.follow.clash.network-monitor")

    init(channel: FlutterMethodChannel, registrar: FlutterPluginRegistrar) {
        self.channel = channel
        self.registrar = registrar
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.follow.clash/app",
            binaryMessenger: registrar.messenger()
        )
        let instance = AppPlugin(channel: channel, registrar: registrar)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getDeviceInfo":
            let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            result(["sdkInt": major, "isTelevision": false])
        case "getDeviceNames":
            let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let model = UIDevice.current.model.trimmingCharacters(in: .whitespacesAndNewlines)
            var names: [String] = []
            if !name.isEmpty {
                names.append(name)
            }
            if !model.isEmpty && !names.contains(model) {
                names.append(model)
            }
            result(names)
        case "watchNetwork":
            let enable = (call.arguments as? Bool) ?? false
            if enable {
                startMonitoringNetwork()
            } else {
                stopMonitoringNetwork()
            }
            result(true)
        case "openAppSettings":
            guard let url = URL(string: UIApplication.openSettingsURLString) else {
                result(false)
                return
            }
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:]) { success in
                    result(success)
                }
            }
        case "extractAsset":
            guard let args = call.arguments as? [String: Any],
                  let asset = args["asset"] as? String,
                  let targetPath = args["path"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "Missing asset or path", details: nil))
                return
            }
            extractAsset(asset: asset, targetPath: targetPath, result: result)
        case "getPackages", "getChinaPackageNames":
            result("[]")
        case "isInstalledAppsPermissionGranted", "requestLocalNetworkPermission":
            result(true)
        case "requestInstalledAppsPermission", "isBootRestoreEnabled", "setBootRestore",
             "hasRootAccess", "removeCaCertificateWithRoot", "canRequestPackageInstalls",
             "openInstallPermissionSettings", "openCertificateSettings",
             "updateExcludeFromRecents", "initShortcuts", "tip", "moveTaskToBack":
            result(false)
        case "getLastExitInfo", "getPackageIcon", "getPackageLabel",
             "installCaCertificateWithRoot", "installCaCertificate", "installPackage":
            result(nil)
        case "locateCaCertificate":
            result(["user": false, "system": false, "root": false])
        case "clearDownloads":
            result(true)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func extractAsset(asset: String, targetPath: String, result: @escaping FlutterResult) {
        let key = registrar.lookupKey(forAsset: asset)
        guard let sourcePath = Bundle.main.path(forResource: key, ofType: nil) else {
            result(FlutterError(code: "ASSET_NOT_FOUND", message: "Asset not found: \(asset)", details: nil))
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let fileManager = FileManager.default
            let targetURL = URL(fileURLWithPath: targetPath)
            do {
                try fileManager.createDirectory(
                    at: targetURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if fileManager.fileExists(atPath: targetPath) {
                    try fileManager.removeItem(atPath: targetPath)
                }
                try fileManager.copyItem(atPath: sourcePath, toPath: targetPath)
                DispatchQueue.main.async {
                    result(true)
                }
            } catch {
                DispatchQueue.main.async {
                    result(FlutterError(code: "EXTRACT_FAILED", message: error.localizedDescription, details: nil))
                }
            }
        }
    }

    private func startMonitoringNetwork() {
        stopMonitoringNetwork()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi)
            let vpn = path.usesInterfaceType(.other)
            DispatchQueue.main.async {
                self?.channel.invokeMethod("networkChanged", arguments: ["wifi": wifi, "vpn": vpn])
            }
        }
        pathMonitor = monitor
        monitor.start(queue: monitorQueue)
    }

    private func stopMonitoringNetwork() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    deinit {
        stopMonitoringNetwork()
    }
}
