import 'dart:convert';

import 'package:crypto/crypto.dart';

const appProxySubPrefixBase = 'flc-sub-';
const appProxyInternalPrefixBase = 'flc-app-';

const _builtinTargets = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'REJECT-NO-DROP',
  'PASS',
  'PASS-RULE',
  'COMPATIBLE',
  'TAILSCALE',
};

bool isSynthesizedAppProxyName(String name) =>
    name.startsWith(appProxySubPrefixBase) ||
    name.startsWith(appProxyInternalPrefixBase);

bool isBuiltinProxyTarget(String name) =>
    _builtinTargets.contains(name.trim().toUpperCase());

Object? _canonicalize(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final key in keys) key: _canonicalize(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _canonicalize(item)];
  }
  return value;
}

String computeNodeFingerprint(Map<String, Object?> proxyDef) {
  final normalized = <String, Object?>{};
  final keys = proxyDef.keys.where((key) => key != 'name').toList()..sort();
  for (final key in keys) {
    normalized[key] = _canonicalize(proxyDef[key]);
  }
  final encoded = utf8.encode(jsonEncode(normalized));
  return sha256.convert(encoded).toString();
}

class AppProxyOutboundCatalog {
  const AppProxyOutboundCatalog({
    this.groups = const {},
    this.nodes = const {},
    this.hasProxyProviders = false,
  });

  final Map<String, String> groups;
  final Map<String, ({String type, String fingerprint})> nodes;
  final bool hasProxyProviders;
}

AppProxyOutboundCatalog extractOutboundCatalog(Map<String, Object?> doc) {
  final groups = <String, String>{};
  final rawGroups = doc['proxy-groups'];
  if (rawGroups is List) {
    for (final entry in rawGroups) {
      if (entry is! Map) continue;
      final name = entry['name']?.toString().trim() ?? '';
      if (name.isEmpty ||
          isBuiltinProxyTarget(name) ||
          isSynthesizedAppProxyName(name)) {
        continue;
      }
      final type = entry['type']?.toString().trim() ?? 'select';
      groups[name] = type;
    }
  }
  final nodes = <String, ({String type, String fingerprint})>{};
  final rawProxies = doc['proxies'];
  if (rawProxies is List) {
    for (final entry in rawProxies) {
      if (entry is! Map) continue;
      final map = Map<String, Object?>.from(
        entry.map((k, v) => MapEntry(k.toString(), v)),
      );
      final name = map['name']?.toString().trim() ?? '';
      final type = map['type']?.toString().trim() ?? '';
      if (name.isEmpty ||
          isBuiltinProxyTarget(name) ||
          isSynthesizedAppProxyName(name) ||
          type.toLowerCase() == 'rematch') {
        continue;
      }
      nodes[name] = (type: type, fingerprint: computeNodeFingerprint(map));
    }
  }
  final rawProviders = doc['proxy-providers'];
  final hasProviders = rawProviders is Map && rawProviders.isNotEmpty;
  return AppProxyOutboundCatalog(
    groups: groups,
    nodes: nodes,
    hasProxyProviders: hasProviders,
  );
}

String allocateSecondaryPrefix(int profileId, Set<String> occupied) {
  final digest = sha256.convert(utf8.encode('profile:$profileId')).toString();
  final base = '$appProxySubPrefixBase${digest.substring(0, 8)}-';
  if (!occupied.any((name) => name.startsWith(base))) {
    return base;
  }
  for (var i = 1; i < 10000; i++) {
    final candidate = '$appProxySubPrefixBase${digest.substring(0, 8)}-$i-';
    if (!occupied.any((name) => name.startsWith(candidate))) {
      return candidate;
    }
  }
  return '$appProxySubPrefixBase$profileId-';
}

Set<String> collectOccupiedNames(Map<String, Object?> doc) {
  final occupied = <String>{};
  for (final key in const ['proxies', 'proxy-groups']) {
    final list = doc[key];
    if (list is! List) continue;
    for (final item in list) {
      if (item is Map) {
        final name = item['name']?.toString() ?? '';
        if (name.isNotEmpty) occupied.add(name);
      }
    }
  }
  for (final key in const ['proxy-providers', 'rule-providers', 'sub-rules']) {
    final map = doc[key];
    if (map is! Map) continue;
    for (final name in map.keys) {
      final text = name.toString();
      if (text.isNotEmpty) occupied.add(text);
    }
  }
  return occupied;
}
