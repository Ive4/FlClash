import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';

const iosVpnDefaultIpv4 = '172.19.0.1/30';
const iosVpnDefaultIpv4Dns = '172.19.0.2';
const iosVpnDefaultIpv6 = 'fdfe:dcba:9876::1/126';
const iosVpnDefaultIpv6Dns = 'fdfe:dcba:9876::2';
const iosVpnMinMtu = 576;
const iosVpnMaxMtu = 4096;
const iosVpnDefaultMtu = 1500;

int resolveIosVpnMtu(int configuredMtu) {
  if (configuredMtu <= 0) {
    return iosVpnDefaultMtu;
  }
  return configuredMtu.clamp(iosVpnMinMtu, iosVpnMaxMtu);
}

String resolveIosDnsForCidr(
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

List<String> resolveIosVpnRoutes(VpnOptions options) {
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
  final v4Dns = resolveIosDnsForCidr(
    options.inet4Address,
    ipv6: false,
    fallback: iosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveIosDnsForCidr(
    options.inet6Address,
    ipv6: true,
    fallback: iosVpnDefaultIpv6Dns,
  );
  final routes = <String>{
    ...custom,
    '$v4Dns/32',
    if (options.ipv6) '$v6Dns/128',
  };
  return routes.toList(growable: false);
}

List<String> resolveIosExcludedRoutes(
  List<String> routeExcludeAddress, {
  required bool ipv6,
}) {
  return routeExcludeAddress
      .map((entry) => entry.trim())
      .where((entry) => entry.isNotEmpty && (ipv6 || !entry.contains(':')))
      .toList(growable: false);
}

Map<String, Object?> buildIosVpnStartPayload(
  VpnOptions options, {
  List<String> excludedRoutes = const [],
}) {
  final effective = options.effective;
  final inet4 = effective.inet4Address.trim().isNotEmpty
      ? effective.inet4Address.trim()
      : iosVpnDefaultIpv4;
  final inet6 = effective.inet6Address.trim().isNotEmpty
      ? effective.inet6Address.trim()
      : iosVpnDefaultIpv6;
  final v4Dns = resolveIosDnsForCidr(
    inet4,
    ipv6: false,
    fallback: iosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveIosDnsForCidr(
    inet6,
    ipv6: true,
    fallback: iosVpnDefaultIpv6Dns,
  );
  final dns = <String>[
    v4Dns,
    if (effective.ipv6) v6Dns,
  ];
  final congestion = effective.congestionController.trim();
  return {
    'ipv4Address': inet4,
    if (effective.ipv6) 'ipv6Address': inet6,
    'ipv6': effective.ipv6,
    'dns': dns,
    'dnsHijacking': effective.dnsHijacking,
    'routes': resolveIosVpnRoutes(effective),
    'excludedRoutes': resolveIosExcludedRoutes(
      excludedRoutes,
      ipv6: effective.ipv6,
    ),
    'mtu': resolveIosVpnMtu(effective.mtu),
    'systemProxy': effective.systemProxy,
    'port': effective.port,
    'bypassDomain': effective.bypassDomain,
    if (congestion.isNotEmpty) 'congestionController': congestion,
  };
}

Map<String, Object?> buildIosTunStartArgs(VpnOptions options, int handle) {
  final effective = options.effective;
  final inet4 = effective.inet4Address.trim().isNotEmpty
      ? effective.inet4Address.trim()
      : iosVpnDefaultIpv4;
  final inet6 = effective.inet6Address.trim().isNotEmpty
      ? effective.inet6Address.trim()
      : iosVpnDefaultIpv6;
  final addresses = <String>[inet4, if (effective.ipv6) inet6];
  final v4Dns = resolveIosDnsForCidr(
    inet4,
    ipv6: false,
    fallback: iosVpnDefaultIpv4Dns,
  );
  final v6Dns = resolveIosDnsForCidr(
    inet6,
    ipv6: true,
    fallback: iosVpnDefaultIpv6Dns,
  );
  final dns = effective.dnsHijacking
      ? const <String>['0.0.0.0']
      : <String>[v4Dns, if (effective.ipv6) v6Dns];
  final congestion = effective.congestionController.trim();
  return {
    'source': {'kind': 'inherited', 'handle': handle},
    'mtu': resolveIosVpnMtu(effective.mtu),
    'address': addresses,
    'dns': dns,
    if (congestion.isNotEmpty) 'congestionController': congestion,
  };
}

final class IosCoreEndpoint {
  final String socketPath;
  final String token;
  final bool isExtension;

  const IosCoreEndpoint({
    required this.socketPath,
    required this.token,
    required this.isExtension,
  });

  bool get isValid => socketPath.isNotEmpty && token.isNotEmpty;
}

final class IosVpnStatus {
  final bool running;
  final bool connecting;
  final int startedAt;
  final String socketPath;
  final String token;
  final String lastError;

  const IosVpnStatus({
    this.running = false,
    this.connecting = false,
    this.startedAt = 0,
    this.socketPath = '',
    this.token = '',
    this.lastError = '',
  });

  factory IosVpnStatus.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const IosVpnStatus();
    }
    return IosVpnStatus(
      running: map['running'] == true,
      connecting: map['connecting'] == true,
      startedAt: (map['startedAt'] as num?)?.toInt() ?? 0,
      socketPath: (map['socketPath'] as String?) ?? '',
      token: (map['token'] as String?) ?? '',
      lastError: (map['lastError'] as String?) ?? '',
    );
  }

  IosCoreEndpoint? get extensionEndpoint {
    if (!running || socketPath.isEmpty || token.isEmpty) {
      return null;
    }
    return IosCoreEndpoint(
      socketPath: socketPath,
      token: token,
      isExtension: true,
    );
  }
}

class IosVpnBridge {
  final MethodChannel _channel;
  final StreamController<IosVpnStatus> _statusController =
      StreamController<IosVpnStatus>.broadcast();

  IosVpnBridge([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('$packageName/vpn') {
    _channel.setMethodCallHandler(_handleCall);
  }

  Stream<IosVpnStatus> get statusChanges => _statusController.stream;

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method == 'vpnStatusChanged') {
      final raw = call.arguments;
      final status = IosVpnStatus.fromMap(
        raw is Map<Object?, Object?> ? raw : null,
      );
      if (!_statusController.isClosed) {
        _statusController.add(status);
      }
      return null;
    }
    throw MissingPluginException('Unhandled method ${call.method}');
  }

  Future<String?> getSharedContainerPath() =>
      _channel.invokeMethod<String>('getSharedContainerPath');

  Future<IosCoreEndpoint> startLocalCore({
    required String socketPath,
    required String token,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'startLocalCore',
      {'socketPath': socketPath, 'token': token},
    );
    return IosCoreEndpoint(
      socketPath: (result?['socketPath'] as String?) ?? socketPath,
      token: (result?['token'] as String?) ?? token,
      isExtension: false,
    );
  }

  Future<IosCoreEndpoint> startVpn({
    required VpnOptions options,
    required String socketPath,
    required String token,
    List<String> excludedRoutes = const [],
    String? hostCredential,
    String? controllerSecret,
  }) async {
    final payload = buildIosVpnStartPayload(
      options,
      excludedRoutes: excludedRoutes,
    );
    final result = await _channel.invokeMapMethod<String, Object?>(
      'startVpn',
      {
        ...payload,
        'socketPath': socketPath,
        'token': token,
        'hostCredential': ?hostCredential,
        'controllerSecret': ?controllerSecret,
      },
    );
    final resolvedSocket = (result?['socketPath'] as String?) ?? socketPath;
    final resolvedToken = (result?['token'] as String?) ?? token;
    if (resolvedSocket.isEmpty || resolvedToken.isEmpty) {
      throw PlatformException(
        code: 'INVALID_EXTENSION_ENDPOINT',
        message: 'iOS VPN start returned an empty extension endpoint.',
      );
    }
    return IosCoreEndpoint(
      socketPath: resolvedSocket,
      token: resolvedToken,
      isExtension: true,
    );
  }

  Future<void> stopVpn() => _channel.invokeMethod<void>('stopVpn');

  Future<IosVpnStatus> getVpnStatus() async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'getVpnStatus',
    );
    return IosVpnStatus.fromMap(result);
  }

  Future<void> logDiagnostic(String message) =>
      _channel.invokeMethod<void>('diagnostic', {'message': message});

  Future<String> exportDiagnostics() async =>
      await _channel.invokeMethod<String>('diagnostics') ?? '';

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _statusController.close();
  }
}
