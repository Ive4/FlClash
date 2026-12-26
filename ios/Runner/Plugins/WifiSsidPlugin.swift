import CoreLocation
import Flutter
import Foundation
import NetworkExtension

final class WifiSsidPlugin: NSObject, FlutterPlugin, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private var pendingPermissionResult: FlutterResult?

    override init() {
        super.init()
        locationManager.delegate = self
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.follow.clash/wifi_ssid",
            binaryMessenger: registrar.messenger()
        )
        let instance = WifiSsidPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getSsid":
            NEHotspotNetwork.fetchCurrent { network in
                DispatchQueue.main.async {
                    result(network?.ssid)
                }
            }
        case "checkPermission":
            result(permissionCode(locationManager.authorizationStatus))
        case "requestPermission":
            let status = locationManager.authorizationStatus
            if status == .notDetermined {
                pendingPermissionResult = result
                locationManager.requestWhenInUseAuthorization()
            } else {
                result(permissionCode(status))
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        guard status != .notDetermined, let callback = pendingPermissionResult else {
            return
        }
        pendingPermissionResult = nil
        callback(permissionCode(status))
    }

    private func permissionCode(_ status: CLAuthorizationStatus) -> Int {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            return 0
        case .denied, .restricted:
            return 2
        case .notDetermined:
            return 1
        @unknown default:
            return 1
        }
    }
}
