import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/ohos/core.dart';
import 'package:fl_clash/core/ohos/ipc_initiator.dart';
import 'package:fl_clash/core/ohos/transport.dart';
import 'package:fl_clash/core/ohos/vpn_bridge.dart';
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
  bool failTunStart = false;
  Socket? _peer;
  final String token;
  bool sendTrailingFrame = false;

  _FakeCoreServer._(this._server, this.token);

  int get port => _server.port;

  static Future<_FakeCoreServer> start(String token) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final instance = _FakeCoreServer._(server, token);
    server.listen(instance._handleClient);
    return instance;
  }

  void _handleClient(Socket socket) {
    _peer = socket;
    final handshake = IpcHandshake(token);
    final decoder = OhosFrameDecoder();
    socket.listen((chunk) {
      for (final frame in decoder.add(chunk)) {
        if (!handshake.isComplete) {
          final reply = handshake.receive(frame);
          if (reply != null) {
            socket.add(encodeOhosIpcFrame(reply));
            if (sendTrailingFrame) {
              socket.add(
                encodeOhosIpcFrame(
                  utf8.encode(
                    jsonEncode({
                      'jsonrpc': '2.0',
                      'method': r'$/event',
                      'params': {'sub': 99},
                    }),
                  ),
                ),
              );
            }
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
            'os': 'ohos',
            'privileged': false,
            'capabilities': ['tun.inherited'],
          },
          'limits': {
            'maxMessage': 16 * 1024 * 1024,
            'maxBatchBytes': 16 * 1024 * 1024,
          },
          'methods': ['core.hello', 'engine.start', 'engine.stop', 'tun.start', 'tun.stop'],
          'features': {'mitm': false, 'ech': false},
          'engine': {'state': 'stopped', 'faults': const <Object?>[]},
        },
      };
    }
    if (method == 'tun.start' && failTunStart) {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': -32000, 'message': 'tun failed'},
      };
    }
    return {'jsonrpc': '2.0', 'id': id, 'result': const <String, Object?>{}};
  }

  void dropPeer() => _peer?.destroy();

  Future<void> close() async {
    _peer?.destroy();
    await _server.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const token = '0123456789abcdef0123456789abcdef';
  const channel = MethodChannel('test.ohos.core/vpn');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _FakeCoreServer server;
  late List<String> bridgeCalls;

  setUp(() async {
    server = await _FakeCoreServer.start(token);
    bridgeCalls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      bridgeCalls.add(call.method);
      return switch (call.method) {
        'startCore' => {
          'socketPath': '/tmp/fake.sock',
          'token': token,
          'ctlPath': '/tmp/fake.ctl',
        },
        'start' => {'handle': 7},
        'isRunning' => true,
        'canRecover' => false,
        'diagnostics' => 'diag',
        _ => null,
      };
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await server.close();
  });

  OhosCore makeCore() {
    final bridge = OhosVpnBridge(channel);
    final frameChannel = OhosSocketFrameChannel(
      bridge: bridge,
      connector: (_) => Socket.connect(InternetAddress.loopbackIPv4, server.port),
      tempDirResolver: () async => '/tmp',
      pollInterval: const Duration(milliseconds: 10),
      connectTimeout: const Duration(seconds: 5),
    );
    final client = CoreClient(frameChannel);
    return OhosCore.scoped(
      bridge: bridge,
      channel: frameChannel,
      client: client,
    );
  }

  test('preserves trailing frame sent with handshake challenge', () async {
    server.sendTrailingFrame = true;
    final frameChannel = OhosSocketFrameChannel(
      bridge: OhosVpnBridge(channel),
      connector: (_) => Socket.connect(InternetAddress.loopbackIPv4, server.port),
      tempDirResolver: () async => '/tmp',
    );
    final events = <ChannelEvent>[];
    final frames = <Uint8List>[];
    final evSub = frameChannel.events.listen(events.add);
    final frSub = frameChannel.frames.listen(frames.add);

    final gen = await frameChannel.waitUntilConnected(
      const Duration(seconds: 5),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(gen, 1);
    expect(events.first, isA<ChannelConnected>());
    expect(frames, hasLength(1));
    expect(utf8.decode(frames.single), contains(r'$/event'));

    await evSub.cancel();
    await frSub.cancel();
    await frameChannel.close();
  });

  test('manages lifecycle, VPN start/stop, proxy-only, and rollback', () async {
    final core = makeCore();
    final crashes = <String>[];
    final crashSub = core.crashes.listen(crashes.add);

    final started = await core.start();
    expect(started.outcome, CoreLifecycleOutcome.applied);
    expect((await core.start()).outcome, CoreLifecycleOutcome.coalesced);
    expect(core.lifecycleRevision, 2);

    await core.startVpn(_vpnOptions(enable: false));
    expect(core.vpnRunning, isFalse);
    expect(bridgeCalls, isNot(contains('start')));
    await core.stopVpn();

    await core.startVpn(_vpnOptions());
    expect(core.vpnRunning, isTrue);
    expect(core.runningVpnOptions, isNotNull);
    expect(server.methods, containsAll(['core.hello', 'engine.start', 'tun.start']));
    await core.stopVpn();
    expect(core.vpnRunning, isFalse);

    server.failTunStart = true;
    await expectLater(core.startVpn(_vpnOptions()), throwsA(anything));
    expect(core.vpnRunning, isFalse);
    expect(bridgeCalls.where((m) => m == 'stop').length, greaterThanOrEqualTo(2));

    expect(await core.isVpnRunning(), isTrue);
    expect(await core.canRecover(), isFalse);
    await core.updateTransfer();
    await core.logDiagnostic('note');
    expect(await core.exportDiagnostics(), 'diag');

    final restarted = await core.restart();
    expect(restarted.outcome, CoreLifecycleOutcome.applied);
    server.dropPeer();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(crashes, hasLength(1));

    await crashSub.cancel();
    await core.close();
    expect(bridgeCalls, contains('stopCore'));
  });
}
