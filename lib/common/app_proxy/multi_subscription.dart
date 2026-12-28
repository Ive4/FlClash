import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_fingerprint.dart';
import 'package:path/path.dart' as p;

class SecondaryProfileSource {
  const SecondaryProfileSource({
    required this.profileId,
    required this.label,
    required this.doc,
    required this.providersDir,
  });

  final int profileId;
  final String label;
  final Map<String, Object?> doc;
  final String providersDir;
}

class SynthesizedSecondaryProfile {
  const SynthesizedSecondaryProfile({
    required this.profileId,
    required this.prefix,
    required this.entryProxyName,
    required this.catalog,
  });

  final int profileId;
  final String prefix;
  final String entryProxyName;
  final AppProxyOutboundCatalog catalog;
}

class MultiSubSynthesisResult {
  const MultiSubSynthesisResult({
    this.profiles = const {},
    this.addedProxies = const [],
    this.updatedPrimaryGroups,
    this.addedGroups = const [],
    this.addedProxyProviders = const {},
    this.addedRuleProviders = const {},
    this.addedSubRules = const {},
    this.mergedDnsPolicies = const {},
  });

  final Map<int, SynthesizedSecondaryProfile> profiles;
  final List<Map<String, Object?>> addedProxies;
  final List<Map<String, Object?>>? updatedPrimaryGroups;
  final List<Map<String, Object?>> addedGroups;
  final Map<String, Map<String, Object?>> addedProxyProviders;
  final Map<String, Map<String, Object?>> addedRuleProviders;
  final Map<String, List<String>> addedSubRules;
  final Map<String, Object?> mergedDnsPolicies;
}

List<String> splitTopLevelCommas(String input) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      if (depth > 0) depth--;
    } else if (ch == ',' && depth == 0) {
      parts.add(input.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(input.substring(start));
  return parts;
}

List<RegExp>? compileBacktickFilter(String filter) {
  if (filter.isEmpty) return const [];
  final compiled = <RegExp>[];
  for (final rawPart in filter.split('`')) {
    var body = rawPart;
    var caseSensitive = true;
    while (body.startsWith('(?i)') || body.startsWith('(?-i)')) {
      if (body.startsWith('(?i)')) {
        caseSensitive = false;
        body = body.substring(4);
      } else {
        caseSensitive = true;
        body = body.substring(5);
      }
    }
    try {
      compiled.add(RegExp(body, caseSensitive: caseSensitive));
    } on FormatException {
      return null;
    }
  }
  return compiled;
}

String appendBacktickExcludeFilter(String existing, String extra) =>
    existing.isEmpty ? extra : '$existing`$extra';

final _leadingRegexFlags = RegExp(r'(?:\(\?[imsU-]+\))+');

String _rewriteSegmentAnchors(String segment, String escapedPrefix) {
  final out = StringBuffer();
  var inClass = false;
  var escaped = false;
  int writePrefix(int i) {
    final flags = _leadingRegexFlags.matchAsPrefix(segment, i + 1);
    if (flags != null) out.write(flags.group(0));
    out.write(escapedPrefix);
    return flags != null ? flags.end - 1 : i;
  }

  for (var i = 0; i < segment.length; i++) {
    final ch = segment[i];
    if (escaped) {
      out.write(ch);
      if (ch == 'A' && !inClass) i = writePrefix(i);
      escaped = false;
    } else if (ch == r'\') {
      out.write(ch);
      escaped = true;
    } else if (ch == '[') {
      inClass = true;
      out.write(ch);
    } else if (ch == ']' && inClass) {
      inClass = false;
      out.write(ch);
    } else {
      out.write(ch);
      if (ch == '^' && !inClass) i = writePrefix(i);
    }
  }
  return out.toString();
}

String rewriteBacktickFilterAnchors(String filter, String escapedPrefix) {
  if (filter.isEmpty) return filter;
  return filter
      .split('`')
      .map((part) => _rewriteSegmentAnchors(part, escapedPrefix))
      .join('`');
}

Map<String, Object?> _asStringMap(Object? raw) {
  if (raw is! Map) return {};
  return raw.map((k, v) => MapEntry(k.toString(), v));
}

List<Map<String, Object?>> _asMapList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) _asStringMap(item),
  ];
}

