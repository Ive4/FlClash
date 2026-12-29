import 'package:collection/collection.dart';
import 'package:fl_clash/common/tailscale/tailscale_routing.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

@immutable
final class TailscaleSuffixDrift {
  const TailscaleSuffixDrift({
    required this.accountId,
    required this.expectedSuffix,
    required this.configuredSuffixes,
  });

  final String accountId;
  final String expectedSuffix;
  final List<String> configuredSuffixes;

  @override
  bool operator ==(Object other) =>
      other is TailscaleSuffixDrift &&
      other.accountId == accountId &&
      other.expectedSuffix == expectedSuffix &&
      listEquals(other.configuredSuffixes, configuredSuffixes);

  @override
  int get hashCode => Object.hash(
    accountId,
    expectedSuffix,
    Object.hashAll(configuredSuffixes),
  );

  @override
  String toString() =>
      'TailscaleSuffixDrift($accountId, expected: $expectedSuffix, configured: $configuredSuffixes)';
}

enum TailscaleRouteMatchKind {
  peerIp,
  peerFqdn,
  peerShortname,
  configuredSuffix,
  magicDnsSuffix,
  ambiguousConflict,
  unmatched,
}

@immutable
final class TailscaleRouteResult {
  const TailscaleRouteResult({
    required this.input,
    required this.host,
    required this.kind,
    this.port,
    this.account,
    this.peer,
    this.conflictingAccountIds = const [],
    this.effectiveLocalProxyPort,
    this.matchingTunnels = const [],
    this.matchedRule,
  });

  final String input;
  final String host;
  final int? port;
  final TailscaleRouteMatchKind kind;
  final Tailscale? account;
  final MeshPeer? peer;
  final List<String> conflictingAccountIds;
  final int? effectiveLocalProxyPort;
  final List<TailscaleTunnel> matchingTunnels;
  final String? matchedRule;
}

String? tailnetMagicDnsSuffix(MeshStatus? status) {
  if (status == null) return null;
  final ownDns = _trimTrailingDot(status.own?.dnsName.trim() ?? '');
  if (ownDns.isNotEmpty) {
    final dot = ownDns.indexOf('.');
    if (dot >= 0 && dot + 1 < ownDns.length) {
      final candidate = normalizeTailscaleSuffix(ownDns.substring(dot + 1));
      if (isValidTailscaleSuffix(candidate)) return candidate;
    }
  }
  final name = normalizeTailscaleSuffix(status.name);
  return isValidTailscaleSuffix(name) ? name : null;
}

List<TailscaleSuffixDrift> detectMagicDnsDrifts(
  List<Tailscale> accounts,
  Map<String, MeshStatus?> statuses,
) {
  final drifts = <TailscaleSuffixDrift>[];
  for (final account in accounts) {
    if (!account.enable) continue;
    final status = statuses[account.id];
    if (status == null || status.state != MeshState.running) continue;
    final expected = tailnetMagicDnsSuffix(status);
    if (expected == null) continue;
    final configured = [
      for (final raw in account.suffixes) normalizeTailscaleSuffix(raw),
    ].where(isValidTailscaleSuffix).toList();
    if (configured.isEmpty || configured.contains(expected)) continue;
    drifts.add(
      TailscaleSuffixDrift(
        accountId: account.id,
        expectedSuffix: expected,
        configuredSuffixes: List.unmodifiable(configured),
      ),
    );
  }
  return drifts;
}

