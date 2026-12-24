part of '../state.dart';

@riverpod
TrayExtras trayExtras(Ref ref) {
  final profiles = ref.watch(profilesProvider);
  final currentProfileId = ref.watch(currentProfileIdProvider);
  final appProxy = ref.watch(appProxySettingProvider);
  final allowLan = ref.watch(
    patchClashConfigProvider.select((state) => state.allowLan),
  );
  final appProxyRuleCount = appProxy
      .effectiveRulesFor(
        profileId: currentProfileId,
        isAndroid: system.isAndroid,
      )
      .where((rule) => rule.enabled)
      .length;
  return TrayExtras(
    profiles: [
      for (final profile in profiles)
        TrayProfileSummary(
          id: profile.id,
          label: profile.realLabel,
          isRemote: profile.type == ProfileType.url,
        ),
    ],
    currentProfileId: currentProfileId,
    appProxyMode: appProxy.mode,
    appProxyRuleCount: appProxyRuleCount,
    allowLan: allowLan,
  );
}
