import 'package:fl_clash/common/app_proxy/app_proxy_fingerprint.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/app_proxy/multi_subscription.dart';
import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/models/app_proxy.dart';

const localCatchAllRule = 'OR,((IN-TYPE,TUN),(PROCESS-NAME-REGEX,.+))';
const followPrimarySubRuleName = '${appProxyInternalPrefixBase}follow-primary';

enum AppProxyIssueKind {
  missingProfile,
  missingGroup,
  missingNode,
  fingerprintMismatch,
  invalidRule,
}

class AppProxyRuleIssue {
  const AppProxyRuleIssue({
    required this.ruleId,
    required this.kind,
    this.targetName = '',
    this.profileId,
  });

  final String ruleId;
  final AppProxyIssueKind kind;
  final String targetName;
  final int? profileId;
}

class AppProxyCompilationResult {
  const AppProxyCompilationResult({
    this.active = false,
    this.patches = const [],
    this.issues = const [],
    this.resolvedRuntimeNames = const {},
    this.synthesizedPrefixes = const {},
  });

  final bool active;
  final List<PatchEntry> patches;
  final List<AppProxyRuleIssue> issues;
  final Map<String, String> resolvedRuntimeNames;
  final Map<int, String> synthesizedPrefixes;
}

sealed class _ResolvedOutbound {
  const _ResolvedOutbound();
}

final class _PassThrough extends _ResolvedOutbound {
  const _PassThrough();
}

final class _DirectOutbound extends _ResolvedOutbound {
  const _DirectOutbound(this.name);
  final String name;
}

final class _MissingOutbound extends _ResolvedOutbound {
  const _MissingOutbound(this.issue, {required this.reject});
  final AppProxyRuleIssue issue;
  final bool reject;
}