TailscaleRouteResult resolveTailscaleRoute({
  required String input,
  required List<Tailscale> accounts,
  required Map<String, MeshStatus?> statuses,
}) {
  final (:host, :port) = _parseHostPort(input);
  if (host.isEmpty) {
    return TailscaleRouteResult(
      input: input,
      host: host,
      port: port,
      kind: TailscaleRouteMatchKind.unmatched,
    );
  }
  final enabled = [
    for (final account in accounts)
      if (account.enable) account,
  ];

  final peerChecks = [
    (
      TailscaleRouteMatchKind.peerIp,
      (MeshStatus status, String h) => _allNodes(status).firstWhereOrNull(
        (peer) => peer.addrs.any((addr) => _stripCidr(addr).toLowerCase() == h),
      ),
    ),
    (
      TailscaleRouteMatchKind.peerFqdn,
      (MeshStatus status, String h) => _allNodes(status).firstWhereOrNull(
        (peer) => _trimTrailingDot(peer.dnsName).toLowerCase() == h,
      ),
    ),
    (
      TailscaleRouteMatchKind.peerShortname,
      (MeshStatus status, String h) => _allNodes(status).firstWhereOrNull(
        (peer) =>
            status.nameOf(peer).toLowerCase() == h ||
            peer.name.toLowerCase() == h,
      ),
    ),
  ];

  for (final (kind, matcher) in peerChecks) {
    final result = _resolvePeerMatches(
      input: input,
      host: host,
      port: port,
      enabled: enabled,
      statuses: statuses,
      kind: kind,
      matcher: matcher,
    );
    if (result != null) return result;
  }

  final suffixResult = _resolveSuffixMatches(
    input: input,
    host: host,
    port: port,
    enabled: enabled,
    statuses: statuses,
  );
  if (suffixResult != null) return suffixResult;

  return TailscaleRouteResult(
    input: input,
    host: host,
    port: port,
    kind: TailscaleRouteMatchKind.unmatched,
  );
}

TailscaleRouteResult _buildMatchedRoute({
  required String input,
  required String host,
  required int? port,
  required Tailscale account,
  required Map<String, MeshStatus?> statuses,
  required TailscaleRouteMatchKind kind,
  MeshPeer? peer,
  String? matchedRule,
}) {
  final resolvedPeer = peer ?? _findPeerForHost(statuses[account.id], host);
  final proxyPort = account.localProxyPort;
  final effectivePort =
      proxyPort != null && proxyPort >= 1 && proxyPort <= 65535
      ? proxyPort
      : null;
  final tunnels = _matchingTunnels(
    account: account,
    host: host,
    port: port,
    peer: resolvedPeer,
  );
  return TailscaleRouteResult(
    input: input,
    host: host,
    port: port,
    kind: kind,
    account: account,
    peer: resolvedPeer,
    effectiveLocalProxyPort: effectivePort,
    matchingTunnels: tunnels,
    matchedRule: matchedRule,
  );
}

TailscaleRouteResult? _resolvePeerMatches({
  required String input,
  required String host,
  required int? port,
  required List<Tailscale> enabled,
  required Map<String, MeshStatus?> statuses,
  required TailscaleRouteMatchKind kind,
  required MeshPeer? Function(MeshStatus status, String host) matcher,
}) {
  final matches = <(Tailscale, MeshPeer)>[];
  for (final account in enabled) {
    final status = statuses[account.id];
    if (status == null) continue;
    final peer = matcher(status, host);
    if (peer != null) matches.add((account, peer));
  }
  if (matches.isEmpty) return null;
  if (matches.length > 1) {
    return TailscaleRouteResult(
      input: input,
      host: host,
      port: port,
      kind: TailscaleRouteMatchKind.ambiguousConflict,
      conflictingAccountIds: List.unmodifiable([
        for (final (account, _) in matches) account.id,
      ]),
    );
  }
  final (account, peer) = matches.single;
  return _buildMatchedRoute(
    input: input,
    host: host,
    port: port,
    account: account,
    statuses: statuses,
    kind: kind,
    peer: peer,
  );
}

TailscaleRouteResult? _resolveSuffixMatches({
  required String input,
  required String host,
  required int? port,
  required List<Tailscale> enabled,
  required Map<String, MeshStatus?> statuses,
}) {
  final suffixMatches = <(Tailscale, String)>[];
  for (final account in enabled) {
    String? longest;
    for (final raw in account.suffixes) {
      final suffix = normalizeTailscaleSuffix(raw);
      if (!isValidTailscaleSuffix(suffix)) continue;
      if (_matchesSuffix(host, suffix) &&
          (longest == null || suffix.length > longest.length)) {
        longest = suffix;
      }
    }
    if (longest != null) suffixMatches.add((account, longest));
  }
  if (suffixMatches.length == 1) {
    final (account, suffix) = suffixMatches.single;
    return _buildMatchedRoute(
      input: input,
      host: host,
      port: port,
      account: account,
      statuses: statuses,
      kind: TailscaleRouteMatchKind.configuredSuffix,
      matchedRule: 'DOMAIN-SUFFIX,$suffix,${account.effectiveOutbound}',
    );
  }
  if (suffixMatches.length > 1) {
    return _ambiguousResult(input, host, port, suffixMatches);
  }

  final magicMatches = <(Tailscale, String)>[];
  for (final account in enabled) {
    final suffix = tailnetMagicDnsSuffix(statuses[account.id]);
    if (suffix != null && _matchesSuffix(host, suffix)) {
      magicMatches.add((account, suffix));
    }
  }
  if (magicMatches.length == 1) {
    final (account, suffix) = magicMatches.single;
    return _buildMatchedRoute(
      input: input,
      host: host,
      port: port,
      account: account,
      statuses: statuses,
      kind: TailscaleRouteMatchKind.magicDnsSuffix,
      matchedRule: 'ts://${account.effectiveOutbound} ($suffix)',
    );
  }
  if (magicMatches.length > 1) {
    return _ambiguousResult(input, host, port, magicMatches);
  }
  return null;
}