List<String> _asStringList(Object? raw) {
  if (raw is List) return [for (final item in raw) item.toString()];
  if (raw is String && raw.isNotEmpty) return [raw];
  return const [];
}

String _safeFileStem(String name) {
  final cleaned = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final hash = sha256.convert(utf8.encode(name)).toString().substring(0, 8);
  return '${cleaned.isEmpty ? 'item' : cleaned}_$hash';
}

String _httpRuleProviderKey(Map<String, Object?> def) {
  if (def['type']?.toString().toLowerCase() != 'http') return '';
  final url = def['url']?.toString().trim() ?? '';
  if (url.isEmpty) return '';
  final header = def['header'];
  final normHeader = header is Map
      ? (header.entries.map((e) => '${e.key}:${e.value}').toList()..sort())
            .join('|')
      : '';
  return [
    url,
    def['behavior']?.toString() ?? '',
    def['format']?.toString() ?? '',
    def['interval']?.toString() ?? '',
    def['proxy']?.toString() ?? '',
    normHeader,
  ].join('\u0000');
}

String _prefixIfUserOutbound(String target, String prefix) {
  final trimmed = target.trim();
  if (trimmed.isEmpty || isBuiltinProxyTarget(trimmed)) return trimmed;
  return '$prefix$trimmed';
}

String rewriteRuleForScope(
  String rule, {
  String prefix = '',
  Map<String, String> ruleProviderAliases = const {},
  Map<String, String> subRuleMap = const {},
  String? overrideOutbound,
  bool udp = true,
  List<String>? extraUdpGuards,
}) {
  final trimmed = rule.trim();
  final comma = trimmed.indexOf(',');
  if (trimmed.isEmpty || comma < 0) return trimmed;
  final head = trimmed.substring(0, comma).trim();
  final upper = head.toUpperCase();
  final rest = trimmed.substring(comma + 1);

  String mapOutbound(String target) {
    final t = target.trim();
    if (isBuiltinProxyTarget(t)) return t;
    return overrideOutbound ?? '$prefix$t';
  }

  if (upper == 'MATCH' || upper == 'FINAL') {
    final target = rest.trim();
    if (target.isEmpty) return trimmed;
    if (!udp && !isBuiltinProxyTarget(target) && overrideOutbound != null) {
      extraUdpGuards?.add('NETWORK,UDP,REJECT');
    }
    return 'MATCH,${mapOutbound(target)}';
  }
  if (upper == 'SUB-RULE') {
    return _rewriteSubRule(
      trimmed,
      prefix,
      ruleProviderAliases,
      subRuleMap,
      mapOutbound,
    );
  }
  if (upper == 'RULE-SET') {
    final parts = splitTopLevelCommas(trimmed);
    if (parts.length < 3) return trimmed;
    final setName = parts[1].trim();
    parts[1] = ruleProviderAliases[setName] ?? '$prefix$setName';
    final adapter = parts[2].trim();
    if (!isBuiltinProxyTarget(adapter) && !udp && overrideOutbound != null) {
      final tail = parts.length > 3 ? ',${parts.sublist(3).join(',')}' : '';
      extraUdpGuards?.add(
        'AND,((NETWORK,UDP),(RULE-SET,${parts[1]}$tail)),REJECT',
      );
    }
    parts[2] = mapOutbound(adapter);
    return parts.join(',');
  }
  if (upper == 'DOMAIN-REGEX' ||
      upper == 'URL-REGEX' ||
      upper == 'PROCESS-NAME-REGEX' ||
      upper == 'PROCESS-PATH-REGEX') {
    final lastComma = rest.lastIndexOf(',');
    if (lastComma < 0) return trimmed;
    final pattern = rest.substring(0, lastComma).trim();
    final adapter = rest.substring(lastComma + 1).trim();
    if (!isBuiltinProxyTarget(adapter) && !udp && overrideOutbound != null) {
      extraUdpGuards?.add('AND,((NETWORK,UDP),($head,$pattern)),REJECT');
    }
    return '$head,$pattern,${mapOutbound(adapter)}';
  }
  if (upper == 'AND' || upper == 'OR' || upper == 'NOT') {
    final parts = splitTopLevelCommas(trimmed);
    if (parts.length < 3) return trimmed;
    final condition = parts.sublist(1, parts.length - 1).join(',').trim();
    final adapter = parts.last.trim();
    final rewritten = _rewriteLogicRuleSets(
      condition,
      prefix,
      ruleProviderAliases,
    );
    if (!isBuiltinProxyTarget(adapter) && !udp && overrideOutbound != null) {
      extraUdpGuards?.add('AND,((NETWORK,UDP),$rewritten),REJECT');
    }
    return '$head,$rewritten,${mapOutbound(adapter)}';
  }
  final parts = splitTopLevelCommas(trimmed);
  if (parts.length < 3) return trimmed;
  final adapter = parts[2].trim();
  if (!isBuiltinProxyTarget(adapter) && !udp && overrideOutbound != null) {
    final tail = parts.length > 3 ? ',${parts.sublist(3).join(',')}' : '';
    extraUdpGuards?.add(
      'AND,((NETWORK,UDP),($head,${parts[1].trim()}$tail)),REJECT',
    );
  }
  parts[2] = mapOutbound(adapter);
  return parts.join(',');
}

