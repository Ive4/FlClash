import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

enum TailscaleSuffixConflictReason { duplicate, overlap }

@immutable
final class TailscaleSuffixConflict {
  const TailscaleSuffixConflict({
    required this.suffix,
    required this.accountIds,
    required this.reason,
    this.relatedSuffix,
  });

  final String suffix;
  final List<String> accountIds;
  final TailscaleSuffixConflictReason reason;
  final String? relatedSuffix;

  @override
  bool operator ==(Object other) =>
      other is TailscaleSuffixConflict &&
      other.suffix == suffix &&
      other.reason == reason &&
      other.relatedSuffix == relatedSuffix &&
      listEquals(other.accountIds, accountIds);

  @override
  int get hashCode =>
      Object.hash(suffix, reason, relatedSuffix, Object.hashAll(accountIds));

  @override
  String toString() =>
      'TailscaleSuffixConflict($suffix, $reason, $accountIds, related: $relatedSuffix)';
}

enum TailscalePortOwnerKind {
  clashMixed,
  clashHttp,
  clashSocks,
  clashRedir,
  clashTproxy,
  accountProxy,
  tunnel,
}

@immutable
final class TailscalePortOwner {
  const TailscalePortOwner({
    required this.kind,
    required this.label,
    this.accountId,
    this.tunnelId,
  });

  final TailscalePortOwnerKind kind;
  final String label;
  final String? accountId;
  final String? tunnelId;

  bool get isTailscale =>
      kind == TailscalePortOwnerKind.accountProxy ||
      kind == TailscalePortOwnerKind.tunnel;

  @override
  bool operator ==(Object other) =>
      other is TailscalePortOwner &&
      other.kind == kind &&
      other.label == label &&
      other.accountId == accountId &&
      other.tunnelId == tunnelId;

  @override
  int get hashCode => Object.hash(kind, label, accountId, tunnelId);

  @override
  String toString() =>
      'TailscalePortOwner($kind, $label, account: $accountId, tunnel: $tunnelId)';
}

@immutable
final class TailscalePortConflict {
  const TailscalePortConflict({required this.port, required this.owners});

  final int port;
  final List<TailscalePortOwner> owners;

  @override
  bool operator ==(Object other) =>
      other is TailscalePortConflict &&
      other.port == port &&
      listEquals(other.owners, owners);

  @override
  int get hashCode => Object.hash(port, Object.hashAll(owners));

  @override
  String toString() => 'TailscalePortConflict($port, $owners)';
}

final _dnsLabelPattern = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
final _unsafeOutboundPattern = RegExp(r'[\s,\x00-\x1f\x7f]');

String normalizeTailscaleSuffix(String raw) {
  var value = raw.trim().toLowerCase();
  while (value.startsWith('+.')) {
    value = value.substring(2);
  }
  while (value.startsWith('.')) {
    value = value.substring(1);
  }
  while (value.endsWith('.')) {
    value = value.substring(0, value.length - 1);
  }
  return value.trim();
}

bool isValidTailscaleSuffix(String normalized) {
  if (normalized.isEmpty ||
      normalized.length > 253 ||
      !normalized.contains('.') ||
      normalized != normalized.trim().toLowerCase()) {
    return false;
  }
  final labels = normalized.split('.');
  if (labels.length < 2) return false;
  for (final label in labels) {
    if (!_dnsLabelPattern.hasMatch(label)) return false;
  }
  return true;
}

bool isDnsSafeTailscaleOutbound(String outbound) =>
    outbound.isNotEmpty && !_unsafeOutboundPattern.hasMatch(outbound);

