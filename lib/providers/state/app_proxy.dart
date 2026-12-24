part of '../state.dart';

class ProfileTargetCatalog {
  const ProfileTargetCatalog({
    required this.profileId,
    required this.label,
    required this.type,
    this.groups = const {},
    this.nodes = const {},
    this.hasProxyProviders = false,
    this.loadError,
  });

  final int profileId;
  final String label;
  final ProfileType type;
  final Map<String, String> groups;
  final Map<String, ({String type, String fingerprint})> nodes;
  final bool hasProxyProviders;
  final String? loadError;
}

Map<String, Object?> parseYamlMapOrEmpty(String content) {
  if (content.trim().isEmpty) return const {};
  final parsed = loadPlainYaml(content);
  if (parsed is Map) {
    return parsed.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

Future<Map<String, Object?>> loadProfileDocForAppProxy({
  required Ref ref,
  required CoreController core,
  required Profile profile,
}) async {
  if (profile.type == ProfileType.custom) {
    final custom = await database.readApart(_customSetupReader(profile.id));
    final allProviders = ref.read(profileProvidersProvider);
    final usedProxyProviders = <String>{
      for (final group in custom.proxyGroups) ...?group.use,
    };
    final proxyProviders = <String, Object?>{};
    for (final entry in allProviders.entries) {
      if (!usedProxyProviders.contains(entry.key)) continue;
      proxyProviders[entry.key] = {
        'type': 'file',
        'path': await appPath.getProfilePath(entry.value.toString()),
        ...?profile.overrides.proxyProviders[entry.key]?.definition,
      };
    }
    final usedRuleProviders = <String>{
      for (final rule in custom.rules) ...rule.ruleSets,
      ...profile.overrides.ruleSets,
    };
    final ruleProviders = <String, Object?>{};
    for (final provider in custom.clashProviders) {
      if (!usedRuleProviders.contains(provider.label)) continue;
      ruleProviders[provider.label] = provider.definition(await provider.path);
    }
    return {
      'proxies': appProxiesPayload(
        custom.appProxies,
        dialers: custom.proxyDialers,
        groups: custom.proxyGroups,
      ),
      if (custom.proxyGroups.isNotEmpty)
        'proxy-groups': [
          for (final group in custom.proxyGroups) group.definition,
        ],
      'rules': [for (final rule in custom.rules) rule.rawValue],
      if (proxyProviders.isNotEmpty) 'proxy-providers': proxyProviders,
      if (ruleProviders.isNotEmpty) 'rule-providers': ruleProviders,
    };
  }
  final recipe = await sourceRecipeOf(
    profileId: profile.id,
    type: profile.type,
    trustInbounds: false,
    scriptId: profile.scriptId,
  );
  try {
    final preview = await core.previewProfile(recipe, document: true);
    if (preview.document case final doc? when doc.isNotEmpty) {
      return await compute(parseYamlMapOrEmpty, doc);
    }
  } catch (_) {
    // Fall back to the raw profile file when Core preview is unavailable.
  }
  final file = File(recipe.source);
  if (!await file.exists()) return const {};
  final text = await file.readAsString();
  return compute(parseYamlMapOrEmpty, text);
}

@Riverpod(retry: _noRetry)
Future<List<ProfileTargetCatalog>> appProxyCatalogs(Ref ref) async {
  final profiles = ref.watch(profilesProvider);
  final core = ref.read(coreHandlerProvider);
  final catalogs = <ProfileTargetCatalog>[];
  for (final profile in profiles) {
    try {
      final doc = await loadProfileDocForAppProxy(
        ref: ref,
        core: core,
        profile: profile,
      );
      final catalog = extractOutboundCatalog(doc);
      catalogs.add(
        ProfileTargetCatalog(
          profileId: profile.id,
          label: profile.realLabel,
          type: profile.type,
          groups: catalog.groups,
          nodes: catalog.nodes,
          hasProxyProviders: catalog.hasProxyProviders,
        ),
      );
    } catch (error) {
      catalogs.add(
        ProfileTargetCatalog(
          profileId: profile.id,
          label: profile.realLabel,
          type: profile.type,
          loadError: compactError(error),
        ),
      );
    }
  }
  return catalogs;
}

@riverpod
Map<int, String> activeSynthesizedSubPrefixes(Ref ref) {
  final profiles = ref.watch(profilesProvider);
  final groups = ref.watch(groupsProvider);
  final prefixes = <int, String>{};
  final occupied = <String>{
    for (final g in groups) ...[g.name, for (final proxy in g.all) proxy.name],
  };
  for (final profile in profiles) {
    final base = allocateSecondaryPrefix(profile.id, const {});
    final stem = base.substring(0, base.length - 1);
    final entryPattern = RegExp('^(${RegExp.escape(stem)}(?:-\\d+)?-)entry\$');
    final collisionPattern = RegExp('^(${RegExp.escape(stem)}-\\d+-)');
    String? matched;
    for (final name in occupied) {
      final entryMatch = entryPattern.firstMatch(name);
      if (entryMatch != null) {
        matched = entryMatch.group(1);
        break;
      }
    }
    if (matched == null) {
      if (occupied.any(
        (name) => name.startsWith(base) && !collisionPattern.hasMatch(name),
      )) {
        matched = base;
      } else {
        for (final name in occupied) {
          final collisionMatch = collisionPattern.firstMatch(name);
          if (collisionMatch != null) {
            matched = collisionMatch.group(1);
            break;
          }
        }
      }
    }
    if (matched != null) {
      prefixes[profile.id] = matched;
    }
  }
  return prefixes;
}

@riverpod
Set<String> liveAppProxyNames(Ref ref) {
  final groups = ref.watch(groupsProvider);
  final names = <String>{};
  for (final group in groups) {
    names.add(group.name);
    for (final proxy in group.all) {
      names.add(proxy.name);
    }
  }
  return names;
}

String? resolveRuntimeProxyName(
  AppProxyTarget target, {
  required int? activeProfileId,
  required Map<int, String> activePrefixes,
  required Set<String> liveProxyNames,
}) {
  switch (target.kind) {
    case AppProxyTargetKind.follow:
    case AppProxyTargetKind.direct:
    case AppProxyTargetKind.reject:
    case AppProxyTargetKind.profile:
      return null;
    case AppProxyTargetKind.group:
    case AppProxyTargetKind.node:
      final isSecondary =
          target.profileId != null && target.profileId != activeProfileId;
      if (isSecondary) {
        final prefix = activePrefixes[target.profileId!];
        if (prefix == null) return null;
        final runtimeName = '$prefix${target.name}';
        return liveProxyNames.contains(runtimeName) ? runtimeName : null;
      }
      return liveProxyNames.contains(target.name) ? target.name : null;
  }
}