String _rewriteSubRule(
  String trimmed,
  String prefix,
  Map<String, String> ruleProviderAliases,
  Map<String, String> subRuleMap,
  String Function(String) mapOutbound,
) {
  final parts = splitTopLevelCommas(trimmed);
  if (parts.length == 2) {
    final block = parts[1].trim();
    parts[1] =
        subRuleMap[block] ?? (prefix.isNotEmpty ? '$prefix$block' : block);
  } else if (parts.length >= 3) {
    parts[1] = _rewriteLogicRuleSets(parts[1], prefix, ruleProviderAliases);
    final block = parts[2].trim();
    parts[2] =
        subRuleMap[block] ?? (prefix.isNotEmpty ? '$prefix$block' : block);
    if (parts.length >= 4 && !isBuiltinProxyTarget(parts[3])) {
      parts[3] = mapOutbound(parts[3]);
    }
  }
  return parts.join(',');
}

String _rewriteLogicRuleSets(
  String condition,
  String prefix,
  Map<String, String> ruleProviderAliases,
) {
  return condition.replaceAllMapped(
    RegExp(r'\bRULE-SET,([^,\)]+)', caseSensitive: false),
    (match) {
      final rawName = match.group(1)!.trim();
      return 'RULE-SET,${ruleProviderAliases[rawName] ?? '$prefix$rawName'}';
    },
  );
}

Map<String, String> _proxyTypesOf(List<Map<String, Object?>> proxies) => {
  for (final raw in proxies)
    if ((raw['name']?.toString().trim() ?? '').isNotEmpty)
      raw['name'].toString().trim(): raw['type']?.toString().trim() ?? '',
};

Set<String> _parseExcludeTypes(Object? raw) => {
  for (final part in (raw?.toString() ?? '').split('|'))
    if (part.trim().isNotEmpty) part.trim().toLowerCase(),
};

void _appendFilteredProxies(
  List<String> target,
  Iterable<String> candidates,
  Map<String, String> types,
  List<RegExp>? filter,
  List<RegExp>? excludeFilter,
  Set<String> excludedTypes, [
  String prefix = '',
]) {
  for (final name in candidates) {
    final out = '$prefix$name';
    if (target.contains(out)) continue;
    final skip =
        (filter != null &&
            filter.isNotEmpty &&
            !filter.any((r) => r.hasMatch(name))) ||
        (excludeFilter != null && excludeFilter.any((r) => r.hasMatch(name))) ||
        excludedTypes.contains((types[name.trim()] ?? '').toLowerCase());
    if (!skip) target.add(out);
  }
}

