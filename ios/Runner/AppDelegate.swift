import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let appRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FlClashAppPlugin") {
      AppPlugin.register(with: appRegistrar)
    }
    if let linkRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FlClashLinkPlugin") {
      LinkPlugin.register(with: linkRegistrar)
    }
    if let wifiRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FlClashWifiSsidPlugin") {
      WifiSsidPlugin.register(with: wifiRegistrar)
    }
    if let vpnRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FlClashVpnPlugin") {
      VpnPlugin.register(with: vpnRegistrar)
    }
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    LinkPlugin.shared?.handleIncomingURL(url)
    return super.application(app, open: url, options: options)
  }
}
