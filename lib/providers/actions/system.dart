part of '../action.dart';

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  SystemExitCoordinator? _exitCoordinator;
  int _windowReleaseGeneration = 0;
  Timer? _memoryReclaimTimer;

  @override
  void build() {
    ref.onDispose(_cancelMemoryReclaimTimer);
  }

  void _cancelMemoryReclaimTimer() {
    _memoryReclaimTimer?.cancel();
    _memoryReclaimTimer = null;
  }

  Future<List<Package>> getPackages() async {
    final packages = await app?.getPackages() ?? [];
    if (!listEquals(packages, ref.read(packagesProvider))) {
      ref.read(packagesProvider.notifier).value = packages;
    }
    return ref.read(packagesProvider);
  }

  Future<List<String>> getChinaPackageNames() async {
    return await app?.getChinaPackageNames() ?? [];
  }

  Future<bool> isInstalledAppsPermissionGranted() async {
    return await app?.isInstalledAppsPermissionGranted() ?? true;
  }

  Future<bool> requestInstalledAppsPermission() async {
    return await app?.requestInstalledAppsPermission() ?? false;
  }

  Future<bool> requestLocalNetworkPermission() async {
    return await app?.requestLocalNetworkPermission() ?? true;
  }

  Future<bool?> openAppSettings() async {
    return app?.openAppSettings();
  }

  Future<bool?> openCertificateSettings({bool userCredentials = false}) async {
    return app?.openCertificateSettings(userCredentials: userCredentials);
  }

  Future<void> handleExit([bool needSave = true]) {
    _cancelMemoryReclaimTimer();
    ref.read(runClockProvider.notifier).endFeedForExit();
    final coordinator = _exitCoordinator ??= SystemExitCoordinator(
      watchdogDuration: exitWatchdogDuration,
      // sing-box's FatalStopTimeout, which bounds its whole close, the system
      // proxy reset included.
      restoreDeadline: const Duration(seconds: 10),
      restoreSystemProxy: restoreSystemProxy,
      closeWindow: closeWindow,
      closeCore: closeCore,
      exitApplication: exitApplication,
    );
    return coordinator.exit(cleanup: () => cleanupExitResources(needSave));
  }

  @protected
  Duration get exitWatchdogDuration => const Duration(seconds: 3);

  @protected
  Future<void> cleanupExitResources(bool needSave) async {
    final saveOperation = needSave ? _savePreferencesSafely() : null;
    final tray = trayPort;
    if (tray != null) {
      await tray.shutdown().onError<Object>((error, stackTrace) {
        commonPrint.log(
          'Tray shutdown failed: ${compactError(error)}',
          logLevel: LogLevel.error,
        );
      });
    }
    await Future.wait([?saveOperation, bootGuard.markClosed()]);
  }

  @protected
  Future<void> restoreSystemProxy() async {
    await systemProxyQueue?.close();
  }

  Future<void> _savePreferencesSafely() async {
    try {
      await savePreferences();
    } catch (error) {
      commonPrint.log(
        'Preferences save failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  @protected
  Future<void> savePreferences() async {
    final port = windowPort;
    if (port != null && !ref.read(windowReleasedProvider)) {
      try {
        final current = ref.read(windowSettingProvider);
        final geometry = await port.captureNormalGeometry(current);
        if (geometry != null) {
          ref.read(windowSettingProvider.notifier).value = geometry;
        }
      } catch (error) {
        commonPrint.log(
          'Window geometry capture failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
    await preferences.saveConfig(ref.read(configProvider));
  }

  @protected
  Future<void> closeWindow() async {
    await windowPort?.close();
  }

  @protected
  Future<void> closeCore() async {
    await ref.read(usageActionProvider.notifier).collectLast();
    await _core.close();
    commonPrint.log('exit');
  }

  @protected
  Future<void> exitApplication() async {
    await system.exit();
    windowPort?.forceExit();
  }

  void restoreWindow() {
    _windowReleaseGeneration++;
    _cancelMemoryReclaimTimer();
    final wasReleased = ref.read(windowReleasedProvider);
    if (wasReleased) {
      ref.read(windowReleasedProvider.notifier).value = false;
    }
    unawaited(windowPort?.restoreSurface());
    if (wasReleased) {
      SchedulerBinding.instance.scheduleForcedFrame();
    }
  }

  Future<void> releaseWindowMemory() async {
    final generation = ++_windowReleaseGeneration;
    _cancelMemoryReclaimTimer();
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(windowReleasedProvider.notifier).value = true;
    await _flushUnmountFrame(generation);
    if (!_isWindowReleaseActive(generation)) {
      return;
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await windowPort?.releaseSurface();
    if (!_isWindowReleaseActive(generation)) {
      return;
    }
    if (ref.read(coreStatusProvider) == CoreStatus.connected) {
      unawaited(_core.api.releaseMemory().catchError((Object _) {}));
    }
    await desktopMemoryReclaimer.releaseUnusedMemory();
    _memoryReclaimTimer = Timer(const Duration(milliseconds: 500), () {
      _memoryReclaimTimer = null;
      if (_isWindowReleaseActive(generation)) {
        unawaited(
          Future<void>.value(desktopMemoryReclaimer.releaseUnusedMemory()),
        );
      }
    });
  }

  bool _isWindowReleaseActive(int generation) =>
      ref.mounted &&
      generation == _windowReleaseGeneration &&
      ref.read(windowReleasedProvider);

  Future<void> _flushUnmountFrame(int generation) async {
    final frameDone = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!frameDone.isCompleted) {
        frameDone.complete();
      }
    });
    SchedulerBinding.instance.scheduleForcedFrame();
    await frameDone.future.timeout(
      const Duration(milliseconds: 80),
      onTimeout: () {},
    );
    if (!frameDone.isCompleted &&
        _isWindowReleaseActive(generation) &&
        SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      WidgetsBinding.instance.handleBeginFrame(null);
      WidgetsBinding.instance.handleDrawFrame();
    }
  }

  Future<void> handleClose([bool exit = true]) async {
    if (ref.read(appSettingProvider).minimizeOnExit || !exit) {
      if (system.isDesktop) {
        await _savePreferencesSafely();
      }
      await app?.moveTaskToBack();
      await windowPort?.hide();
      if (system.isDesktop &&
          ref.read(appSettingProvider).releaseMemoryOnClose) {
        await releaseWindowMemory();
      }
    } else {
      await handleExit();
    }
  }

  Future<void> updateVisible() async {
    await windowPort?.toggle();
  }

  void updateTun() {
    ref
        .read(setupActionProvider.notifier)
        .setTun(!ref.read(patchClashConfigProvider).tun.enable);
  }

  void updateSystemProxy() {
    ref
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: !state.systemProxy));
  }

  void updateAllowLan() {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(allowLan: !state.allowLan));
  }

  Future<void> closeAllConnections() async {
    try {
      await _core.api.closeConnections();
    } catch (error) {
      commonPrint.log(
        'Close connections failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> restartCore() async {
    try {
      await ref.read(coreActionProvider.notifier).restartCore();
    } catch (error) {
      commonPrint.log(
        'Core restart failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  void selectProfile(int id) {
    if (ref.read(currentProfileIdProvider) != id) {
      ref.read(currentProfileIdProvider.notifier).value = id;
    }
  }

  Future<void> updateProfileById(int id) async {
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null) {
      return;
    }
    try {
      await ref.read(profilesActionProvider.notifier).updateProfile(profile);
    } catch (error) {
      commonPrint.log(
        'Profile update failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> updateAllProfiles() async {
    try {
      await ref.read(profilesActionProvider.notifier).updateProfiles();
    } catch (error) {
      commonPrint.log(
        'Profiles update failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> setAppProxyMode(AppProxyMode mode) async {
    final current = ref.read(appProxySettingProvider);
    if (current.mode == mode) {
      return;
    }
    try {
      await ref
          .read(appProxyActionProvider.notifier)
          .save(current.copyWith(mode: mode));
    } catch (error) {
      commonPrint.log(
        'App proxy mode update failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> copyProxyEnv() async {
    final port = ref.read(
      patchClashConfigProvider.select((state) => state.mixedPort),
    );
    await Clipboard.setData(
      ClipboardData(text: proxyEnvCommand(port, isWindows: system.isWindows)),
    );
  }

  void updateAutoLaunch() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(autoLaunch: !state.autoLaunch));
  }

  /// Logs a tray the platform refuses rather than throwing, as the first
  /// show at startup has no caller to report to.
  Future<void> updateTray() async {
    try {
      await trayPort?.update(
        trayState: ref.read(trayStateProvider),
        traffic: ref.read(
          trafficsProvider.select(
            (state) => state.list.safeLast(const Traffic()),
          ),
        ),
        read: globalState.container.read,
      );
    } catch (error) {
      commonPrint.log(
        'Tray operation failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
    }
  }

  Future<void> updateLocalIp() async {
    await Future.delayed(commonDuration);
    ref.read(localIpProvider.notifier).value = await getLocalIpAddress();
  }
}