List<Map<String, Object?>> _isolatePrimaryGroups({
  required List<Map<String, Object?>> primaryGroups,
  required List<String> sortedPrimaryProxies,
  required Map<String, String> primaryProxyTypes,
  required List<String> sortedPrimaryProviders,
}) {
  var changed = false;
  final result = <Map<String, Object?>>[];
  for (final group in primaryGroups) {
    final includeAll = group['include-all'] == true;
    final includeAllProxies =
        includeAll || group['include-all-proxies'] == true;
    final includeAllProviders =
        includeAll || group['include-all-providers'] == true;
    if (!includeAllProxies && !includeAllProviders) {
      result.add(group);
      continue;
    }
    changed = true;
    final copy = Map<String, Object?>.from(group);
    if (includeAllProviders) {
      final use = _asStringList(copy['use']).toList();
      for (final provider in sortedPrimaryProviders) {
        if (!use.contains(provider)) use.add(provider);
      }
      use.isNotEmpty ? copy['use'] = use : copy.remove('use');
      copy.remove('include-all-providers');
      copy.remove('include-all');
      if (includeAllProxies) copy['include-all-proxies'] = true;
    }
    if (includeAllProxies) {
      _expandPrimaryGroupProxies(copy, sortedPrimaryProxies, primaryProxyTypes);
    }
    result.add(copy);
  }
  return changed ? result : primaryGroups;
}

void _expandPrimaryGroupProxies(
  Map<String, Object?> copy,
  List<String> sortedPrimaryProxies,
  Map<String, String> primaryProxyTypes,
) {
  final compiled = compileBacktickFilter(copy['filter']?.toString() ?? '');
  final excludeCompiled = compileBacktickFilter(
    copy['exclude-filter']?.toString() ?? '',
  );
  if (compiled == null || excludeCompiled == null) {
    final existing = copy['exclude-filter']?.toString() ?? '';
    copy['exclude-filter'] = appendBacktickExcludeFilter(
      existing,
      '^(?:$appProxySubPrefixBase|$appProxyInternalPrefixBase)',
    );
    return;
  }
  final proxies = _asStringList(copy['proxies']).toList();
  _appendFilteredProxies(
    proxies,
    sortedPrimaryProxies,
    primaryProxyTypes,
    compiled,
    excludeCompiled,
    _parseExcludeTypes(copy['exclude-type']),
  );
  final use = _asStringList(copy['use']);
  if (proxies.isEmpty && use.isEmpty) {
    proxies.add(copy['empty-fallback']?.toString() ?? 'COMPATIBLE');
  }
  if (proxies.isNotEmpty) copy['proxies'] = proxies;
  copy.remove('include-all-proxies');
  copy.remove('include-all');
  if (use.isEmpty) copy.remove('filter');
}

List<String> _prefixSecondaryProxies({
  required List<Map<String, Object?>> proxies,
  required String prefix,
  required Set<String> taken,
  required List<Map<String, Object?>> addedProxies,
}) {
  final localNames = <String>[];
  for (final raw in proxies) {
    final rawName = raw['name']?.toString().trim() ?? '';
    if (rawName.isEmpty || isBuiltinProxyTarget(rawName)) continue;
    final copy = Map<String, Object?>.from(raw);
    final prefixedName = '$prefix$rawName';
    copy['name'] = prefixedName;
    final dialer = copy['dialer-proxy']?.toString().trim() ?? '';
    if (dialer.isNotEmpty) {
      copy['dialer-proxy'] = _prefixIfUserOutbound(dialer, prefix);
    }
    if (copy['type']?.toString().toLowerCase() == 'rematch') {
      final sub = copy['target-sub-rule']?.toString().trim() ?? '';
      if (sub.isNotEmpty) copy['target-sub-rule'] = '$prefix$sub';
    }
    taken.add(prefixedName);
    localNames.add(rawName);
    addedProxies.add(copy);
  }
  localNames.sort();
  return localNames;
}

