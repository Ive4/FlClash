import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/app_proxy/app_proxy_compiler.dart';
import 'package:fl_clash/common/app_proxy/multi_subscription.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// A recipe and what the Core read it to make; [digest] is null when the
/// preview was refused, which the apply then reports.
typedef BuiltProfile = ({Recipe recipe, String? digest, ConfigCounts counts});

class SetupProfileBuilder {
  SetupProfileBuilder(this._readRef, this._core);

  final Ref Function() _readRef;
  final CoreController Function() _core;
  Future<void> _sourceWrite = Future.value();

  Ref get _ref => _readRef();

  Future<BuiltProfile> build({
    required SetupState setupState,
    required ConfigInputs inputs,
  }) async {
    final recipe = await recipeOf(setupState: setupState, inputs: inputs);
    final ProfilePreview preview;
    try {
      preview = await _core().previewProfile(recipe);
    } on CoreMethodException catch (error) {
      if (error.kind != 'rejected') rethrow;
      return (recipe: recipe, digest: null, counts: noConfigCounts);
    }
    return (
      recipe: recipe,
      digest: preview.digest,
      counts: (
        groups: preview.proxyGroups.length,
        proxies: preview.proxies.length,
        rules: preview.rules,
      ),
    );
  }

  Future<Recipe> recipeOf({
    required SetupState setupState,
    required ConfigInputs inputs,
  }) async {
    final profileId = setupState.profileId;
    final type = setupState.profileType;
    final customDoc = profileId != null && type != ProfileType.custom
        ? null
        : await _buildCustomDocMap(setupState);
    final source = profileId != null && type != ProfileType.custom
        ? await sourceRecipeOf(
            profileId: profileId,
            type: type,
            trustInbounds: setupState.trustInbounds,
            scriptId:
                setupState.script?.id ??
                _ref.read(profileProvider(profileId))?.scriptId,
          )
        : Recipe(source: await _writeSource(setupState, customDoc!));
    String? defaultHostname;
    Future<String> readDefaultHostname() async {
      final cached = defaultHostname;
      if (cached != null) return cached;
      final resolved = await _ref.read(tailnetDefaultHostnameProvider.future);
      defaultHostname = resolved;
      return resolved;
    }

    final tailscales = <Tailscale>[
      for (final account in inputs.resolvedTailscales)
        await account.withDefaultHostname(readDefaultHostname),
    ];
    final basePatch = recipePatchOf(
      PatchInputs(
        patchConfig: inputs.patchConfig,
        overrides: setupState.overrides,
        bypassPrivateRoute: inputs.bypassPrivateRoute,
        appendSystemDns: inputs.appendSystemDns,
        addedRules: setupState.addedRules,
        defaultUA: globalState.packageInfo.ua,
        authentication: inputs.authentication.credentials,
        exitTargets: setupState.exitTargets,
        mitmModules: setupState.mitmModules,
        tailscale: primaryTailscaleOf(tailscales),
        tailscales: tailscales,
      ),
    );
    final appProxyPatches = await _buildAppProxyPatches(
      setupState: setupState,
      inputs: inputs,
      source: source,
      customDoc: customDoc,
    );
    return source.withPatch(
      appProxyPatches.isEmpty ? basePatch : [...basePatch, ...appProxyPatches],
      hostEffects: !_ref.read(isDeveloperBuildProvider),
    );
  }

