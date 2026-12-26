import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/ios/core.dart';
import 'package:fl_clash/core/ios/vpn_bridge.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/icon.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class IosManager extends ConsumerStatefulWidget {
  final Widget child;

  const IosManager({super.key, required this.child});

  @override
  ConsumerState<IosManager> createState() => _IosManagerState();
}

class _IosManagerState extends ConsumerState<IosManager> {
  StreamSubscription<IosVpnStatus>? _statusSubscription;
  bool _reconciling = false;
  VpnOptions? _lastPromptedOptions;

  IosCore? get _core => ref.read(coreHandlerProvider).iosBackend;

  @override
  void initState() {
    super.initState();
    final core = _core;
    if (core == null) {
      return;
    }
    _statusSubscription = core.statusChanges.listen((status) {
      unawaited(_handleExternalStatus(core, status));
    });
    ref.listenManual(appVisibleProvider, (prev, next) {
      if (prev == true && !next) {
        unawaited(_releaseBackgroundMemory(core));
      } else if (prev == false && next) {
        unawaited(_reconcileVpnStatus(core));
      }
    });
    ref.listenManual(
      vpnOptionsProvider.select((state) => state.value?.effective),
      (prev, next) => _maybePromptVpnRestart(core, next),
    );
  }

  Future<void> _handleExternalStatus(IosCore core, IosVpnStatus status) async {
    if (!mounted || status.connecting) {
      return;
    }
    final isStart = ref.read(isStartProvider);
    if (!status.running && isStart && core.vpnRunning) {
      await core.logDiagnostic('external VPN stop detected');
      await core.syncExternalStatus(status);
      if (!mounted) {
        return;
      }
      await ref.read(setupActionProvider.notifier).setRunning(false);
    } else if (status.running && !isStart && status.extensionEndpoint != null) {
      await core.logDiagnostic('external VPN start detected');
      await core.syncExternalStatus(status);
      if (!mounted) {
        return;
      }
      await ref.read(setupActionProvider.notifier).setRunning(true);
    }
  }

  Future<void> _reconcileVpnStatus(IosCore core) async {
    if (_reconciling || !mounted) {
      return;
    }
    _reconciling = true;
    try {
      final status = await core.getVpnStatus();
      await _handleExternalStatus(core, status);
    } catch (error) {
      commonPrint.log(
        'iOS reconcile failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _releaseBackgroundMemory(IosCore core) async {
    PaintingBinding.instance.imageCache.clear();
    clearTargetIconCaches();
    await core.logDiagnostic('app backgrounded, releasing memory');
    try {
      await core.api.releaseMemory();
    } catch (error) {
      await core.logDiagnostic('releaseMemory failed: $error');
    }
  }

  void _maybePromptVpnRestart(IosCore core, VpnOptions? requested) {
    final running = core.runningVpnOptions;
    if (!mounted ||
        !core.vpnRunning ||
        running == null ||
        requested == null ||
        running == requested ||
        _lastPromptedOptions == requested) {
      return;
    }
    _lastPromptedOptions = requested;
    dialogs.showBanner(
      currentAppLocalizations.vpnConfigChangeDetected,
      level: BannerLevel.warning,
      onTap: () {
        if (!mounted) {
          return;
        }
        unawaited(_restartVpnWith(core, requested));
      },
    );
  }

  Future<void> _restartVpnWith(IosCore core, VpnOptions options) async {
    try {
      final excludedRoutes = ref
          .read(patchClashConfigProvider)
          .tun
          .routeExcludeAddress;
      final controllerSecret = ref.read(patchClashConfigProvider).secret;
      final hostCredential = ref.read(hostCredentialProvider);
      await core.stopVpn();
      await core.startVpn(
        options,
        excludedRoutes: excludedRoutes,
        hostCredential: hostCredential,
        controllerSecret: controllerSecret,
      );
      _lastPromptedOptions = null;
    } catch (error) {
      dialogs.showBanner(
        error.toString(),
        level: BannerLevel.error,
      );
    }
  }

  @override
  void dispose() {
    unawaited(_statusSubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