List<String> _prefixSecondaryProxyProviders({
  required Map<String, Object?> providers,
  required String prefix,
  required String providersDir,
  required Set<String> taken,
  required Map<String, Map<String, Object?>> addedProxyProviders,
}) {
  final localNames = <String>[];
  for (final entry in providers.entries) {
    final rawName = entry.key;
    final def = _asStringMap(entry.value);
    final prefixedName = '$prefix$rawName';
    final dialer = def['dialer-proxy']?.toString().trim() ?? '';
    if (dialer.isNotEmpty) {
      def['dialer-proxy'] = _prefixIfUserOutbound(dialer, prefix);
    }
    final override = _asStringMap(def['override']);
    final overrideDialer = override['dialer-proxy']?.toString().trim() ?? '';
    if (overrideDialer.isNotEmpty) {
      override['dialer-proxy'] = _prefixIfUserOutbound(overrideDialer, prefix);
    }
    final existingAdd = override['additional-prefix']?.toString() ?? '';
    override['additional-prefix'] = '$prefix$existingAdd';
    def['override'] = override;
    if (def['type']?.toString().toLowerCase() == 'http') {
      def['path'] = p.join(
        providersDir,
        'proxies',
        '${_safeFileStem(prefixedName)}.yaml',
      );
    }
    taken.add(prefixedName);
    localNames.add(rawName);
    addedProxyProviders[prefixedName] = def;
  }
  localNames.sort();
  return localNames;
}

void _prefixSecondaryGroups({
  required List<Map<String, Object?>> groups,
  required String prefix,
  required List<String> localProxyNames,
  required Map<String, String> localProxyTypes,
  required List<String> localProviderNames,
  required Set<String> taken,
  required List<Map<String, Object?>> addedGroups,
}) {
  final escapedPrefix = RegExp.escape(prefix);
  for (final raw in groups) {
    final rawName = raw['name']?.toString().trim() ?? '';
    if (rawName.isEmpty || isBuiltinProxyTarget(rawName)) continue;
    final copy = Map<String, Object?>.from(raw);
    final prefixedName = '$prefix$rawName';
    copy['name'] = prefixedName;
    copy['hidden'] = true;
    final type = copy['type']?.toString().toLowerCase() ?? 'select';
    if ((type == 'url-test' || type == 'fallback' || type == 'load-balance') &&
        !copy.containsKey('lazy')) {
      copy['lazy'] = true;
    }
    for (final key in const ['dialer-proxy', 'empty-fallback']) {
      final value = copy[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) copy[key] = _prefixIfUserOutbound(value, prefix);
    }
    _rewriteSecondaryGroupMembers(
      copy,
      prefix: prefix,
      escapedPrefix: escapedPrefix,
      localProxyNames: localProxyNames,
      localProxyTypes: localProxyTypes,
      localProviderNames: localProviderNames,
    );
    taken.add(prefixedName);
    addedGroups.add(copy);
  }
}

void _rewriteSecondaryGroupMembers(
  Map<String, Object?> copy, {
  required String prefix,
  required String escapedPrefix,
  required List<String> localProxyNames,
  required Map<String, String> localProxyTypes,
  required List<String> localProviderNames,
}) {
  final includeAll = copy['include-all'] == true;
  final includeAllProxies = includeAll || copy['include-all-proxies'] == true;
  final includeAllProviders =
      includeAll || copy['include-all-providers'] == true;
  final proxies = [
    for (final item in _asStringList(copy['proxies']))
      _prefixIfUserOutbound(item, prefix),
  ];
  final use = [for (final item in _asStringList(copy['use'])) '$prefix$item'];
  if (includeAllProviders) {
    for (final prov in localProviderNames) {
      final prefixedProv = '$prefix$prov';
      if (!use.contains(prefixedProv)) use.add(prefixedProv);
    }
    copy.remove('include-all-providers');
  }
  var expandedCleanly = false;
  if (includeAllProxies) {
    final compiled = compileBacktickFilter(copy['filter']?.toString() ?? '');
    expandedCleanly = compiled != null;
    _appendFilteredProxies(
      proxies,
      localProxyNames,
      localProxyTypes,
      compiled,
      compileBacktickFilter(copy['exclude-filter']?.toString() ?? ''),
      _parseExcludeTypes(copy['exclude-type']),
      prefix,
    );
  }
  copy.remove('include-all-proxies');
  copy.remove('include-all');
  use.isNotEmpty ? copy['use'] = use : copy.remove('use');
  if (use.isEmpty && expandedCleanly) copy.remove('filter');
  for (final key in const ['filter', 'exclude-filter']) {
    final raw = copy[key];
    if (raw is String) {
      copy[key] = rewriteBacktickFilterAnchors(raw, escapedPrefix);
    }
  }
  if (proxies.isEmpty && use.isEmpty) {
    proxies.add(copy['empty-fallback']?.toString() ?? 'COMPATIBLE');
  }
  if (proxies.isNotEmpty) copy['proxies'] = proxies;
}

