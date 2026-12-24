import 'package:fl_clash/core/ohos/vpn_bridge.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

VpnOptions _options({
  bool enable = true,
  bool ipv6 = false,
  bool dnsHijacking = true,
  String inet4Address = '',
  String inet6Address = '',
  List<String> routeAddress = const [],
  int mtu = 0,
  String congestionController = '',
  AccessControlProps accessControlProps = const AccessControlProps(),
}) {
  return VpnOptions(
    enable: enable,
    port: 7890,
    ipv6: ipv6,
    dnsHijacking: dnsHijacking,
    inet4Address: inet4Address,
    inet6Address: inet6Address,
    accessControlProps: accessControlProps,
    allowBypass: false,
    systemProxy: false,
    bypassDomain: const [],
    routeAddress: routeAddress,
    mtu: mtu,
    congestionController: congestionController,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VPN option builders', () {
    test('clamps MTU into HarmonyOS range', () {
      expect(resolveOhosVpnMtu(0), 1500);
      expect(resolveOhosVpnMtu(-10), 1500);
      expect(resolveOhosVpnMtu(200), 576);
      expect(resolveOhosVpnMtu(1400), 1400);
      expect(resolveOhosVpnMtu(9000), 1500);
    });

    test('resolves default and custom routes with DNS host routes', () {
      expect(resolveOhosVpnRoutes(_options()), ['0.0.0.0/0']);
      expect(resolveOhosVpnRoutes(_options(ipv6: true)), [
        '0.0.0.0/0',
        '::/0',
      ]);
      expect(
        resolveOhosVpnRoutes(
          _options(routeAddress: [' 10.0.0.0/8 ', '']),
        ),
        ['10.0.0.0/8', '$ohosVpnDefaultIpv4Dns/32'],
      );
      expect(
        resolveOhosVpnRoutes(
          _options(ipv6: true, routeAddress: ['192.168.0.0/16']),
        ),
        [
          '192.168.0.0/16',
          '$ohosVpnDefaultIpv4Dns/32',
          '$ohosVpnDefaultIpv6Dns/128',
        ],
      );
      expect(
        resolveOhosVpnRoutes(
          _options(routeAddress: ['10.0.0.0/8', '::/1', '8000::/2']),
        ),
        ['10.0.0.0/8', '$ohosVpnDefaultIpv4Dns/32'],
      );
      expect(
        resolveOhosVpnRoutes(
          _options(routeAddress: ['::/1', '8000::/2']),
        ),
        ['0.0.0.0/0'],
      );
      expect(
        resolveOhosVpnRoutes(
          _options(
            ipv6: true,
            inet4Address: '10.1.0.1/30',
            inet6Address: 'fd00::1/126',
            routeAddress: ['10.0.0.0/8', '::/1', '8000::/2'],
          ),
        ),
        [
          '10.0.0.0/8',
          '::/1',
          '8000::/2',
          '10.1.0.2/32',
          'fd00::2/128',
        ],
      );
    });

    test('builds VPN payload and tun.start arguments', () {
      final accept = buildOhosVpnStartPayload(
        _options(
          ipv6: true,
          inet4Address: '10.1.0.1/30',
          inet6Address: 'fd00::1/126',
          mtu: 1420,
          accessControlProps: const AccessControlProps(
            enable: true,
            mode: AccessControlMode.acceptSelected,
            acceptList: ['com.example.a'],
            rejectList: ['com.example.b'],
          ),
        ),
      );
      expect(accept['ipv4Address'], '10.1.0.1/30');
      expect(accept['ipv6Address'], 'fd00::1/126');
      expect(accept['dns'], ['10.1.0.2', 'fd00::2']);
      expect(accept['mtu'], 1420);
      expect(accept['accessControl'], {
        'enable': true,
        'mode': 'acceptSelected',
        'acceptList': ['com.example.a'],
        'rejectList': const <String>[],
      });

      final reject = buildOhosVpnStartPayload(
        _options(
          accessControlProps: const AccessControlProps(
            enable: true,
            mode: AccessControlMode.rejectSelected,
            acceptList: ['com.example.a'],
            rejectList: ['com.example.b'],
          ),
        ),
      );
      expect(reject['accessControl'], {
        'enable': true,
        'mode': 'rejectSelected',
        'acceptList': const <String>[],
        'rejectList': ['com.example.b'],
      });

      final hijackedTunArgs = buildOhosTunStartArgs(
        _options(ipv6: true, mtu: 9000, congestionController: ' bbr '),
        7,
      );
      expect(hijackedTunArgs, {
        'source': {'kind': 'inherited', 'handle': 7},
        'mtu': 1500,
        'address': [ohosVpnDefaultIpv4, ohosVpnDefaultIpv6],
        'dns': ['0.0.0.0'],
        'congestionController': 'bbr',
      });

      final directTunArgs = buildOhosTunStartArgs(
        _options(
          ipv6: true,
          dnsHijacking: false,
          mtu: 9000,
          congestionController: ' bbr ',
        ),
        7,
      );
      expect(directTunArgs, {
        'source': {'kind': 'inherited', 'handle': 7},
        'mtu': 1500,
        'address': [ohosVpnDefaultIpv4, ohosVpnDefaultIpv6],
        'dns': [ohosVpnDefaultIpv4Dns, ohosVpnDefaultIpv6Dns],
        'congestionController': 'bbr',
      });
    });
  });

  group('OhosVpnBridge', () {
    const channel = MethodChannel('test.ohos/vpn');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('forwards lifecycle, diagnostics, and validates TUN handle', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'startCore' => {
            'socketPath': '/tmp/actual.sock',
            'token': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            'ctlPath': '/tmp/actual.ctl',
          },
          'start' => {'handle': 42},
          'isRunning' => true,
          'canRecover' => true,
          'diagnostics' => 'log-line',
          _ => null,
        };
      });

      final bridge = OhosVpnBridge(channel);
      final info = await bridge.startCore(
        socketPath: '/tmp/req.sock',
        token: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        ctlPath: '/tmp/req.ctl',
      );
      expect(info.socketPath, '/tmp/actual.sock');
      expect(info.token, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
      expect(info.ctlPath, '/tmp/actual.ctl');
      expect(await bridge.startVpn(_options()), 42);
      await bridge.stopVpn();
      await bridge.stopCore();
      expect(await bridge.isRunning(), isTrue);
      expect(await bridge.canRecover(), isTrue);
      await bridge.updateTransfer();
      await bridge.logDiagnostic('hello');
      expect(await bridge.exportDiagnostics(), 'log-line');

      expect(calls.map((c) => c.method), [
        'startCore',
        'start',
        'stop',
        'stopCore',
        'isRunning',
        'canRecover',
        'updateTransfer',
        'diagnostic',
        'diagnostics',
      ]);

      messenger.setMockMethodCallHandler(channel, (_) async => {'handle': 0});
      await expectLater(
        bridge.startVpn(_options()),
        throwsA(isA<PlatformException>()),
      );
    });
  });
}
