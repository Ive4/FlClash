import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/ios/vpn_bridge.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

VpnOptions _options({
  bool enable = true,
  bool ipv6 = false,
  bool dnsHijacking = true,
  bool systemProxy = false,
  int port = 7890,
  int mtu = 0,
  String inet4Address = '',
  String inet6Address = '',
  List<String> routeAddress = const [],
  List<String> bypassDomain = const [],
  String congestionController = '',
}) => VpnOptions(
  enable: enable,
  port: port,
  ipv6: ipv6,
  dnsHijacking: dnsHijacking,
  inet4Address: inet4Address,
  inet6Address: inet6Address,
  accessControlProps: const AccessControlProps(),
  allowBypass: false,
  systemProxy: systemProxy,
  bypassDomain: bypassDomain,
  routeAddress: routeAddress,
  mtu: mtu,
  congestionController: congestionController,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('iOS VPN pure helpers', () {
    test('clamps MTU within iOS bounds', () {
      expect(resolveIosVpnMtu(0), iosVpnDefaultMtu);
      expect(resolveIosVpnMtu(-10), iosVpnDefaultMtu);
      expect(resolveIosVpnMtu(300), iosVpnMinMtu);
      expect(resolveIosVpnMtu(1420), 1420);
      expect(resolveIosVpnMtu(9000), iosVpnMaxMtu);
    });

    test('derives DNS address from CIDR or falls back', () {
      expect(
        resolveIosDnsForCidr(
          '172.19.0.1/30',
          ipv6: false,
          fallback: iosVpnDefaultIpv4Dns,
        ),
        '172.19.0.2',
      );
      expect(
        resolveIosDnsForCidr(
          '10.0.0.1/24',
          ipv6: false,
          fallback: iosVpnDefaultIpv4Dns,
        ),
        '10.0.0.2',
      );
      expect(
        resolveIosDnsForCidr(
          'invalid',
          ipv6: false,
          fallback: iosVpnDefaultIpv4Dns,
        ),
        iosVpnDefaultIpv4Dns,
      );
      expect(
        resolveIosDnsForCidr(
          'fdfe:dcba:9876::1/126',
          ipv6: true,
          fallback: iosVpnDefaultIpv6Dns,
        ),
        'fdfe:dcba:9876::2',
      );
    });

    test('computes default and custom routes with DNS host routes', () {
      expect(resolveIosVpnRoutes(_options(ipv6: false)), ['0.0.0.0/0']);
      expect(resolveIosVpnRoutes(_options(ipv6: true)), ['0.0.0.0/0', '::/0']);
      expect(
        resolveIosVpnRoutes(
          _options(
            ipv6: false,
            routeAddress: const ['10.0.0.0/8', 'fd00::/8'],
          ),
        ),
        ['10.0.0.0/8', '172.19.0.2/32'],
      );
      expect(
        resolveIosVpnRoutes(
          _options(
            ipv6: true,
            inet4Address: '10.8.0.1/30',
            inet6Address: 'fd00:1::1/126',
            routeAddress: const ['10.0.0.0/8', 'fd00::/8'],
          ),
        ),
        ['10.0.0.0/8', 'fd00::/8', '10.8.0.2/32', 'fd00:1::2/128'],
      );
    });

    test('filters excluded routes by ipv6 flag', () {
      const excluded = ['192.168.0.0/16', 'fe80::/10', '  ', '10.0.0.0/8'];
      expect(resolveIosExcludedRoutes(excluded, ipv6: false), [
        '192.168.0.0/16',
        '10.0.0.0/8',
      ]);
      expect(resolveIosExcludedRoutes(excluded, ipv6: true), [
        '192.168.0.0/16',
        'fe80::/10',
        '10.0.0.0/8',
      ]);
    });

    test('builds VPN start payload and tun.start args', () {
      final opts = _options(
        ipv6: true,
        dnsHijacking: false,
        systemProxy: true,
        port: 7897,
        mtu: 1400,
        bypassDomain: const ['localhost'],
        congestionController: 'bbr',
      );
      final payload = buildIosVpnStartPayload(
        opts,
        excludedRoutes: const ['192.168.1.0/24'],
      );
      expect(payload['ipv4Address'], iosVpnDefaultIpv4);
      expect(payload['ipv6Address'], iosVpnDefaultIpv6);
      expect(payload['ipv6'], true);
      expect(payload['dns'], [iosVpnDefaultIpv4Dns, iosVpnDefaultIpv6Dns]);
      expect(payload['excludedRoutes'], ['192.168.1.0/24']);
      expect(payload['mtu'], 1400);
      expect(payload['systemProxy'], true);
      expect(payload['port'], 7897);
      expect(payload['bypassDomain'], ['localhost']);
      expect(payload['congestionController'], 'bbr');

      final tunArgs = buildIosTunStartArgs(opts, 42);
      expect(tunArgs['source'], {'kind': 'inherited', 'handle': 42});
      expect(tunArgs['mtu'], 1400);
      expect(tunArgs['address'], [iosVpnDefaultIpv4, iosVpnDefaultIpv6]);
      expect(tunArgs['dns'], [iosVpnDefaultIpv4Dns, iosVpnDefaultIpv6Dns]);
      expect(tunArgs['congestionController'], 'bbr');
    });

    test('uses 0.0.0.0 DNS when dnsHijacking is enabled', () {
      final tunArgs = buildIosTunStartArgs(_options(dnsHijacking: true), 7);
      expect(tunArgs['dns'], ['0.0.0.0']);
    });
  });

  group('IosVpnBridge', () {
    const channel = MethodChannel('$packageName/vpn');
    final calls = <MethodCall>[];
    late IosVpnBridge bridge;

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'getSharedContainerPath' => '/tmp/group/FlClash',
              'startLocalCore' => {
                'socketPath': '/tmp/c.sock',
                'token': '0123456789abcdef0123456789abcdef',
              },
              'startVpn' => {
                'socketPath': '/tmp/group/c.sock',
                'token': 'fedcba9876543210fedcba9876543210',
              },
              'getVpnStatus' => {
                'running': true,
                'connecting': false,
                'startedAt': 12345,
                'socketPath': '/tmp/group/c.sock',
                'token': 'fedcba9876543210fedcba9876543210',
                'lastError': '',
              },
              'diagnostics' => 'diag line',
              _ => null,
            };
          });
      bridge = IosVpnBridge(channel);
    });

    tearDown(() async {
      await bridge.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('invokes native methods and decodes responses', () async {
      expect(await bridge.getSharedContainerPath(), '/tmp/group/FlClash');

      final local = await bridge.startLocalCore(
        socketPath: '/tmp/c.sock',
        token: '0123456789abcdef0123456789abcdef',
      );
      expect(local.isExtension, false);
      expect(local.socketPath, '/tmp/c.sock');

      final ext = await bridge.startVpn(
        options: _options(),
        socketPath: '/tmp/group/c.sock',
        token: 'fedcba9876543210fedcba9876543210',
        excludedRoutes: const ['10.0.0.0/8'],
        hostCredential: 'user:pass',
        controllerSecret: 'secret',
      );
      expect(ext.isExtension, true);
      expect(ext.socketPath, '/tmp/group/c.sock');

      final status = await bridge.getVpnStatus();
      expect(status.running, true);
      expect(status.startedAt, 12345);
      expect(status.extensionEndpoint?.isExtension, true);

      await bridge.logDiagnostic('hello');
      expect(await bridge.exportDiagnostics(), 'diag line');
      await bridge.stopVpn();

      expect(calls.map((c) => c.method), [
        'getSharedContainerPath',
        'startLocalCore',
        'startVpn',
        'getVpnStatus',
        'diagnostic',
        'diagnostics',
        'stopVpn',
      ]);
    });

    test('emits vpnStatusChanged events on statusChanges stream', () async {
      final completer = Completer<IosVpnStatus>();
      final sub = bridge.statusChanges.listen(completer.complete);

      const codec = StandardMethodCodec();
      final bytes = codec.encodeMethodCall(
        const MethodCall('vpnStatusChanged', {
          'running': true,
          'connecting': false,
          'startedAt': 999,
          'socketPath': '/tmp/group/c.sock',
          'token': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          'lastError': '',
        }),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(channel.name, bytes, (_) {});

      final status = await completer.future;
      expect(status.running, true);
      expect(status.startedAt, 999);
      await sub.cancel();
    });
  });
}