Map<String, String> _prefixSecondaryRuleProviders({
  required Map<String, Object?> ruleProviders,
  required String prefix,
  required String providersDir,
  required Map<String, String> httpRuleProviders,
  required Set<String> taken,
  required Map<String, Map<String, Object?>> addedRuleProviders,
}) {
  final aliases = <String, String>{};
  for (final entry in ruleProviders.entries) {
    final rawName = entry.key;
    final def = _asStringMap(entry.value);
    final httpKey = _httpRuleProviderKey(def);
    if (httpKey.isNotEmpty && httpRuleProviders.containsKey(httpKey)) {
      aliases[rawName] = httpRuleProviders[httpKey]!;
      continue;
    }
    final prefixedName = '$prefix$rawName';
    if (def['type']?.toString().toLowerCase() == 'http') {
      final format = def['format']?.toString().toLowerCase() ?? 'yaml';
      final ext = format == 'mrs' ? 'mrs' : (format == 'text' ? 'txt' : 'yaml');
      def['path'] = p.join(
        providersDir,
        'rules',
        '${_safeFileStem(prefixedName)}.$ext',
      );
    }
    aliases[rawName] = prefixedName;
    if (httpKey.isNotEmpty) httpRuleProviders[httpKey] = prefixedName;
    taken.add(prefixedName);
    addedRuleProviders[prefixedName] = def;
  }
  return aliases;
}

SynthesizedSecondaryProfile _synthesizeSingleSecondary({
  required SecondaryProfileSource source,
  required Set<String> taken,
  required Map<String, String> httpRuleProviders,
  required bool mergeDns,
  required Map<String, Object?> existingDnsPolicies,
  required List<Map<String, Object?>> addedProxies,
  required List<Map<String, Object?>> addedGroups,
  required Map<String, Map<String, Object?>> addedProxyProviders,
  required Map<String, Map<String, Object?>> addedRuleProviders,
  required Map<String, List<String>> addedSubRules,
  required Map<String, Object?> mergedDnsPolicies,
}) {
  final prefix = allocateSecondaryPrefix(source.profileId, taken);
  final catalog = extractOutboundCatalog(source.doc);
  final secProxies = _asMapList(source.doc['proxies']);
  final localProxyNames = _prefixSecondaryProxies(
    proxies: secProxies,
    prefix: prefix,
    taken: taken,
    addedProxies: addedProxies,
  );
  final localProxyTypes = _proxyTypesOf(secProxies);
  final localProviderNames = _prefixSecondaryProxyProviders(
    providers: _asStringMap(source.doc['proxy-providers']),
    prefix: prefix,
    providersDir: source.providersDir,
    taken: taken,
    addedProxyProviders: addedProxyProviders,
  );
  _prefixSecondaryGroups(
    groups: _asMapList(source.doc['proxy-groups']),
    prefix: prefix,
    localProxyNames: localProxyNames,
    localProxyTypes: localProxyTypes,
    localProviderNames: localProviderNames,
    taken: taken,
    addedGroups: addedGroups,
  );
  final ruleAliases = _prefixSecondaryRuleProviders(
    ruleProviders: _asStringMap(source.doc['rule-providers']),
    prefix: prefix,
    providersDir: source.providersDir,
    httpRuleProviders: httpRuleProviders,
    taken: taken,
    addedRuleProviders: addedRuleProviders,
  );
  final secSubRules = _asStringMap(source.doc['sub-rules']);
  final subRuleMap = {for (final key in secSubRules.keys) key: '$prefix$key'};
  List<String> scopeRules(Object? raw) => [
    for (final line in _asStringList(raw))
      rewriteRuleForScope(
        line,
        prefix: prefix,
        ruleProviderAliases: ruleAliases,
        subRuleMap: subRuleMap,
      ),
  ];
  for (final entry in secSubRules.entries) {
    final mappedKey = subRuleMap[entry.key]!;
    taken.add(mappedKey);
    addedSubRules[mappedKey] = scopeRules(entry.value);
  }
  final entryBlock = '${prefix}rules';
  final entryProxyName = '${prefix}entry';
  taken.add(entryBlock);
  taken.add(entryProxyName);
  addedSubRules[entryBlock] = scopeRules(source.doc['rules']);
  addedProxies.add({
    'name': entryProxyName,
    'type': 'rematch',
    'target-sub-rule': entryBlock,
  });
  if (mergeDns) {
    final secPolicies = _asStringMap(
      _asStringMap(source.doc['dns'])['nameserver-policy'],
    );
    for (final entry in secPolicies.entries) {
      if (!existingDnsPolicies.containsKey(entry.key) &&
          !mergedDnsPolicies.containsKey(entry.key)) {
        mergedDnsPolicies[entry.key] = entry.value;
      }
    }
  }
  return SynthesizedSecondaryProfile(
    profileId: source.profileId,
    prefix: prefix,
    entryProxyName: entryProxyName,
    catalog: catalog,
  );
}

