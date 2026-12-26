import Foundation
import Flutter

final class LinkPlugin: NSObject, FlutterPlugin {
    static weak var shared: LinkPlugin?

    private let channel: FlutterMethodChannel
    private var pendingLinks: [String] = []
    private var listening = false

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.follow.clash/link",
            binaryMessenger: registrar.messenger()
        )
        let instance = LinkPlugin(channel: channel)
        shared = instance
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "takeLinks":
            listening = true
            let links = pendingLinks
            pendingLinks.removeAll()
            result(links)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func handleIncomingURL(_ url: URL) {
        let value = url.absoluteString
        if listening {
            DispatchQueue.main.async { [weak self] in
                self?.channel.invokeMethod("link", arguments: value)
            }
        } else {
            pendingLinks.append(value)
        }
    }
}
