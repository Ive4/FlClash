// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../app_proxy.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AppProxyTarget _$AppProxyTargetFromJson(Map<String, dynamic> json) =>
    _AppProxyTarget(
      kind:
          $enumDecodeNullable(_$AppProxyTargetKindEnumMap, json['kind']) ??
          AppProxyTargetKind.follow,
      profileId: (json['profileId'] as num?)?.toInt(),
      name: json['name'] as String? ?? '',
      fingerprint: json['fingerprint'] as String? ?? '',
    );

Map<String, dynamic> _$AppProxyTargetToJson(_AppProxyTarget instance) =>
    <String, dynamic>{
      'kind': _$AppProxyTargetKindEnumMap[instance.kind]!,
      'profileId': instance.profileId,
      'name': instance.name,
      'fingerprint': instance.fingerprint,
    };

const _$AppProxyTargetKindEnumMap = {
  AppProxyTargetKind.follow: 'follow',
  AppProxyTargetKind.direct: 'direct',
  AppProxyTargetKind.reject: 'reject',
  AppProxyTargetKind.group: 'group',
  AppProxyTargetKind.node: 'node',
  AppProxyTargetKind.profile: 'profile',
};

_AppProxyCustomRule _$AppProxyCustomRuleFromJson(Map<String, dynamic> json) =>
    _AppProxyCustomRule(
      kind: $enumDecode(_$AppProxyCustomRuleKindEnumMap, json['kind']),
      value: json['value'] as String,
      target: json['target'] == null
          ? const AppProxyTarget()
          : AppProxyTarget.fromJson(json['target'] as Map<String, dynamic>),
      enabled: json['enabled'] as bool? ?? true,
    );

Map<String, dynamic> _$AppProxyCustomRuleToJson(_AppProxyCustomRule instance) =>
    <String, dynamic>{
      'kind': _$AppProxyCustomRuleKindEnumMap[instance.kind]!,
      'value': instance.value,
      'target': instance.target,
      'enabled': instance.enabled,
    };

const _$AppProxyCustomRuleKindEnumMap = {
  AppProxyCustomRuleKind.domain: 'domain',
  AppProxyCustomRuleKind.domainSuffix: 'domainSuffix',
  AppProxyCustomRuleKind.domainKeyword: 'domainKeyword',
  AppProxyCustomRuleKind.ipCidr: 'ipCidr',
  AppProxyCustomRuleKind.dstPort: 'dstPort',
  AppProxyCustomRuleKind.ruleSet: 'ruleSet',
};

_AppProxyRule _$AppProxyRuleFromJson(Map<String, dynamic> json) =>
    _AppProxyRule(
      id: json['id'] as String,
      appKey: json['appKey'] as String,
      label: json['label'] as String? ?? '',
      matchMode:
          $enumDecodeNullable(_$AppProxyMatchModeEnumMap, json['matchMode']) ??
          AppProxyMatchMode.processName,
      matchDirectory: json['matchDirectory'] as String?,
      target: json['target'] == null
          ? const AppProxyTarget()
          : AppProxyTarget.fromJson(json['target'] as Map<String, dynamic>),
      routeMode:
          $enumDecodeNullable(_$AppProxyRouteModeEnumMap, json['routeMode']) ??
          AppProxyRouteMode.followRules,
      rejectMissing: json['rejectMissing'] as bool? ?? true,
      enabled: json['enabled'] as bool? ?? true,
      udp: json['udp'] as bool? ?? true,
      customRules:
          (json['customRules'] as List<dynamic>?)
              ?.map(
                (e) => AppProxyCustomRule.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const [],
    );

Map<String, dynamic> _$AppProxyRuleToJson(_AppProxyRule instance) =>
    <String, dynamic>{
      'id': instance.id,
      'appKey': instance.appKey,
      'label': instance.label,
      'matchMode': _$AppProxyMatchModeEnumMap[instance.matchMode]!,
      'matchDirectory': instance.matchDirectory,
      'target': instance.target,
      'routeMode': _$AppProxyRouteModeEnumMap[instance.routeMode]!,
      'rejectMissing': instance.rejectMissing,
      'enabled': instance.enabled,
      'udp': instance.udp,
      'customRules': instance.customRules,
    };

const _$AppProxyMatchModeEnumMap = {
  AppProxyMatchMode.exactPath: 'exactPath',
  AppProxyMatchMode.directoryImage: 'directoryImage',
  AppProxyMatchMode.processName: 'processName',
  AppProxyMatchMode.packageName: 'packageName',
};

const _$AppProxyRouteModeEnumMap = {
  AppProxyRouteMode.followRules: 'followRules',
  AppProxyRouteMode.forceOutbound: 'forceOutbound',
};

_AppProxyDefaultOutbound _$AppProxyDefaultOutboundFromJson(
  Map<String, dynamic> json,
) => _AppProxyDefaultOutbound(
  target: json['target'] == null
      ? const AppProxyTarget()
      : AppProxyTarget.fromJson(json['target'] as Map<String, dynamic>),
  routeMode:
      $enumDecodeNullable(_$AppProxyRouteModeEnumMap, json['routeMode']) ??
      AppProxyRouteMode.followRules,
  rejectMissing: json['rejectMissing'] as bool? ?? true,
);

Map<String, dynamic> _$AppProxyDefaultOutboundToJson(
  _AppProxyDefaultOutbound instance,
) => <String, dynamic>{
  'target': instance.target,
  'routeMode': _$AppProxyRouteModeEnumMap[instance.routeMode]!,
  'rejectMissing': instance.rejectMissing,
};

_AppProxyScope _$AppProxyScopeFromJson(Map<String, dynamic> json) =>
    _AppProxyScope(
      rules:
          (json['rules'] as List<dynamic>?)
              ?.map((e) => AppProxyRule.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      defaultOutbound: json['defaultOutbound'] == null
          ? const AppProxyDefaultOutbound()
          : AppProxyDefaultOutbound.fromJson(
              json['defaultOutbound'] as Map<String, dynamic>,
            ),
    );

Map<String, dynamic> _$AppProxyScopeToJson(_AppProxyScope instance) =>
    <String, dynamic>{
      'rules': instance.rules,
      'defaultOutbound': instance.defaultOutbound,
    };

_AppProxyProps _$AppProxyPropsFromJson(Map<String, dynamic> json) =>
    _AppProxyProps(
      mode:
          $enumDecodeNullable(_$AppProxyModeEnumMap, json['mode']) ??
          AppProxyMode.off,
      globalScope: json['globalScope'] == null
          ? const AppProxyScope()
          : AppProxyScope.fromJson(json['globalScope'] as Map<String, dynamic>),
      profileScopes:
          (json['profileScopes'] as Map<String, dynamic>?)?.map(
            (k, e) =>
                MapEntry(k, AppProxyScope.fromJson(e as Map<String, dynamic>)),
          ) ??
          const {},
    );

Map<String, dynamic> _$AppProxyPropsToJson(_AppProxyProps instance) =>
    <String, dynamic>{
      'mode': _$AppProxyModeEnumMap[instance.mode]!,
      'globalScope': instance.globalScope,
      'profileScopes': instance.profileScopes,
    };

const _$AppProxyModeEnumMap = {
  AppProxyMode.off: 'off',
  AppProxyMode.rules: 'rules',
  AppProxyMode.whitelist: 'whitelist',
  AppProxyMode.blacklist: 'blacklist',
};
