import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';

const ohosVpnDefaultIpv4 = '172.19.0.1/30';
const ohosVpnDefaultIpv4Dns = '172.19.0.2';
const ohosVpnDefaultIpv6 = 'fdfe:dcba:9876::1/126';
const ohosVpnDefaultIpv6Dns = 'fdfe:dcba:9876::2';
const ohosVpnMinMtu = 576;
const ohosVpnMaxMtu = 1500;
const ohosVpnDefaultMtu = 1500;

int resolveOhosVpnMtu(int configuredMtu) {
  if (configuredMtu <= 0) {
    return ohosVpnDefaultMtu;
  }
  return configuredMtu.clamp(ohosVpnMinMtu, ohosVpnMaxMtu);
}

String resolveOhosDnsForCidr(
  String cidr, {
  required bool ipv6,
  required String fallback,
}) {
  final literal = cidr.split('/').first.trim();
  if (literal.isEmpty) {
    return fallback;
  }
  final parsed = InternetAddress.tryParse(literal);
  final expectedLength = ipv6 ? 16 : 4;
  if (parsed == null || parsed.rawAddress.length != expectedLength) {
    return fallback;
  }
  final bytes = Uint8List.fromList(parsed.rawAddress);
  var carry = 1;
  for (var i = bytes.length - 1; i >= 0 && carry > 0; i--) {
    final sum = bytes[i] + carry;
    bytes[i] = sum & 0xff;
    carry = sum >> 8;
  }
  if (carry != 0) {
    return fallback;
  }
  final next = InternetAddress.fromRawAddress(bytes);
  if (next.isLoopback || next.isMulticast) {
    return fallback;
  }
  return next.address;
}

List<String> resolveOhosVpnRoutes(VpnOptions options) {
  final defaultRoutes = <String>['0.0.0.0/0', if (options.ipv6) '::/0'];
  final custom = options.routeAddress
      .map((entry) => entry.trim())
      .where(
        (entry) => entry.isNotEmpty && (options.ipv6 || !entry.contains(':')),
      )
      .toList();
  if (custom.isEmpty) {
    return defaultRoutes;
  }
  final v4Dns = resolveOhosDnsForCidr(
    options.inet4Address,
    ipv6: false,
    fallback: ohosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveOhosDnsForCidr(
    options.inet6Address,
    ipv6: true,
    fallback: ohosVpnDefaultIpv6Dns,
  );
  final routes = <String>{
    ...custom,
    '$v4Dns/32',
    if (options.ipv6) '$v6Dns/128',
  };
  return routes.toList(growable: false);
}

Map<String, Object?> buildOhosVpnStartPayload(VpnOptions options) {
  final effective = options.effective;
  final inet4 = effective.inet4Address.trim().isNotEmpty
      ? effective.inet4Address.trim()
      : ohosVpnDefaultIpv4;
  final inet6 = effective.inet6Address.trim().isNotEmpty
      ? effective.inet6Address.trim()
      : ohosVpnDefaultIpv6;
  final access = effective.accessControlProps;
  final v4Dns = resolveOhosDnsForCidr(
    inet4,
    ipv6: false,
    fallback: ohosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveOhosDnsForCidr(
    inet6,
    ipv6: true,
    fallback: ohosVpnDefaultIpv6Dns,
  );
  final dns = <String>[
    v4Dns,
    if (effective.ipv6) v6Dns,
  ];
  return {
    'ipv4Address': inet4,
    if (effective.ipv6) 'ipv6Address': inet6,
    'ipv6': effective.ipv6,
    'dns': dns,
    'routes': resolveOhosVpnRoutes(effective),
    'mtu': resolveOhosVpnMtu(effective.mtu),
    'accessControl': {
      'enable': access.enable,
      'mode': access.mode == AccessControlMode.acceptSelected
          ? 'acceptSelected'
          : 'rejectSelected',
      'acceptList': access.acceptList,
      'rejectList': access.rejectList,
    },
  };
}

Map<String, Object?> buildOhosTunStartArgs(VpnOptions options, int handle) {
  final effective = options.effective;
  final inet4 = effective.inet4Address.trim().isNotEmpty
      ? effective.inet4Address.trim()
      : ohosVpnDefaultIpv4;
  final inet6 = effective.inet6Address.trim().isNotEmpty
      ? effective.inet6Address.trim()
      : ohosVpnDefaultIpv6;
  final addresses = <String>[inet4, if (effective.ipv6) inet6];
  final v4Dns = resolveOhosDnsForCidr(
    inet4,
    ipv6: false,
    fallback: ohosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveOhosDnsForCidr(
    inet6,
    ipv6: true,
    fallback: ohosVpnDefaultIpv6Dns,
  );
  final dns = effective.dnsHijacking
      ? const <String>['0.0.0.0']
      : <String>[v4Dns, if (effective.ipv6) v6Dns];
  final congestion = effective.congestionController.trim();
  return {
    'source': {'kind': 'inherited', 'handle': handle},
    'mtu': resolveOhosVpnMtu(effective.mtu),
    'address': addresses,
    'dns': dns,
    if (congestion.isNotEmpty) 'congestionController': congestion,
  };
}

final class OhosCoreStartInfo {
  final String socketPath;
  final String token;
  final String ctlPath;

  const OhosCoreStartInfo({
    required this.socketPath,
    required this.token,
    required this.ctlPath,
  });
}

class OhosVpnBridge {
  final MethodChannel _channel;

  OhosVpnBridge([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('$packageName/vpn');

  Future<OhosCoreStartInfo> startCore({
    required String socketPath,
    required String token,
    required String ctlPath,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'startCore',
      {'socketPath': socketPath, 'token': token, 'ctlPath': ctlPath},
    );
    return OhosCoreStartInfo(
      socketPath: (result?['socketPath'] as String?) ?? socketPath,
      token: (result?['token'] as String?) ?? token,
      ctlPath: (result?['ctlPath'] as String?) ?? ctlPath,
    );
  }

  Future<void> stopCore() => _channel.invokeMethod<void>('stopCore');

  Future<int> startVpn(VpnOptions options) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'start',
      buildOhosVpnStartPayload(options),
    );
    final handle = result?['handle'];
    if (handle is! int || handle <= 0) {
      throw PlatformException(
        code: 'INVALID_TUN_HANDLE',
        message: 'HarmonyOS VPN start returned invalid TUN handle: $handle',
      );
    }
    return handle;
  }

  Future<void> stopVpn() => _channel.invokeMethod<void>('stop');

  Future<bool> isRunning() async =>
      await _channel.invokeMethod<bool>('isRunning') ?? false;

  Future<bool> canRecover() async =>
      await _channel.invokeMethod<bool>('canRecover') ?? false;

  Future<void> updateTransfer() =>
      _channel.invokeMethod<void>('updateTransfer');

  Future<void> logDiagnostic(String message) =>
      _channel.invokeMethod<void>('diagnostic', {'message': message});

  Future<String> exportDiagnostics() async =>
      await _channel.invokeMethod<String>('diagnostics') ?? '';
}
