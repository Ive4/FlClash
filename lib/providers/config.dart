import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/config.g.dart';

@riverpod
class AppSetting extends _$AppSetting with AutoDisposeNotifierMixin {
  @override
  AppSettingProps build() {
    return const AppSettingProps();
  }
}

@Riverpod(keepAlive: true)
class WindowSetting extends _$WindowSetting with AutoDisposeNotifierMixin {
  @override
  WindowProps build() {
    return const WindowProps();
  }
}

@riverpod
class VpnSetting extends _$VpnSetting with AutoDisposeNotifierMixin {
  @override
  VpnProps build() {
    return const VpnProps();
  }
}

@riverpod
class NetworkSetting extends _$NetworkSetting with AutoDisposeNotifierMixin {
  @override
  NetworkProps build() {
    return const NetworkProps();
  }
}

@riverpod
class TailscalesSetting extends _$TailscalesSetting
    with AutoDisposeNotifierMixin {
  @override
  List<Tailscale> build() {
    return const [defaultTailscale];
  }

  void addAccount(Tailscale account) {
    if (state.any((item) => item.id == account.id)) {
      throw ArgumentError.value(account.id, 'id', 'Duplicate account id');
    }
    state = [...state, account];
  }

  void updateAccount(String id, Tailscale Function(Tailscale current) builder) {
    final index = state.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final current = state[index];
    final next = builder(current);
    if (next == current) return;
    if (next.id != id && state.any((item) => item.id == next.id)) {
      throw ArgumentError.value(next.id, 'id', 'Duplicate account id');
    }
    state = [
      for (final (i, item) in state.indexed)
        if (i == index) next else item,
    ];
  }

  void removeAccount(String id) {
    final next = [
      for (final item in state)
        if (item.id != id) item,
    ];
    if (next.length == state.length) return;
    state = next;
  }

  void ensurePrimary() {
    if (state.isNotEmpty) return;
    state = const [defaultTailscale];
  }

  void upsertPrimary(Tailscale account) {
    final current = state;
    final defaultIndex = current.indexWhere(
      (item) => item.id == defaultTailscaleAccountId,
    );
    if (defaultIndex >= 0) {
      state = [
        for (final (i, item) in current.indexed)
          if (i == defaultIndex) account else item,
      ];
      return;
    }
    if (current.isNotEmpty) {
      state = [account, ...current.skip(1)];
      return;
    }
    state = [account];
  }
}

@riverpod
class TailscaleSetting extends _$TailscaleSetting
    with AutoDisposeNotifierMixin {
  @override
  Tailscale build() {
    return ref.watch(tailscalesSettingProvider.select(primaryTailscaleOf));
  }

  @override
  set value(Tailscale value) {
    ref.read(tailscalesSettingProvider.notifier).upsertPrimary(value);
  }
}

@riverpod
class AppProxySetting extends _$AppProxySetting with AutoDisposeNotifierMixin {
  @override
  AppProxyProps build() {
    return const AppProxyProps();
  }
}

@riverpod
class ThemeSetting extends _$ThemeSetting with AutoDisposeNotifierMixin {
  @override
  ThemeProps build() {
    return const ThemeProps();
  }
}

@riverpod
class CurrentProfileId extends _$CurrentProfileId
    with AutoDisposeNotifierMixin {
  @override
  int? build() {
    return null;
  }
}

@riverpod
class DavSetting extends _$DavSetting with AutoDisposeNotifierMixin {
  @override
  DAVProps? build() {
    return null;
  }
}

@riverpod
class HotKeyActions extends _$HotKeyActions with AutoDisposeNotifierMixin {
  @override
  List<HotKeyAction> build() {
    return [];
  }
}

@riverpod
class ProxiesStyleSetting extends _$ProxiesStyleSetting
    with AutoDisposeNotifierMixin {
  @override
  ProxiesStyleProps build() {
    return const ProxiesStyleProps();
  }
}

@Riverpod(name: 'patchClashConfigProvider')
class _PatchClashConfig extends _$PatchClashConfig
    with AutoDisposeNotifierMixin {
  @override
  PatchClashConfig build() {
    return const PatchClashConfig();
  }

  @override
  set value(PatchClashConfig value) {
    if (isUsableMixedPort(value.mixedPort)) {
      state = value;
      return;
    }
    commonPrint.log(
      'mixed-port ${value.mixedPort} refused, kept ${state.mixedPort}',
      logLevel: LogLevel.warning,
    );
    state = value.copyWith(mixedPort: state.mixedPort);
  }
}

