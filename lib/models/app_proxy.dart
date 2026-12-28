import 'package:collection/collection.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'generated/app_proxy.freezed.dart';
part 'generated/app_proxy.g.dart';

enum AppProxyMode { off, rules, whitelist, blacklist }

enum AppProxyMatchMode { exactPath, directoryImage, processName, packageName }

enum AppProxyTargetKind { follow, direct, reject, group, node, profile }

enum AppProxyRouteMode { followRules, forceOutbound }

enum AppProxyCustomRuleKind {
  domain,
  domainSuffix,
  domainKeyword,
  ipCidr,
  dstPort,
  ruleSet,
}

@freezed
abstract class AppProxyTarget with _$AppProxyTarget {
  const factory AppProxyTarget({
    @Default(AppProxyTargetKind.follow) AppProxyTargetKind kind,
    int? profileId,
    @Default('') String name,
    @Default('') String fingerprint,
  }) = _AppProxyTarget;

  const AppProxyTarget._();

  factory AppProxyTarget.fromJson(Map<String, Object?> json) =>
      _$AppProxyTargetFromJson(json);

  static const followTarget = AppProxyTarget();
  static const directTarget = AppProxyTarget(kind: AppProxyTargetKind.direct);
  static const rejectTarget = AppProxyTarget(kind: AppProxyTargetKind.reject);

  static AppProxyTarget group(String name, {int? profileId}) => AppProxyTarget(
    kind: AppProxyTargetKind.group,
    profileId: profileId,
    name: name,
  );

  static AppProxyTarget node(
    String name, {
    int? profileId,
    String fingerprint = '',
  }) => AppProxyTarget(
    kind: AppProxyTargetKind.node,
    profileId: profileId,
    name: name,
    fingerprint: fingerprint,
  );

  static AppProxyTarget profile(int profileId, {String name = ''}) =>
      AppProxyTarget(
        kind: AppProxyTargetKind.profile,
        profileId: profileId,
        name: name,
      );

  bool isCrossSubscription(int? activeProfileId) =>
      (kind == AppProxyTargetKind.group ||
          kind == AppProxyTargetKind.node ||
          kind == AppProxyTargetKind.profile) &&
      profileId != null &&
      profileId != activeProfileId;

  bool get isStaticOutbound =>
      kind == AppProxyTargetKind.direct ||
      kind == AppProxyTargetKind.reject ||
      kind == AppProxyTargetKind.group ||
      kind == AppProxyTargetKind.node ||
      kind == AppProxyTargetKind.profile;
}

@freezed
abstract class AppProxyCustomRule with _$AppProxyCustomRule {
  const factory AppProxyCustomRule({
    required AppProxyCustomRuleKind kind,
    required String value,
    @Default(AppProxyTarget()) AppProxyTarget target,
    @Default(true) bool enabled,
  }) = _AppProxyCustomRule;

  factory AppProxyCustomRule.fromJson(Map<String, Object?> json) =>
      _$AppProxyCustomRuleFromJson(json);
}

@freezed
abstract class AppProxyRule with _$AppProxyRule {
  const factory AppProxyRule({
    required String id,
    required String appKey,
    @Default('') String label,
    @Default(AppProxyMatchMode.processName) AppProxyMatchMode matchMode,
    String? matchDirectory,
    @Default(AppProxyTarget()) AppProxyTarget target,
    @Default(AppProxyRouteMode.followRules) AppProxyRouteMode routeMode,
    @Default(true) bool rejectMissing,
    @Default(true) bool enabled,
    @Default(true) bool udp,
    @Default([]) List<AppProxyCustomRule> customRules,
  }) = _AppProxyRule;

  factory AppProxyRule.fromJson(Map<String, Object?> json) =>
      _$AppProxyRuleFromJson(json);
}

@freezed
abstract class AppProxyDefaultOutbound with _$AppProxyDefaultOutbound {
  const factory AppProxyDefaultOutbound({
    @Default(AppProxyTarget()) AppProxyTarget target,
    @Default(AppProxyRouteMode.followRules) AppProxyRouteMode routeMode,
    @Default(true) bool rejectMissing,
  }) = _AppProxyDefaultOutbound;

  factory AppProxyDefaultOutbound.fromJson(Map<String, Object?> json) =>
      _$AppProxyDefaultOutboundFromJson(json);
}