  Future<List<PatchEntry>> _buildAppProxyPatches({
    required SetupState setupState,
    required ConfigInputs inputs,
    required Recipe source,
    required Map<String, Object?>? customDoc,
  }) async {
    if (!system.isDesktop) {
      return const [];
    }
    final profileId = setupState.profileId;
    final isAndroid = system.isAndroid;
    if (!inputs.appProxy.hasActiveEffect(
      profileId: profileId,
      isAndroid: isAndroid,
    )) {
      return const [];
    }
    final primaryDoc = customDoc ?? await _loadNormalDocMap(source);
    final refIds = inputs.appProxy.referencedSecondaryProfileIds(
      activeProfileId: profileId,
      isAndroid: isAndroid,
    );
    final secondaryProfiles = <int, SecondaryProfileSource>{};
    for (final secId in refIds) {
      final profile = _ref.read(profileProvider(secId));
      if (profile == null) continue;
      try {
        await appPath.ensureProviderDirs(secId);
      } on FileSystemException catch (error) {
        commonPrint.log(
          'secondary provider dirs unavailable: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
      final doc = await loadProfileDocForAppProxy(
        ref: _ref,
        core: _core(),
        profile: profile,
      );
      secondaryProfiles[secId] = SecondaryProfileSource(
        profileId: secId,
        label: profile.realLabel,
        doc: doc,
        providersDir: await appPath.getProfileProvidersPath(secId),
      );
    }
    final result = await compute(compileAppProxyTask, (
      config: inputs.appProxy,
      activeProfileId: profileId,
      primaryDoc: primaryDoc,
      addedRawRules: [for (final rule in setupState.addedRules) rule.rawValue],
      secondaryProfiles: secondaryProfiles,
      isAndroid: isAndroid,
    ));
    return result.patches;
  }

  Future<Map<String, Object?>> _loadNormalDocMap(Recipe source) async {
    try {
      final preview = await _core().previewProfile(source, document: true);
      if (preview.document case final doc? when doc.isNotEmpty) {
        return await compute(parseYamlMapOrEmpty, doc);
      }
    } catch (_) {
      // Fall back to reading the source file on disk when preview fails.
    }
    final file = File(source.source);
    if (!await file.exists()) return const {};
    return compute(parseYamlMapOrEmpty, await file.readAsString());
  }

  Future<Map<String, Object?>> _buildCustomDocMap(SetupState setupState) async {
    final injected = await _resolveInjectedProviders(setupState);
    return {
      'proxies': appProxiesPayload(
        setupState.appProxies,
        dialers: setupState.proxyDialers,
        groups: setupState.proxyGroups,
      ),
      if (setupState.proxyGroups.isNotEmpty)
        'proxy-groups': [
          for (final group in setupState.proxyGroups) group.definition,
        ],
      'rules': [for (final rule in setupState.rules) rule.rawValue],
      if (injected.proxies.isNotEmpty) 'proxy-providers': injected.proxies,
      if (injected.rules.isNotEmpty) 'rule-providers': injected.rules,
    };
  }

  /// A custom profile's proxies, groups and rules, or nothing without a
  /// profile, as the trusted source of its recipe.
  Future<String> _writeSource(
    SetupState setupState,
    Map<String, Object?> doc,
  ) async {
    final path = await appPath.getProfileSourcePath(
      setupState.profileId?.toString() ?? emptySourceName,
    );
    final text = await encodeYamlTask(doc);
    final write = _sourceWrite.then((_) async {
      final file = File(path);
      if (await file.exists() && await file.readAsString() == text) {
        return;
      }
      await file.writeAsStringAtomically(text);
    });
    _sourceWrite = write.then((_) {}, onError: (_) {});
    await write;
    return path;
  }

  /// Only what the custom profile actually references is injected, so an
  /// app-level provider costs nothing in the profiles that never name it.
  Future<({Map<String, dynamic> proxies, Map<String, dynamic> rules})>
  _resolveInjectedProviders(SetupState setupState) async {
    final usedProxyProviders = <String>{
      for (final proxyGroup in setupState.proxyGroups) ...?proxyGroup.use,
    };
    final usedRuleProviders = <String>{
      for (final rule in setupState.rules) ...rule.ruleSets,
      if (setupState.profileType == ProfileType.custom)
        ...setupState.overrides.ruleSets,
    };
    if (usedProxyProviders.isEmpty && usedRuleProviders.isEmpty) {
      return (
        proxies: const <String, dynamic>{},
        rules: const <String, dynamic>{},
      );
    }
    final options = setupState.overrides.proxyProviders;
    final proxies = <String, dynamic>{};
    for (final entry in setupState.profileProviders.entries) {
      if (!usedProxyProviders.contains(entry.key)) {
        continue;
      }
      proxies[entry.key] = {
        'type': 'file',
        'path': await appPath.getProfilePath(entry.value.toString()),
        ...?options[entry.key]?.definition,
      };
    }
    final clashProvidersAction = _ref.read(
      clashProvidersActionProvider.notifier,
    );
    final ruleProviders = <String, dynamic>{};
    for (final provider in setupState.clashProviders) {
      if (!usedRuleProviders.contains(provider.label)) {
        continue;
      }
      final prepared = await clashProvidersAction.prepare(provider);
      ruleProviders[prepared.label] = prepared.definition(await prepared.path);
    }
    return (proxies: proxies, rules: ruleProviders);
  }
}