List<TailscaleSuffixConflict> detectTailscaleSuffixConflicts(
  List<Tailscale> accounts,
) {
  final owners = <String, List<String>>{};
  final accountSuffixes = <(String, String)>[];
  for (final account in accounts) {
    if (!account.enable) continue;
    final seen = <String>{};
    for (final raw in account.suffixes) {
      final suffix = normalizeTailscaleSuffix(raw);
      if (!isValidTailscaleSuffix(suffix) || !seen.add(suffix)) continue;
      owners.putIfAbsent(suffix, () => <String>[]).add(account.id);
      accountSuffixes.add((account.id, suffix));
    }
  }

  final conflicts = <TailscaleSuffixConflict>[];
  for (final entry in owners.entries) {
    if (entry.value.length > 1) {
      conflicts.add(
        TailscaleSuffixConflict(
          suffix: entry.key,
          accountIds: List.unmodifiable(entry.value),
          reason: TailscaleSuffixConflictReason.duplicate,
        ),
      );
    }
  }

  final seenOverlaps = <(String, String, String, String)>{};
  for (var i = 0; i < accountSuffixes.length; i++) {
    final (idA, suffixA) = accountSuffixes[i];
    for (var j = i + 1; j < accountSuffixes.length; j++) {
      final (idB, suffixB) = accountSuffixes[j];
      if (idA == idB || suffixA == suffixB) continue;
      final String child;
      final String parent;
      final String childId;
      final String parentId;
      if (suffixA.endsWith('.$suffixB')) {
        child = suffixA;
        childId = idA;
        parent = suffixB;
        parentId = idB;
      } else if (suffixB.endsWith('.$suffixA')) {
        child = suffixB;
        childId = idB;
        parent = suffixA;
        parentId = idA;
      } else {
        continue;
      }
      final key = (parent, parentId, child, childId);
      if (!seenOverlaps.add(key)) continue;
      conflicts.add(
        TailscaleSuffixConflict(
          suffix: child,
          relatedSuffix: parent,
          accountIds: List.unmodifiable([parentId, childId]),
          reason: TailscaleSuffixConflictReason.overlap,
        ),
      );
    }
  }
  return conflicts;
}

List<TailscalePortConflict> detectTailscalePortConflicts(
  List<Tailscale> accounts,
  PatchClashConfig clashConfig,
) {
  final byPort = <int, List<TailscalePortOwner>>{};
  void add(int port, TailscalePortOwner owner) {
    if (port <= 0) return;
    byPort.putIfAbsent(port, () => <TailscalePortOwner>[]).add(owner);
  }

  add(
    clashConfig.mixedPort,
    const TailscalePortOwner(
      kind: TailscalePortOwnerKind.clashMixed,
      label: 'mixed-port',
    ),
  );
  add(
    clashConfig.port,
    const TailscalePortOwner(
      kind: TailscalePortOwnerKind.clashHttp,
      label: 'port',
    ),
  );
  add(
    clashConfig.socksPort,
    const TailscalePortOwner(
      kind: TailscalePortOwnerKind.clashSocks,
      label: 'socks-port',
    ),
  );
  add(
    clashConfig.redirPort,
    const TailscalePortOwner(
      kind: TailscalePortOwnerKind.clashRedir,
      label: 'redir-port',
    ),
  );
  add(
    clashConfig.tproxyPort,
    const TailscalePortOwner(
      kind: TailscalePortOwnerKind.clashTproxy,
      label: 'tproxy-port',
    ),
  );

  for (final account in accounts) {
    if (!account.enable) continue;
    if (account.localProxyPort case final proxyPort? when proxyPort > 0) {
      add(
        proxyPort,
        TailscalePortOwner(
          kind: TailscalePortOwnerKind.accountProxy,
          accountId: account.id,
          label: account.displayName,
        ),
      );
    }
    for (final tunnel in account.tunnels) {
      if (!tunnel.enable || tunnel.localPort <= 0) continue;
      final label = tunnel.name.trim().isNotEmpty
          ? tunnel.name.trim()
          : '${tunnel.targetHost}:${tunnel.targetPort}';
      add(
        tunnel.localPort,
        TailscalePortOwner(
          kind: TailscalePortOwnerKind.tunnel,
          accountId: account.id,
          tunnelId: tunnel.id,
          label: label,
        ),
      );
    }
  }

  final ports = byPort.keys.toList()..sort();
  return [
    for (final port in ports)
      if (byPort[port]!.length > 1 &&
          byPort[port]!.any((owner) => owner.isTailscale))
        TailscalePortConflict(
          port: port,
          owners: List.unmodifiable(byPort[port]!),
        ),
  ];
}