String _matcherOf(AppProxyRule rule) {
  final key = rule.appKey.trim();
  if (rule.matchMode == AppProxyMatchMode.packageName) {
    return 'PROCESS-NAME,$key';
  }
  final windows =
      isWindowsPath(key) ||
      (rule.matchDirectory != null && isWindowsPath(rule.matchDirectory!));
  final flag = windows ? '(?i:' : '(?-i:';
  switch (rule.matchMode) {
    case AppProxyMatchMode.exactPath:
      return 'PROCESS-PATH-REGEX,$flag\\A${escapeRegexForRule(key)}\\z)';
    case AppProxyMatchMode.directoryImage:
      var dir = (rule.matchDirectory ?? '').trim();
      final sep = windows ? r'\' : '/';
      while (dir.length > (windows ? 3 : 1) &&
          (dir.endsWith(r'\') || dir.endsWith('/'))) {
        dir = dir.substring(0, dir.length - 1);
      }
      final sepRegex = windows ? r'\\' : '/';
      final anySubdir = windows ? r'(?:[^\\]+\\)*' : r'(?:[^/]+/)*';
      final suffix = dir.endsWith(sep) ? '' : sepRegex;
      return 'PROCESS-PATH-REGEX,$flag\\A${escapeRegexForRule(dir)}$suffix$anySubdir${escapeRegexForRule(imageNameOf(key))}\\z)';
    case AppProxyMatchMode.processName:
      final bundle = macosAppBundleName(key);
      if (bundle != null && !windows) {
        final escapedBundle = escapeRegexForRule('$bundle.app');
        return 'PROCESS-PATH-REGEX,(?-i:\\A.*/$escapedBundle/[^\\x00]+\\z)';
      }
      return 'PROCESS-NAME,${imageNameOf(key)}';
    case AppProxyMatchMode.packageName:
      return 'PROCESS-NAME,$key';
  }
}

String _customConditionOf(AppProxyCustomRule rule) {
  final value = rule.value.trim();
  return switch (rule.kind) {
    AppProxyCustomRuleKind.domain => 'DOMAIN,$value',
    AppProxyCustomRuleKind.domainSuffix => 'DOMAIN-SUFFIX,$value',
    AppProxyCustomRuleKind.domainKeyword => 'DOMAIN-KEYWORD,$value',
    AppProxyCustomRuleKind.ipCidr =>
      value.contains(':') ? 'IP-CIDR6,$value' : 'IP-CIDR,$value',
    AppProxyCustomRuleKind.dstPort => 'DST-PORT,$value',
    AppProxyCustomRuleKind.ruleSet => 'RULE-SET,$value',
  };
}

_ResolvedOutbound _resolveTarget(
  AppProxyTarget target, {
  required String ruleId,
  required bool rejectMissing,
  required int? activeProfileId,
  required AppProxyOutboundCatalog primaryCatalog,
  required Map<int, SynthesizedSecondaryProfile> synthesized,
}) {
  switch (target.kind) {
    case AppProxyTargetKind.follow:
      return const _PassThrough();
    case AppProxyTargetKind.direct:
      return const _DirectOutbound('DIRECT');
    case AppProxyTargetKind.reject:
      return const _DirectOutbound('REJECT');
    case AppProxyTargetKind.profile:
      final profileId = target.profileId;
      if (profileId == activeProfileId) return const _PassThrough();
      final sec = profileId == null ? null : synthesized[profileId];
      if (sec == null) {
        return _MissingOutbound(
          AppProxyRuleIssue(
            ruleId: ruleId,
            kind: AppProxyIssueKind.missingProfile,
            profileId: profileId,
            targetName: target.name,
          ),
          reject: rejectMissing,
        );
      }
      return _DirectOutbound(sec.entryProxyName);
    case AppProxyTargetKind.group:
    case AppProxyTargetKind.node:
      return _resolveCatalogTarget(
        target,
        ruleId: ruleId,
        rejectMissing: rejectMissing,
        activeProfileId: activeProfileId,
        primaryCatalog: primaryCatalog,
        synthesized: synthesized,
      );
  }
}

_ResolvedOutbound _resolveCatalogTarget(
  AppProxyTarget target, {
  required String ruleId,
  required bool rejectMissing,
  required int? activeProfileId,
  required AppProxyOutboundCatalog primaryCatalog,
  required Map<int, SynthesizedSecondaryProfile> synthesized,
}) {
  final isSecondary =
      target.profileId != null && target.profileId != activeProfileId;
  final sec = isSecondary ? synthesized[target.profileId!] : null;
  if (isSecondary && sec == null) {
    return _MissingOutbound(
      AppProxyRuleIssue(
        ruleId: ruleId,
        kind: AppProxyIssueKind.missingProfile,
        profileId: target.profileId,
        targetName: target.name,
      ),
      reject: rejectMissing,
    );
  }
  final catalog = sec?.catalog ?? primaryCatalog;
  final prefix = sec?.prefix ?? '';
  if (target.kind == AppProxyTargetKind.group) {
    return catalog.groups.containsKey(target.name)
        ? _DirectOutbound('$prefix${target.name}')
        : _MissingOutbound(
            AppProxyRuleIssue(
              ruleId: ruleId,
              kind: AppProxyIssueKind.missingGroup,
              profileId: target.profileId,
              targetName: target.name,
            ),
            reject: rejectMissing,
          );
  }
  final node = catalog.nodes[target.name];
  if (node == null) {
    return _MissingOutbound(
      AppProxyRuleIssue(
        ruleId: ruleId,
        kind: AppProxyIssueKind.missingNode,
        profileId: target.profileId,
        targetName: target.name,
      ),
      reject: rejectMissing,
    );
  }
  if (target.fingerprint.isNotEmpty && node.fingerprint != target.fingerprint) {
    return _MissingOutbound(
      AppProxyRuleIssue(
        ruleId: ruleId,
        kind: AppProxyIssueKind.fingerprintMismatch,
        profileId: target.profileId,
        targetName: target.name,
      ),
      reject: rejectMissing,
    );
  }
  return _DirectOutbound('$prefix${target.name}');
}

List<String> _buildFollowRulesBlock({
  required String blockPrefix,
  required List<String> primaryRules,
  required Map<String, List<String>> primarySubRules,
  required String outbound,
  required bool udp,
  required Map<String, List<String>> outSubRules,
}) {
  final subRuleMap = {
    for (final key in primarySubRules.keys) key: '$blockPrefix-$key',
  };
  List<String> rewriteLines(List<String> source) {
    final out = <String>[];
    for (final line in source) {
      final guards = <String>[];
      final rewritten = rewriteRuleForScope(
        line,
        subRuleMap: subRuleMap,
        overrideOutbound: outbound,
        udp: udp,
        extraUdpGuards: guards,
      );
      out.addAll(guards);
      out.add(rewritten);
    }
    return out;
  }

  for (final entry in primarySubRules.entries) {
    outSubRules[subRuleMap[entry.key]!] = rewriteLines(entry.value);
  }
  return rewriteLines(primaryRules);
}

final class _CompileContext {
  _CompileContext({
    required this.activeProfileId,
    required this.primaryCatalog,
    required this.primaryRules,
    required this.primarySubRules,
    required this.synthesized,
    required this.outSubRules,
  });

  final int? activeProfileId;
  final AppProxyOutboundCatalog primaryCatalog;
  final List<String> primaryRules;
  final Map<String, List<String>> primarySubRules;
  final Map<int, SynthesizedSecondaryProfile> synthesized;
  final Map<String, List<String>> outSubRules;
  final List<String> outRules = [];
  final List<AppProxyRuleIssue> issues = [];
  final Map<String, String> runtimeNames = {};
  var _followPrimaryAdded = false;

  void ensureFollowPrimary() {
    if (_followPrimaryAdded) return;
    _followPrimaryAdded = true;
    outSubRules[followPrimarySubRuleName] = primaryRules;
  }

  _ResolvedOutbound resolve(
    AppProxyTarget target, {
    required String ruleId,
    required bool rejectMissing,
  }) => _resolveTarget(
    target,
    ruleId: ruleId,
    rejectMissing: rejectMissing,
    activeProfileId: activeProfileId,
    primaryCatalog: primaryCatalog,
    synthesized: synthesized,
  );
}

void _emitRule(
  _CompileContext ctx,
  AppProxyRule rule,
  int index,
  bool forceDirect,
) {
  final matcher = _matcherOf(rule);
  if (forceDirect) {
    ctx.outRules.add('$matcher,DIRECT');
    return;
  }
  final resolved = ctx.resolve(
    rule.target,
    ruleId: rule.id,
    rejectMissing: rule.rejectMissing,
  );
  final blockBase = '${appProxyInternalPrefixBase}r$index';
  final (:action, :udpGuard) = _mainActionOf(
    ctx,
    rule,
    matcher,
    blockBase,
    resolved,
  );
  final customLines = _customLinesOf(ctx, rule);
  if (customLines.isEmpty) {
    if (udpGuard != null) ctx.outRules.add(udpGuard);
    ctx.outRules.add(action);
    return;
  }
  final customBlock = '$blockBase-custom';
  final tailLine = _customTailOf(ctx, rule, blockBase, resolved);
  final tailUdpGuard = udpGuard != null && resolved is _DirectOutbound
      ? 'NETWORK,UDP,REJECT'
      : null;
  ctx.outSubRules[customBlock] = [...customLines, ?tailUdpGuard, tailLine];
  ctx.outRules.add('SUB-RULE,($matcher),$customBlock');
}

({String action, String? udpGuard}) _mainActionOf(
  _CompileContext ctx,
  AppProxyRule rule,
  String matcher,
  String blockBase,
  _ResolvedOutbound resolved,
) {
  switch (resolved) {
    case _PassThrough():
      ctx.ensureFollowPrimary();
      return (
        action: 'SUB-RULE,($matcher),$followPrimarySubRuleName',
        udpGuard: null,
      );
    case _DirectOutbound(:final name):
      ctx.runtimeNames[rule.id] = name;
      final follow =
          rule.routeMode == AppProxyRouteMode.followRules &&
          (rule.target.kind == AppProxyTargetKind.group ||
              rule.target.kind == AppProxyTargetKind.node);
      if (follow) {
        final block = '$blockBase-follow';
        ctx.outSubRules[block] = _buildFollowRulesBlock(
          blockPrefix: block,
          primaryRules: ctx.primaryRules,
          primarySubRules: ctx.primarySubRules,
          outbound: name,
          udp: rule.udp,
          outSubRules: ctx.outSubRules,
        );
        return (action: 'SUB-RULE,($matcher),$block', udpGuard: null);
      }
      final guard = !rule.udp && name != 'DIRECT' && name != 'REJECT'
          ? 'AND,((NETWORK,UDP),($matcher)),REJECT'
          : null;
      return (action: '$matcher,$name', udpGuard: guard);
    case _MissingOutbound(:final issue, :final reject):
      ctx.issues.add(issue);
      if (reject) return (action: '$matcher,REJECT', udpGuard: null);
      ctx.ensureFollowPrimary();
      return (
        action: 'SUB-RULE,($matcher),$followPrimarySubRuleName',
        udpGuard: null,
      );
  }
}

List<String> _customLinesOf(_CompileContext ctx, AppProxyRule rule) {
  final lines = <String>[];
  for (final custom in rule.customRules) {
    if (!custom.enabled || custom.value.trim().isEmpty) continue;
    final resolved = ctx.resolve(
      custom.target,
      ruleId: rule.id,
      rejectMissing: rule.rejectMissing,
    );
    final cond = _customConditionOf(custom);
    switch (resolved) {
      case _PassThrough():
        ctx.ensureFollowPrimary();
        lines.add('SUB-RULE,($cond),$followPrimarySubRuleName');
      case _DirectOutbound(:final name):
        if (!rule.udp && name != 'DIRECT' && name != 'REJECT') {
          lines.add('AND,((NETWORK,UDP),($cond)),REJECT');
        }
        lines.add('$cond,$name');
      case _MissingOutbound(:final issue, :final reject):
        ctx.issues.add(issue);
        if (reject) {
          lines.add('$cond,REJECT');
        } else {
          ctx.ensureFollowPrimary();
          lines.add('SUB-RULE,($cond),$followPrimarySubRuleName');
        }
    }
  }
  return lines;
}

String _customTailOf(
  _CompileContext ctx,
  AppProxyRule rule,
  String blockBase,
  _ResolvedOutbound resolved,
) {
  switch (resolved) {
    case _PassThrough():
      ctx.ensureFollowPrimary();
      return 'SUB-RULE,(MATCH),$followPrimarySubRuleName';
    case _DirectOutbound(:final name):
      final follow =
          rule.routeMode == AppProxyRouteMode.followRules &&
          (rule.target.kind == AppProxyTargetKind.group ||
              rule.target.kind == AppProxyTargetKind.node);
      return follow ? 'SUB-RULE,(MATCH),$blockBase-follow' : 'MATCH,$name';
    case _MissingOutbound(:final reject):
      if (reject) return 'MATCH,REJECT';
      ctx.ensureFollowPrimary();
      return 'SUB-RULE,(MATCH),$followPrimarySubRuleName';
  }
}

void _emitDefaultOutbound(
  _CompileContext ctx,
  AppProxyDefaultOutbound defaultOutbound,
) {
  if (defaultOutbound.target.kind == AppProxyTargetKind.follow) return;
  final resolved = ctx.resolve(
    defaultOutbound.target,
    ruleId: '__default__',
    rejectMissing: defaultOutbound.rejectMissing,
  );
  switch (resolved) {
    case _PassThrough():
      return;
    case _DirectOutbound(:final name):
      ctx.runtimeNames['__default__'] = name;
      final follow =
          defaultOutbound.routeMode == AppProxyRouteMode.followRules &&
          (defaultOutbound.target.kind == AppProxyTargetKind.group ||
              defaultOutbound.target.kind == AppProxyTargetKind.node);
      if (follow) {
        const block = '${appProxyInternalPrefixBase}default-follow';
        ctx.outSubRules[block] = _buildFollowRulesBlock(
          blockPrefix: block,
          primaryRules: ctx.primaryRules,
          primarySubRules: ctx.primarySubRules,
          outbound: name,
          udp: true,
          outSubRules: ctx.outSubRules,
        );
        ctx.outRules.add('SUB-RULE,($localCatchAllRule),$block');
      } else {
        ctx.outRules.add('$localCatchAllRule,$name');
      }
    case _MissingOutbound(:final issue, :final reject):
      ctx.issues.add(issue);
      if (reject) ctx.outRules.add('$localCatchAllRule,REJECT');
  }
}

List<PatchEntry> _buildPatches(
  Map<String, Object?> primaryDoc,
  MultiSubSynthesisResult synthesis,
  _CompileContext ctx,
) {
  final patches = <PatchEntry>[];
  if (synthesis.addedProxies.isNotEmpty) {
    final primaryProxies = primaryDoc['proxies'] is List
        ? primaryDoc['proxies'] as List
        : const [];
    patches.add(
      PatchEntry.replace(
        ['proxies'],
        [...primaryProxies, ...synthesis.addedProxies],
      ),
    );
  }
  if (synthesis.updatedPrimaryGroups != null ||
      synthesis.addedGroups.isNotEmpty) {
    final baseGroups =
        synthesis.updatedPrimaryGroups ??
        (primaryDoc['proxy-groups'] is List
            ? primaryDoc['proxy-groups'] as List
            : const []);
    patches.add(
      PatchEntry.replace(
        ['proxy-groups'],
        [...baseGroups, ...synthesis.addedGroups],
      ),
    );
  }
  if (synthesis.addedProxyProviders.isNotEmpty) {
    patches.add(
      PatchEntry.merge(['proxy-providers'], synthesis.addedProxyProviders),
    );
  }
  if (synthesis.addedRuleProviders.isNotEmpty) {
    patches.add(
      PatchEntry.merge(['rule-providers'], synthesis.addedRuleProviders),
    );
  }
  if (ctx.outSubRules.isNotEmpty) {
    patches.add(PatchEntry.merge(['sub-rules'], ctx.outSubRules));
  }
  if (synthesis.mergedDnsPolicies.isNotEmpty) {
    patches.add(
      PatchEntry.merge([
        'dns',
        'nameserver-policy',
      ], synthesis.mergedDnsPolicies),
    );
  }
  if (ctx.outRules.isNotEmpty) {
    patches.add(PatchEntry.prepend(['rules'], ctx.outRules));
  }
  return patches;
}

AppProxyCompilationResult compileAppProxy({
  required AppProxyProps config,
  required int? activeProfileId,
  required Map<String, Object?> primaryDoc,
  required List<String> addedRawRules,
  required Map<int, SecondaryProfileSource> secondaryProfiles,
  required bool isAndroid,
}) {
  if (!config.hasActiveEffect(
    profileId: activeProfileId,
    isAndroid: isAndroid,
  )) {
    return const AppProxyCompilationResult();
  }
  final synthesis = synthesizeMultiSubscription(
    primaryDoc: primaryDoc,
    referencedProfileIds: config.referencedSecondaryProfileIds(
      activeProfileId: activeProfileId,
      isAndroid: isAndroid,
    ),
    secondaryProfiles: secondaryProfiles,
    occupied: collectOccupiedNames(primaryDoc),
  );
  final primarySubRules = <String, List<String>>{};
  if (primaryDoc['sub-rules'] is Map) {
    for (final entry in (primaryDoc['sub-rules'] as Map).entries) {
      if (entry.value is List) {
        primarySubRules[entry.key.toString()] = [
          for (final line in entry.value as List) line.toString(),
        ];
      }
    }
  }
  final ctx = _CompileContext(
    activeProfileId: activeProfileId,
    primaryCatalog: extractOutboundCatalog(primaryDoc),
    primaryRules: [
      ...addedRawRules,
      if (primaryDoc['rules'] is List)
        for (final item in primaryDoc['rules'] as List) item.toString(),
    ],
    primarySubRules: primarySubRules,
    synthesized: synthesis.profiles,
    outSubRules: {...synthesis.addedSubRules},
  );
  final enabledRules = config
      .effectiveRulesFor(profileId: activeProfileId, isAndroid: isAndroid)
      .where((rule) => rule.enabled)
      .toList();
  for (var i = 0; i < enabledRules.length; i++) {
    final rule = enabledRules[i];
    if (validateAppProxyRule(rule, isAndroid: isAndroid) != null) {
      ctx.issues.add(
        AppProxyRuleIssue(ruleId: rule.id, kind: AppProxyIssueKind.invalidRule),
      );
      continue;
    }
    _emitRule(ctx, rule, i, config.mode == AppProxyMode.blacklist);
  }
  if (config.mode == AppProxyMode.whitelist) {
    ctx.outRules.add('$localCatchAllRule,DIRECT');
  } else if (config.mode == AppProxyMode.rules) {
    _emitDefaultOutbound(
      ctx,
      config.effectiveDefaultOutboundFor(activeProfileId),
    );
  }
  return AppProxyCompilationResult(
    active: true,
    patches: _buildPatches(primaryDoc, synthesis, ctx),
    issues: ctx.issues,
    resolvedRuntimeNames: ctx.runtimeNames,
    synthesizedPrefixes: {
      for (final entry in synthesis.profiles.entries)
        entry.key: entry.value.prefix,
    },
  );
}

typedef AppProxyCompileInput = ({
  AppProxyProps config,
  int? activeProfileId,
  Map<String, Object?> primaryDoc,
  List<String> addedRawRules,
  Map<int, SecondaryProfileSource> secondaryProfiles,
  bool isAndroid,
});

AppProxyCompilationResult compileAppProxyTask(AppProxyCompileInput input) =>
    compileAppProxy(
      config: input.config,
      activeProfileId: input.activeProfileId,
      primaryDoc: input.primaryDoc,
      addedRawRules: input.addedRawRules,
      secondaryProfiles: input.secondaryProfiles,
      isAndroid: input.isAndroid,
    );