@riverpod
class ExcludeSSIDs extends _$ExcludeSSIDs with AutoDisposeNotifierMixin {
  @override
  List<String> build() {
    return [];
  }
}

@Riverpod(name: 'configProvider')
Config _config(Ref ref) {
  final appSettingProps = ref.watch(appSettingProvider);
  final windowProps = ref.watch(windowSettingProvider);
  final vpnProps = ref.watch(vpnSettingProvider);
  final networkProps = ref.watch(networkSettingProvider);
  final themeProps = ref.watch(themeSettingProvider);
  final currentProfileId = ref.watch(currentProfileIdProvider);
  final davProps = ref.watch(davSettingProvider);
  final hotKeyActions = ref.watch(hotKeyActionsProvider);
  final proxiesStyleProps = ref.watch(proxiesStyleSettingProvider);
  final patchClashConfig = ref.watch(patchClashConfigProvider);
  final excludeSSIDs = ref.watch(excludeSSIDsProvider);
  final tailscales = ref.watch(tailscalesSettingProvider);
  final tailscale = primaryTailscaleOf(tailscales);
  final appProxyProps = ref.watch(appProxySettingProvider);
  return Config(
    appSettingProps: appSettingProps,
    windowProps: windowProps,
    vpnProps: vpnProps,
    networkProps: networkProps,
    themeProps: themeProps,
    currentProfileId: currentProfileId,
    davProps: davProps,
    hotKeyActions: hotKeyActions,
    proxiesStyleProps: proxiesStyleProps,
    patchClashConfig: patchClashConfig,
    excludeSSIDs: excludeSSIDs,
    tailscale: tailscale,
    tailscales: tailscales,
    appProxyProps: appProxyProps,
  );
}

void writeConfig(Ref ref, Config config) {
  final tailscales = config.resolvedTailscales;
  ref.read(appSettingProvider.notifier).value = config.appSettingProps;
  ref.read(windowSettingProvider.notifier).value = config.windowProps;
  ref.read(vpnSettingProvider.notifier).value = config.vpnProps;
  ref.read(networkSettingProvider.notifier).value = config.networkProps;
  ref.read(themeSettingProvider.notifier).value = config.themeProps;
  ref.read(currentProfileIdProvider.notifier).value = config.currentProfileId;
  ref.read(davSettingProvider.notifier).value = config.davProps;
  ref.read(hotKeyActionsProvider.notifier).value = config.hotKeyActions;
  ref.read(proxiesStyleSettingProvider.notifier).value =
      config.proxiesStyleProps;
  ref.read(patchClashConfigProvider.notifier).value = config.patchClashConfig
      .ensureControllerSecret();
  ref.read(excludeSSIDsProvider.notifier).value = config.excludeSSIDs;
  ref.read(tailscalesSettingProvider.notifier).value = tailscales;
  ref.read(appProxySettingProvider.notifier).value = config.appProxyProps;
}

List<Override> buildConfigOverrides(Config config) {
  final tailscales = config.resolvedTailscales;
  return [
    appSettingProvider.overrideWithBuild((_, _) => config.appSettingProps),
    windowSettingProvider.overrideWithBuild((_, _) => config.windowProps),
    vpnSettingProvider.overrideWithBuild((_, _) => config.vpnProps),
    networkSettingProvider.overrideWithBuild((_, _) => config.networkProps),
    themeSettingProvider.overrideWithBuild((_, _) => config.themeProps),
    currentProfileIdProvider.overrideWithBuild(
      (_, _) => config.currentProfileId,
    ),
    davSettingProvider.overrideWithBuild((_, _) => config.davProps),
    hotKeyActionsProvider.overrideWithBuild((_, _) => config.hotKeyActions),
    proxiesStyleSettingProvider.overrideWithBuild(
      (_, _) => config.proxiesStyleProps,
    ),
    patchClashConfigProvider.overrideWithBuild(
      (_, _) => config.patchClashConfig,
    ),
    excludeSSIDsProvider.overrideWithBuild((_, _) => config.excludeSSIDs),
    tailscalesSettingProvider.overrideWithBuild((_, _) => tailscales),
    tailscaleSettingProvider.overrideWithBuild(
      (_, _) => primaryTailscaleOf(tailscales),
    ),
    appProxySettingProvider.overrideWithBuild((_, _) => config.appProxyProps),
  ];
}