MultiSubSynthesisResult synthesizeMultiSubscription({
  required Map<String, Object?> primaryDoc,
  required Set<int> referencedProfileIds,
  required Map<int, SecondaryProfileSource> secondaryProfiles,
  required Set<String> occupied,
}) {
  if (referencedProfileIds.isEmpty) {
    return const MultiSubSynthesisResult();
  }
  final taken = Set<String>.from(occupied);
  final primaryProxies = _asMapList(primaryDoc['proxies']);
  final sortedPrimaryProxies = [
    for (final pDef in primaryProxies)
      if ((pDef['name']?.toString() ?? '').isNotEmpty) pDef['name'].toString(),
  ]..sort();
  final primaryProxyTypes = _proxyTypesOf(primaryProxies);
  final sortedPrimaryProviders = _asStringMap(
    primaryDoc['proxy-providers'],
  ).keys.toList()..sort();
  final primaryGroups = _asMapList(primaryDoc['proxy-groups']);
  final updatedPrimary = _isolatePrimaryGroups(
    primaryGroups: primaryGroups,
    sortedPrimaryProxies: sortedPrimaryProxies,
    primaryProxyTypes: primaryProxyTypes,
    sortedPrimaryProviders: sortedPrimaryProviders,
  );
  final httpRuleProviders = <String, String>{};
  for (final entry in _asStringMap(primaryDoc['rule-providers']).entries) {
    final key = _httpRuleProviderKey(_asStringMap(entry.value));
    if (key.isNotEmpty) httpRuleProviders[key] = entry.key;
  }
  final primaryDns = _asStringMap(primaryDoc['dns']);
  final mergeDns = primaryDns['enable'] != false;
  final dnsPolicies = _asStringMap(primaryDns['nameserver-policy']);

  final profiles = <int, SynthesizedSecondaryProfile>{};
  final addedProxies = <Map<String, Object?>>[];
  final addedGroups = <Map<String, Object?>>[];
  final addedProxyProviders = <String, Map<String, Object?>>{};
  final addedRuleProviders = <String, Map<String, Object?>>{};
  final addedSubRules = <String, List<String>>{};
  final mergedDnsPolicies = <String, Object?>{};

  for (final profileId in referencedProfileIds.toList()..sort()) {
    final source = secondaryProfiles[profileId];
    if (source == null) continue;
    profiles[profileId] = _synthesizeSingleSecondary(
      source: source,
      taken: taken,
      httpRuleProviders: httpRuleProviders,
      mergeDns: mergeDns,
      existingDnsPolicies: dnsPolicies,
      addedProxies: addedProxies,
      addedGroups: addedGroups,
      addedProxyProviders: addedProxyProviders,
      addedRuleProviders: addedRuleProviders,
      addedSubRules: addedSubRules,
      mergedDnsPolicies: mergedDnsPolicies,
    );
  }
  return MultiSubSynthesisResult(
    profiles: profiles,
    addedProxies: addedProxies,
    updatedPrimaryGroups: identical(updatedPrimary, primaryGroups)
        ? null
        : updatedPrimary,
    addedGroups: addedGroups,
    addedProxyProviders: addedProxyProviders,
    addedRuleProviders: addedRuleProviders,
    addedSubRules: addedSubRules,
    mergedDnsPolicies: mergedDnsPolicies,
  );
}