@freezed
abstract class AppProxyScope with _$AppProxyScope {
  const factory AppProxyScope({
    @Default([]) List<AppProxyRule> rules,
    @Default(AppProxyDefaultOutbound()) AppProxyDefaultOutbound defaultOutbound,
  }) = _AppProxyScope;

  factory AppProxyScope.fromJson(Map<String, Object?> json) =>
      _$AppProxyScopeFromJson(json);
}

@freezed
abstract class AppProxyProps with _$AppProxyProps {
  const factory AppProxyProps({
    @Default(AppProxyMode.off) AppProxyMode mode,
    @Default(AppProxyScope()) AppProxyScope globalScope,
    @Default({}) Map<String, AppProxyScope> profileScopes,
  }) = _AppProxyProps;

  factory AppProxyProps.fromJson(Map<String, Object?> json) =>
      _$AppProxyPropsFromJson(json);
}

const defaultAppProxyProps = AppProxyProps();

String _normalizedKeySegment(String value) {
  var trimmed = value.trim();
  if (RegExp(r'^[a-zA-Z]:[\\/]|^\\\\').hasMatch(trimmed)) {
    trimmed = trimmed.replaceAll('/', r'\');
    while (trimmed.length > 3 && trimmed.endsWith(r'\')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.toLowerCase();
  }
  while (trimmed.length > 1 &&
      (trimmed.endsWith('/') || trimmed.endsWith(r'\'))) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

String _ruleMergeKey(AppProxyRule rule) {
  final key = _normalizedKeySegment(rule.appKey);
  return switch (rule.matchMode) {
    AppProxyMatchMode.packageName => 'pkg:${key.toLowerCase()}',
    AppProxyMatchMode.processName => 'name:${key.toLowerCase()}',
    AppProxyMatchMode.exactPath => 'path:$key',
    AppProxyMatchMode.directoryImage =>
      'dir:${_normalizedKeySegment(rule.matchDirectory ?? '')}|'
          '${key.split(RegExp(r'[\\/]')).last.toLowerCase()}',
  };
}

int _dirDepth(String? dir) {
  if (dir == null || dir.isEmpty) return 0;
  return dir.split(RegExp(r'[\\/]+')).where((part) => part.isNotEmpty).length;
}

int _specificityRank(AppProxyMatchMode mode) => switch (mode) {
  AppProxyMatchMode.exactPath => 0,
  AppProxyMatchMode.directoryImage => 1,
  AppProxyMatchMode.processName => 2,
  AppProxyMatchMode.packageName => 3,
};

extension AppProxyPropsExt on AppProxyProps {
  AppProxyScope scopeOf(int? profileId) => profileId == null
      ? globalScope
      : profileScopes['$profileId'] ?? const AppProxyScope();

  AppProxyProps withScope(int? profileId, AppProxyScope scope) {
    if (profileId == null) {
      return copyWith(globalScope: scope);
    }
    final next = Map<String, AppProxyScope>.from(profileScopes);
    if (scope.rules.isEmpty &&
        scope.defaultOutbound.target.kind == AppProxyTargetKind.follow) {
      next.remove('$profileId');
    } else {
      next['$profileId'] = scope;
    }
    return copyWith(profileScopes: next);
  }

  AppProxyProps withoutProfile(int profileId) {
    final key = '$profileId';
    if (!profileScopes.containsKey(key)) {
      return this;
    }
    final next = Map<String, AppProxyScope>.from(profileScopes)..remove(key);
    return copyWith(profileScopes: next);
  }

  List<AppProxyRule> effectiveRulesFor({
    required int? profileId,
    required bool isAndroid,
  }) {
    bool matchesPlatform(AppProxyRule rule) => isAndroid
        ? rule.matchMode == AppProxyMatchMode.packageName
        : rule.matchMode != AppProxyMatchMode.packageName;
    final globalRules = globalScope.rules.where(matchesPlatform);
    final profileRules = profileId == null
        ? const <AppProxyRule>[]
        : (profileScopes['$profileId']?.rules ?? const []).where(
            matchesPlatform,
          );
    final merged = <String, AppProxyRule>{};
    for (final rule in globalRules) {
      merged.putIfAbsent(_ruleMergeKey(rule), () => rule);
    }
    for (final rule in profileRules) {
      merged.putIfAbsent(_ruleMergeKey(rule), () => rule);
    }
    final list = merged.values.toList();
    list.sort((a, b) {
      final rankDiff =
          _specificityRank(a.matchMode) - _specificityRank(b.matchMode);
      if (rankDiff != 0) return rankDiff;
      final depthDiff =
          _dirDepth(b.matchDirectory) - _dirDepth(a.matchDirectory);
      if (depthDiff != 0) return depthDiff;
      return compareNatural(a.appKey.toLowerCase(), b.appKey.toLowerCase());
    });
    return list;
  }

  AppProxyDefaultOutbound effectiveDefaultOutboundFor(int? profileId) {
    if (profileId != null) {
      final scoped = profileScopes['$profileId']?.defaultOutbound;
      if (scoped != null && scoped.target.kind != AppProxyTargetKind.follow) {
        return scoped;
      }
    }
    return globalScope.defaultOutbound;
  }

  Set<int> referencedSecondaryProfileIds({
    required int? activeProfileId,
    required bool isAndroid,
  }) {
    if (mode == AppProxyMode.off) {
      return const {};
    }
    final ids = <int>{};
    void collect(AppProxyTarget target) {
      if (target.isCrossSubscription(activeProfileId)) {
        ids.add(target.profileId!);
      }
    }

    if (mode == AppProxyMode.rules || mode == AppProxyMode.whitelist) {
      for (final rule in effectiveRulesFor(
        profileId: activeProfileId,
        isAndroid: isAndroid,
      )) {
        if (!rule.enabled) continue;
        collect(rule.target);
        for (final custom in rule.customRules) {
          if (custom.enabled) collect(custom.target);
        }
      }
    }
    if (mode == AppProxyMode.rules) {
      collect(effectiveDefaultOutboundFor(activeProfileId).target);
    }
    return ids;
  }

  bool hasActiveEffect({required int? profileId, required bool isAndroid}) {
    if (mode == AppProxyMode.off) {
      return false;
    }
    if (mode == AppProxyMode.whitelist) {
      return true;
    }
    final hasEnabledRule = effectiveRulesFor(
      profileId: profileId,
      isAndroid: isAndroid,
    ).any((rule) => rule.enabled);
    if (mode == AppProxyMode.blacklist) {
      return hasEnabledRule;
    }
    return hasEnabledRule ||
        effectiveDefaultOutboundFor(profileId).target.kind !=
            AppProxyTargetKind.follow;
  }

  AppProxyProps pinUnboundTargetsTo(int profileId) {
    var changed = false;
    AppProxyTarget pinTarget(AppProxyTarget target) {
      if ((target.kind == AppProxyTargetKind.group ||
              target.kind == AppProxyTargetKind.node) &&
          target.profileId == null) {
        changed = true;
        return target.copyWith(profileId: profileId);
      }
      return target;
    }

    AppProxyScope pinScope(AppProxyScope scope) {
      var scopeChanged = false;
      final rules = <AppProxyRule>[];
      for (final rule in scope.rules) {
        final nextTarget = pinTarget(rule.target);
        var customChanged = false;
        final nextCustoms = <AppProxyCustomRule>[];
        for (final custom in rule.customRules) {
          final nextCustomTarget = pinTarget(custom.target);
          if (!identical(nextCustomTarget, custom.target)) {
            customChanged = true;
            nextCustoms.add(custom.copyWith(target: nextCustomTarget));
          } else {
            nextCustoms.add(custom);
          }
        }
        if (!identical(nextTarget, rule.target) || customChanged) {
          scopeChanged = true;
          rules.add(
            rule.copyWith(target: nextTarget, customRules: nextCustoms),
          );
        } else {
          rules.add(rule);
        }
      }
      final nextDefaultTarget = pinTarget(scope.defaultOutbound.target);
      final defaultChanged = !identical(
        nextDefaultTarget,
        scope.defaultOutbound.target,
      );
      if (!scopeChanged && !defaultChanged) {
        return scope;
      }
      return scope.copyWith(
        rules: rules,
        defaultOutbound: defaultChanged
            ? scope.defaultOutbound.copyWith(target: nextDefaultTarget)
            : scope.defaultOutbound,
      );
    }

    final nextGlobal = pinScope(globalScope);
    final key = '$profileId';
    final existingScoped = profileScopes[key];
    final nextScoped = existingScoped == null ? null : pinScope(existingScoped);
    if (!changed) {
      return this;
    }
    final nextProfiles =
        nextScoped == null || identical(nextScoped, existingScoped)
        ? profileScopes
        : (Map<String, AppProxyScope>.from(profileScopes)..[key] = nextScoped);
    return copyWith(globalScope: nextGlobal, profileScopes: nextProfiles);
  }
}
