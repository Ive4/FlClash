import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';

part 'generated/tailnet_shim.g.dart';

@Riverpod(keepAlive: true)
TailscaleShimInstaller? tailscaleShimInstaller(Ref ref) =>
    tailscaleShimInstallerForPlatform();

@Riverpod(keepAlive: true)
class TailscaleShimState extends _$TailscaleShimState {
  Future<void>? _refreshing;

  @override
  Future<TailscaleShimCheck> build() async {
    final installer = ref.watch(tailscaleShimInstallerProvider);
    if (installer == null) {
      return const TailscaleShimCheck.notInstalled();
    }
    return installer.check();
  }

  Future<void> refresh() {
    if (state.isLoading) {
      return future.then((_) {}, onError: (_) {});
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    final installer = ref.read(tailscaleShimInstallerProvider);
    if (installer == null) {
      if (ref.mounted) {
        state = const AsyncData(TailscaleShimCheck.notInstalled());
      }
      return;
    }
    final next = await AsyncValue.guard(installer.check);
    if (ref.mounted) {
      state = next;
    }
  }

  Future<TailscaleShimCheck> install() async {
    if (ref.read(isDeveloperBuildProvider)) {
      throw MessageException(currentAppLocalizations.tailscaleCliShimDevNote);
    }
    final installer = ref.read(tailscaleShimInstallerProvider);
    if (installer == null) {
      return const TailscaleShimCheck.notInstalled();
    }
    final result = await installer.install(
      appSupportDir: await appPath.homeDirPath,
    );
    if (ref.mounted) {
      state = AsyncData(result);
    }
    return result;
  }

  Future<TailscaleShimCheck> uninstall() async {
    if (ref.read(isDeveloperBuildProvider)) {
      throw MessageException(currentAppLocalizations.tailscaleCliShimDevNote);
    }
    final installer = ref.read(tailscaleShimInstallerProvider);
    if (installer == null) {
      return const TailscaleShimCheck.notInstalled();
    }
    final result = await installer.uninstall(
      appSupportDir: await appPath.homeDirPath,
    );
    if (ref.mounted) {
      state = AsyncData(result);
    }
    return result;
  }
}
