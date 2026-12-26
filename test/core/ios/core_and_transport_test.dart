import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/core/ios/core.dart';
import 'package:fl_clash/core/ios/transport.dart';
import 'package:fl_clash/core/ios/vpn_bridge.dart';
import 'package:fl_clash/core/ohos/ipc_initiator.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

VpnOptions _vpnOptions({bool enable = true}) => VpnOptions(
  enable: enable,
  port: 7890,
  ipv6: false,
  dnsHijacking: true,
  accessControlProps: const AccessControlProps(),
  allowBypass: false,
  systemProxy: false,
  bypassDomain: const [],
);

final class _FakeCoreServer {
  final ServerSocket _server;
  final List<String> methods = [];
  final String token;

  _FakeCoreServer._(this._server, this.token);

  int get port => _server.port;

  static Future<_FakeCoreServer> start(String token) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final instance = _FakeCoreServer._(server, token);
    server.listen(instance._handleClient);
    return instance;
  }

  void _handleClient(Socket socket) {
    final handshake = IpcHandshake(token);
    final decoder = OhosFrameDecoder();
    socket.listen((chunk) {
      for (final frame in decoder.add(chunk)) {
        if (!handshake.isComplete) {
          final reply = handshake.receive(frame);
          if (reply != null) {
            socket.add(encodeOhosIpcFrame(reply));
          }
          continue;
        }
        final req = jsonDecode(utf8.decode(frame)) as Map<String, Object?>;
        final id = req['id'];
        final method = req['method'] as String;
        methods.add(method);
        final response = _replyFor(id, method);
        socket.add(encodeOhosIpcFrame(utf8.encode(jsonEncode(response))));
      }
    });
  }

  Map<String, Object?> _replyFor(Object? id, String method) {
    if (method == 'core.hello') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'protocol': 1,
          'server': {
            'implementation': 'concord',
            'version': '1.0.0',
            'build': 'test',
          },
          'platform': {
            'os': 'ios',
            'privileged': false,
            'capabilities': ['tun.inherited'],
          },
          'limits': {
            'maxMessage': 16 * 1024 * 1024,
            'maxBatchBytes': 16 * 1024 * 1024,
          },
          'methods': [
            'core.hello',
            'core.releaseMemory',
            'engine.start',
            'engine.stop',
          ],
          'features': {'mitm': false, 'ech': false},
          'engine': {'state': 'stopped', 'faults': const <Object?>[]},
        },
      };
    }
    return {'jsonrpc': '2.0', 'id': id, 'result': const <String, Object?>{}};
  }

  Future<void> close() => _server.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('$packageName/vpn');
  late _FakeCoreServer localServer;
  late _FakeCoreServer extServer;
  late IosVpnBridge bridge;
  late IosSocketFrameChannel frameChannel;
  late CoreClient client;
  late IosCore core;
  var extRunning = false;
  var failStartVpn = false;
  final bridgeCalls = <String>[];

  const localToken = '0123456789abcdef0123456789abcdef';
  const extToken = 'fedcba9876543210fedcba9876543210';

  setUp(() async {
    bridgeCalls.clear();
    extRunning = false;
    failStartVpn = false;
    localServer = await _FakeCoreServer.start(localToken);
    extServer = await _FakeCoreServer.start(extToken);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          bridgeCalls.add(call.method);
          switch (call.method) {
            case 'getSharedContainerPath':
              return '/tmp/shared';
            case 'startLocalCore':
              return {'socketPath': 'local', 'token': localToken};
            case 'startVpn':
              if (failStartVpn) {
                throw PlatformException(code: 'FAILED', message: 'vpn failed');
              }
              extRunning = true;
              return {'socketPath': 'ext', 'token': extToken};
            case 'stopVpn':
              extRunning = false;
              return null;
            case 'getVpnStatus':
              return {
                'running': extRunning,
                'connecting': false,
                'startedAt': extRunning ? 42 : 0,
                'socketPath': extRunning ? 'ext' : '',
                'token': extRunning ? extToken : '',
                'lastError': '',
              };
            default:
              return null;
          }
        });

    bridge = IosVpnBridge(channel);
    frameChannel = IosSocketFrameChannel(
      bridge: bridge,
      tempDirResolver: () async => '/tmp',
      connector: (path) {
        final port = path == 'ext' ? extServer.port : localServer.port;
        return Socket.connect(InternetAddress.loopbackIPv4, port);
      },
      pollInterval: const Duration(milliseconds: 10),
      connectTimeout: const Duration(seconds: 2),
    );
    client = CoreClient(frameChannel);
    core = IosCore.scoped(bridge: bridge, channel: frameChannel, client: client);
  });

  tearDown(() async {
    await core.close();
    await localServer.close();
    await extServer.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('starts local core when extension is stopped', () async {
    await core.start();
    expect(core.vpnRunning, false);
    expect(frameChannel.activeEndpoint?.isExtension, false);
    expect(localServer.methods, contains('core.hello'));
  });

  test('attaches directly to extension when VPN is already running', () async {
    extRunning = true;
    await core.start();
    expect(core.vpnRunning, true);
    expect(frameChannel.activeEndpoint?.isExtension, true);
    expect(extServer.methods, contains('core.hello'));
    expect(localServer.methods, isEmpty);
  });

  test('switches local -> extension on startVpn and back on stopVpn', () async {
    final crashes = <String>[];
    final sub = core.crashes.listen(crashes.add);

    await core.start();
    expect(core.vpnRunning, false);

    await core.startVpn(_vpnOptions(enable: true));
    expect(core.vpnRunning, true);
    expect(frameChannel.activeEndpoint?.isExtension, true);
    expect(localServer.methods, contains('engine.stop'));
    expect(localServer.methods, contains('core.releaseMemory'));
    expect(extServer.methods, contains('core.hello'));

    await core.stopVpn();
    expect(core.vpnRunning, false);
    expect(frameChannel.activeEndpoint?.isExtension, false);
    expect(bridgeCalls, contains('stopVpn'));
    expect(crashes, isEmpty);

    await sub.cancel();
  });

  test('keeps local core in proxy-only mode when enable is false', () async {
    await core.start();
    await core.startVpn(_vpnOptions(enable: false));
    expect(core.vpnRunning, false);
    expect(frameChannel.activeEndpoint?.isExtension, false);
    expect(localServer.methods, contains('engine.start'));
    expect(bridgeCalls, isNot(contains('startVpn')));
  });

  test('rolls back to local core if startVpn fails', () async {
    await core.start();
    failStartVpn = true;
    await expectLater(
      core.startVpn(_vpnOptions(enable: true)),
      throwsA(isA<PlatformException>()),
    );
    expect(core.vpnRunning, false);
    expect(frameChannel.activeEndpoint?.isExtension, false);
    expect(bridgeCalls, contains('stopVpn'));
  });

  test('syncExternalStatus switches back to local on external stop', () async {
    extRunning = true;
    await core.start();
    expect(core.vpnRunning, true);

    await core.syncExternalStatus(const IosVpnStatus(running: false));
    expect(core.vpnRunning, false);
    expect(frameChannel.activeEndpoint?.isExtension, false);
  });
}