TailscaleRouteResult _ambiguousResult(
  String input,
  String host,
  int? port,
  List<(Tailscale, String)> matches,
) => TailscaleRouteResult(
  input: input,
  host: host,
  port: port,
  kind: TailscaleRouteMatchKind.ambiguousConflict,
  conflictingAccountIds: List.unmodifiable([
    for (final (account, _) in matches) account.id,
  ]),
);

bool _matchesSuffix(String host, String suffix) =>
    host == suffix || host.endsWith('.$suffix');

String _trimTrailingDot(String value) {
  var result = value.trim();
  while (result.endsWith('.')) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

String _stripCidr(String addr) {
  final slash = addr.indexOf('/');
  return (slash < 0 ? addr : addr.substring(0, slash)).trim();
}

List<MeshPeer> _allNodes(MeshStatus status) => [?status.own, ...status.peers];

MeshPeer? _findPeerForHost(MeshStatus? status, String host) {
  if (status == null) return null;
  return _allNodes(status).firstWhereOrNull((peer) {
    if (_trimTrailingDot(peer.dnsName).toLowerCase() == host) return true;
    if (peer.addrs.any((addr) => _stripCidr(addr).toLowerCase() == host)) {
      return true;
    }
    return status.nameOf(peer).toLowerCase() == host ||
        peer.name.toLowerCase() == host;
  });
}

List<TailscaleTunnel> _matchingTunnels({
  required Tailscale account,
  required String host,
  required int? port,
  required MeshPeer? peer,
}) {
  final targets = <String>{
    host,
    if (peer != null) ...[
      for (final addr in peer.addrs) _stripCidr(addr).toLowerCase(),
      if (peer.dnsName.isNotEmpty) _trimTrailingDot(peer.dnsName).toLowerCase(),
    ],
  };
  return [
    for (final tunnel in account.tunnels)
      if (tunnel.enable &&
          targets.contains(_trimTrailingDot(tunnel.targetHost).toLowerCase()) &&
          (port == null || tunnel.targetPort == port))
        tunnel,
  ];
}

({String host, int? port}) _parseHostPort(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (host: '', port: null);
  final hasScheme = trimmed.contains('://');
  if (hasScheme) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.isNotEmpty) {
      return (
        host: _trimTrailingDot(uri.host).toLowerCase(),
        port: uri.hasPort ? uri.port : null,
      );
    }
  }
  final slash = trimmed.indexOf('/');
  final authority = (slash < 0 ? trimmed : trimmed.substring(0, slash)).trim();
  if (authority.startsWith('[')) {
    final close = authority.indexOf(']');
    if (close > 1) {
      final host = authority.substring(1, close).toLowerCase();
      final rest = authority.substring(close + 1);
      if (rest.startsWith(':')) {
        return (host: host, port: int.tryParse(rest.substring(1)));
      }
      return (host: host, port: null);
    }
  }
  final firstColon = authority.indexOf(':');
  final lastColon = authority.lastIndexOf(':');
  if (firstColon >= 0 && firstColon == lastColon) {
    final host = _trimTrailingDot(
      authority.substring(0, lastColon),
    ).toLowerCase();
    final port = int.tryParse(authority.substring(lastColon + 1));
    if (port != null) return (host: host, port: port);
  }
  return (host: _trimTrailingDot(authority).toLowerCase(), port: null);
}
