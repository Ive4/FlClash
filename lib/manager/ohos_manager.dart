import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/ohos/core.dart';
import 'package:fl_clash/core/ohos/recovery.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/icon.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OhosManager extends ConsumerStatefulWidget {
  final Widget child;

  const OhosManager({super.key, required this.child});

  @override
  ConsumerState<OhosManager> createState() => _OhosManagerState();
}

class _OhosManagerState extends ConsumerState<OhosManager> {
  static const _transferInterval = Duration(seconds: 30);
  static const _reconcileInterval = Duration(seconds: 2);

  OhosCoreRecovery? _recovery;
  Timer? _transferTimer;
  Timer? _reconcileTimer;
  bool _reconciling = false;
  VpnOptions? _lastPromptedOptions;

  OhosCore? get _core => ref.read(coreHandlerProvider).ohosBackend;

  @override
  void initState() {
    super.initState();
    final core = _core;
    if (core == null) {
      return;
    }
    _recovery = OhosCoreRecovery(
      attempt: (_) => _attemptRecovery(core),
      log: (message) => unawaited(core.logDiagnostic(message)),
    );
    _transferTimer = Timer.periodic(_transferInterval, (_) {
      if (ref.read(isStartProvider)) {
        unawaited(core.updateTransfer());
      }
    });
    _reconcileTimer = Timer.periodic(_reconcileInterval, (_) {
      if (ref.read(appVisibleProvider)) {
        unawaited(_reconcileVpnStatus(core));
      }
    });
    ref.listenManual(coreStatusProvider, (prev, next) {
      if (next == CoreStatus.connected) {
        _recovery?.reset();
      } else if (prev == CoreStatus.connected &&
          next == CoreStatus.disconnected) {
        unawaited(_scheduleIfRecoverable(core));
      }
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

  Future<void> _scheduleIfRecoverable(OhosCore core) async {
    final setup = ref.read(setupActionProvider.notifier);
    if (!setup.wantsRunning) {
      return;
    }
    if (await core.canRecover()) {
      _recovery?.schedule();
    }
  }

  Future<bool> _attemptRecovery(OhosCore core) async {
    if (!mounted) {
      return false;
    }
    final setup = ref.read(setupActionProvider.notifier);
    if (!setup.wantsRunning || !await core.canRecover()) {
      return false;
    }
    await ref.read(coreActionProvider.notifier).restartCore();
    if (!mounted) {
      return false;
    }
    final options = await ref.read(vpnOptionsProvider.future);
    if (!core.vpnRunning && options.enable) {
      await core.startVpn(options);
    }
    return true;
  }

  Future<void> _reconcileVpnStatus(OhosCore core) async {
    if (_reconciling || !mounted) {
      return;
    }
    _reconciling = true;
    try {
      final isStart = ref.read(isStartProvider);
      if (!isStart || !core.vpnRunning) {
        return;
      }
      final running = await core.isVpnRunning();
      if (running || !mounted) {
        return;
      }
      if (await core.canRecover()) {
        _recovery?.schedule();
        return;
      }
      await core.logDiagnostic('foreground reconcile found vpn stopped');
      await ref.read(setupActionProvider.notifier).setRunning(false);
    } catch (error) {
      commonPrint.log(
        'OHOS reconcile failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _releaseBackgroundMemory(OhosCore core) async {
    PaintingBinding.instance.imageCache.clear();
    clearTargetIconCaches();
    await core.logDiagnostic('app backgrounded, releasing memory');
    try {
      await core.api.releaseMemory();
    } catch (error) {
      await core.logDiagnostic('releaseMemory failed: $error');
    }
  }

  void _maybePromptVpnRestart(OhosCore core, VpnOptions? requested) {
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

  Future<void> _restartVpnWith(OhosCore core, VpnOptions options) async {
    try {
      await core.stopVpn();
      await core.startVpn(options);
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
    _transferTimer?.cancel();
    _reconcileTimer?.cancel();
    _recovery?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
