import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/common/memory_reclaim.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/tray.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/manager/locale_manager.dart';
import 'package:fl_clash/manager/tray_manager.dart';
import 'package:fl_clash/manager/window_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native/tray.dart';
import 'package:native/window.dart' show WindowListener;

import '../helpers/fake_desktop_window.dart';
import '../helpers/fake_tray_host.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

final _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _EmptyIconSets extends IconSets {
  @override
  Stream<List<IconSet>> build() => const Stream.empty();
}

class _NoExitSystemAction extends SystemAction {
  @override
  Duration get exitWatchdogDuration => const Duration(hours: 1);
  @override
  Future<void> restoreSystemProxy() async {}
  @override
  Future<void> closeWindow() async {}
  @override
  Future<void> closeCore() async {}
  @override
  Future<void> exitApplication() async {}
}

class _RecordingReclaimer implements DesktopMemoryReclaimer {
  final List<String> events;
  int shrinkCount = 0;
  int restoreCount = 0;
  int releaseCount = 0;

  _RecordingReclaimer(this.events);

  @override
  void shrinkWindowSurface() {
    shrinkCount++;
    events.add('shrink');
  }

  @override
  void restoreWindowSurface() {
    restoreCount++;
    events.add('restore');
  }

  @override
  void releaseUnusedMemory() {
    releaseCount++;
    events.add('reclaim');
  }
}

class _TrackingWindowPort implements WindowPort {
  final List<String> events;
  Rect bounds = const Rect.fromLTWH(120, 80, 1100, 720);
  int hides = 0;
  int shows = 0;
  int releases = 0;
  int restores = 0;
  int captures = 0;
  final List<bool> blurEnabled = [];

  _TrackingWindowPort(this.events);

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async {
    captures++;
    events.add('capture');
    return current.copyWith(
      width: bounds.width,
      height: bounds.height,
      left: bounds.left,
      top: bounds.top,
    );
  }

  @override
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  }) async {
    blurEnabled.add(enabled);
    return enabled ? 0.5 : null;
  }

  @override
  Future<void> show() async {
    shows++;
    events.add('show');
  }

  @override
  Future<void> hide() async {
    hides++;
    events.add('hide');
  }

  @override
  Future<void> toggle() async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> releaseSurface() async {
    releases++;
    events.add('releaseSurface');
  }

  @override
  Future<void> restoreSurface() async {
    restores++;
    events.add('restoreSurface');
  }

  @override
  void forceExit() {}
}

Map<String, Object?> _snapshotItem(TrayItem item) => {
  'id': item.id,
  'kind': item.kind,
  'label': item.label,
  'detail': item.detail,
  'enabled': item.enabled,
  'checked': item.checked,
  'items': [for (final child in item.items) _snapshotItem(child)],
};

Map<String, Object?> _snapshotContent(TrayContent content) => {
  'toolTip': content.toolTip,
  'image': {
    'path': content.image.path,
    'pngs': [for (final bytes in content.image.pngs) bytes.toList()],
    'template': content.image.template,
    'size': content.image.size,
    'placement': content.image.placement,
  },
  'menu': [for (final item in content.menu) _snapshotItem(item)],
};

TrayItem? _findItem(List<TrayItem> items, String label) {
  for (final item in items) {
    if (item.label == label) {
      return item;
    }
    final nested = _findItem(item.items, label);
    if (nested != null) {
      return nested;
    }
  }
  return null;
}

Group _largeGroup() => Group(
  name: 'Proxy',
  type: GroupType.Selector,
  hidden: false,
  now: 'Node 104',
  all: [for (var i = 0; i < 105; i++) Proxy(name: 'Node $i', type: 'Direct')],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> events;
  late _RecordingReclaimer reclaimer;
  late DesktopMemoryReclaimer previousReclaimer;
  late _TrackingWindowPort port;
  late FakeTrayHost trayHost;
  late ProviderContainer container;
  var iconFetches = 0;

  setUpAll(() => loadAppLocalizations(const Locale('en')));
  setUp(() async {
    await mockPreferences();
    events = [];
    reclaimer = _RecordingReclaimer(events);
    previousReclaimer = desktopMemoryReclaimer;
    desktopMemoryReclaimer = reclaimer;
    port = _TrackingWindowPort(events);
    windowPort = port;
    trayHost = FakeTrayHost();
    FakeDesktopWindow().install();
    iconFetches = 0;
    readRemoteIcon = (_) {
      iconFetches++;
      return Stream.value(Uint8List.fromList(_transparentPng));
    };
    loadAppLocalizations(const Locale('en'));
  });

  tearDown(() {
    readRemoteIcon = null;
    desktopMemoryReclaimer = previousReclaimer;
    windowPort = null;
    trayPort = null;
    debugDefaultTargetPlatformOverride = null;
    loadAppLocalizations(const Locale('en'));
  });

  Future<WindowListener> pumpApp(
    WidgetTester tester, {
    bool sidebarBlur = true,
    bool releaseMemoryOnClose = true,
    AppTray? tray,
  }) async {
    Tray.instance.resetForTesting(trayHost);
    setTestView(tester, const Size(1200, 800));
    trayPort = tray;
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        iconSetsProvider.overrideWith(_EmptyIconSets.new),
        systemActionProvider.overrideWith(_NoExitSystemAction.new),
        viewSizeProvider.overrideWithBuild((_, _) => const Size(1200, 800)),
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              NavigationItem(
                glyph: AppGlyphs.dashboard,
                label: PageLabel.dashboard,
                builder: (_) => const Text('dashboard-body'),
              ),
              NavigationItem(
                glyph: AppGlyphs.proxies,
                label: PageLabel.proxies,
                builder: (_) => const Text('proxies-body'),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(themeSettingProvider.notifier)
        .update((s) => s.copyWith(sidebarBlur: sidebarBlur));
    container
        .read(appSettingProvider.notifier)
        .update(
          (s) => s.copyWith(
            minimizeOnExit: true,
            releaseMemoryOnClose: releaseMemoryOnClose,
          ),
        );
    container.read(runTimeProvider.notifier).value = 1000;
    container.read(groupsProvider.notifier).value = [_largeGroup()];
    container
        .read(delayDataSourceProvider.notifier)
        .setDelay(
          const Delay(name: 'Node 104', url: defaultTestUrl, value: 42),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            final locale = ref.watch(
              appSettingProvider.select((state) => state.locale),
            );
            return HostApp(
              navigatorKey: globalState.navigatorKey,
              locale: getLocaleForString(locale) ?? const Locale('en'),
              builder: (context, child) => wrapAppScopes(
                context,
                LocaleManager(
                  child: WindowManager(
                    child: TrayManager(
                      child: AppStateManager(
                        child: WindowHeaderContainer(child: child!),
                      ),
                    ),
                  ),
                ),
              ),
              home: const HomePage(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (tray != null) {
      await container.read(systemActionProvider.notifier).updateTray();
      await tester.pump();
    }
    return tester.state(find.byType(WindowManager)) as WindowListener;
  }

  Future<void> closeAndPump(WidgetTester tester) async {
    final closing = container.read(systemActionProvider.notifier).handleClose();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await closing;
    await tester.pumpAndSettle();
  }

  Future<Map<String, Object?>> captureTray(
    WidgetTester tester,
    AppTray tray,
  ) async {
    Tray.instance.resetForTesting(trayHost);
    trayHost.clear();
    await tray.update(
      trayState: container.read(trayStateProvider),
      traffic: const Traffic(),
      read: container.read,
    );
    await tester.pump();
    return _snapshotContent(trayHost.lastShown!);
  }

  testWidgets('close releases UI, caches, blur, surface and guards updates', (
    tester,
  ) async {
    final listener = await pumpApp(tester);
    await tester.runAsync(() async {
      final loaded = Completer<void>();
      MemoryImage(Uint8List.fromList(_transparentPng))
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (_, _) {
                if (!loaded.isCompleted) {
                  loaded.complete();
                }
              },
              onError: (e, st) {
                if (!loaded.isCompleted) {
                  loaded.completeError(e, st);
                }
              },
            ),
          );
      await loaded.future;
    });
    const iconUrl = 'https://example.com/group.png';
    await tester.runAsync(() => precacheTargetIcons([iconUrl]));
    expect(iconFetches, 1);
    expect(find.text('dashboard-body'), findsOneWidget);
    expect(find.byType(WindowHeader), findsOneWidget);
    expect(container.read(windowBlurRequestProvider).enabled, isTrue);
    expect(PaintingBinding.instance.imageCache.currentSize, greaterThan(0));

    globalState.navigatorKey.currentState!.push(
      HostPageRoute<void>(builder: (_) => const Text('pushed-route')),
    );
    await tester.pumpAndSettle();
    expect(find.text('pushed-route'), findsOneWidget);

    events.clear();
    await closeAndPump(tester);

    expect(
      events,
      containsAllInOrder(['capture', 'hide', 'releaseSurface', 'reclaim']),
    );
    expect(container.read(windowReleasedProvider), isTrue);
    expect(find.text('pushed-route'), findsNothing);
    expect(find.text('dashboard-body'), findsNothing);
    expect(find.byType(WindowHeader), findsNothing);
    expect(container.read(windowBlurRequestProvider).enabled, isFalse);
    expect(port.blurEnabled.last, isFalse);
    expect(PaintingBinding.instance.imageCache.currentSize, 0);
    expect(PaintingBinding.instance.imageCache.liveImageCount, 0);

    await tester.runAsync(() => precacheTargetIcons([iconUrl]));
    expect(iconFetches, 2);

    container.read(themeActionProvider.notifier).updateViewSize(Size.zero);
    await tester.pump();
    expect(container.read(viewSizeProvider), const Size(1200, 800));

    final saved = container.read(windowSettingProvider);
    expect(saved.width, 1100);
    expect(saved.height, 720);
    expect(saved.left, 120);
    expect(saved.top, 80);
    port.bounds = const Rect.fromLTWH(5, 6, 30, 40);
    listener.onWindowGeometryChanged();
    await tester.pump(const Duration(milliseconds: 200));
    expect(container.read(windowSettingProvider), saved);

    await tester.pump(const Duration(milliseconds: 500));
    expect(reclaimer.releaseCount, 2);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('close with releaseMemoryOnClose false hides without releasing', (
    tester,
  ) async {
    await pumpApp(tester, releaseMemoryOnClose: false);
    await closeAndPump(tester);
    expect(port.hides, 1);
    expect(container.read(windowReleasedProvider), isFalse);
    expect(port.releases, 0);
    expect(reclaimer.releaseCount, 0);
    expect(find.text('dashboard-body'), findsOneWidget);
    expect(find.byType(WindowHeader), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });
  testWidgets('handleExit while released preserves saved geometry', (
    tester,
  ) async {
    await pumpApp(tester);
    await closeAndPump(tester);
    final saved = container.read(windowSettingProvider);
    port.bounds = const Rect.fromLTWH(9, 9, 100, 100);
    await container.read(systemActionProvider.notifier).handleExit();
    await tester.pump();
    expect(container.read(windowSettingProvider), saved);
    final stored = Config.fromJson((await preferences.getConfigMap())!);
    expect(stored.windowProps, saved);
    await tester.pump(const Duration(seconds: 2));
  });
  for (final (name, isMacOS, isWindows, targetPlatform) in [
    ('windows', false, true, TargetPlatform.windows),
    ('macOS', true, false, TargetPlatform.macOS),
  ]) {
    testWidgets(
      'tray menu stays structurally identical across release on $name',
      (tester) async {
        debugDefaultTargetPlatformOverride = targetPlatform;
        try {
          final tray = AppTray.forPlatform(
            isMacOS: isMacOS,
            isWindows: isWindows,
          );
          await pumpApp(tester, tray: tray);
          final p = Profile.normal(label: 'Work', url: 'https://sub.test/a');
          container.read(profilesProvider.notifier).put(p);
          container.read(currentProfileIdProvider.notifier).value = p.id;
          container.read(appProxySettingProvider.notifier).value =
              const AppProxyProps(mode: AppProxyMode.whitelist);
          container
              .read(patchClashConfigProvider.notifier)
              .update((s) => s.copyWith(allowLan: true));
          await tester.pump();
          final before = await captureTray(tester, tray);
          final (m, l) = (trayHost.lastShown!.menu, currentAppLocalizations);
          for (final k in [l.profiles, l.appProxy, l.allowLan]) {
            expect(_findItem(m, k), isNotNull);
          }
          await closeAndPump(tester);
          expect(container.read(windowReleasedProvider), isTrue);
          expect(find.text('dashboard-body'), findsNothing);
          expect(find.byType(WindowHeader), findsNothing);
          expect(await captureTray(tester, tray), before);
          container.read(systemActionProvider.notifier).restoreWindow();
          await tester.pumpAndSettle();
          expect(find.text('dashboard-body'), findsOneWidget);
          expect(find.byType(WindowHeader), findsOneWidget);
          expect(await captureTray(tester, tray), before);
          await tester.pump(const Duration(seconds: 2));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
  testWidgets('tray actions work while released and reopen flows restore UI', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final tray = AppTray.forPlatform(isMacOS: false, isWindows: true);
      await pumpApp(tester, tray: tray);
      await closeAndPump(tester);
      await tester.pump(const Duration(milliseconds: 500));
      final initialTun = container.read(patchClashConfigProvider).tun.enable;
      final initialProxy = container.read(networkSettingProvider).systemProxy;
      final initialAuto = container.read(appSettingProvider).autoLaunch;
      void selectLabel(String label) {
        final item = _findItem(trayHost.lastShown!.menu, label)!;
        trayHost.emit(TraySignalKind.itemSelected, item.id);
      }

      selectLabel(Mode.global.label);
      await tester.pumpAndSettle();
      selectLabel(currentAppLocalizations.tun);
      await tester.pumpAndSettle();
      selectLabel(currentAppLocalizations.systemProxy);
      await tester.pumpAndSettle();
      selectLabel(currentAppLocalizations.autoLaunch);
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).mode, Mode.global);
      expect(container.read(patchClashConfigProvider).tun.enable, !initialTun);
      expect(container.read(networkSettingProvider).systemProxy, !initialProxy);
      expect(container.read(appSettingProvider).autoLaunch, !initialAuto);
      expect(container.read(windowReleasedProvider), isTrue);
      final englishShowLabel = currentAppLocalizations.show;
      container
          .read(appSettingProvider.notifier)
          .update((s) => s.copyWith(locale: 'zh_CN'));
      await tester.pumpAndSettle();
      expect(container.read(windowReleasedProvider), isTrue);
      expect(currentAppLocalizations.show, isNot(englishShowLabel));
      expect(
        _findItem(trayHost.lastShown!.menu, currentAppLocalizations.show),
        isNotNull,
      );
      final restoresBeforeShow = port.restores;
      selectLabel(currentAppLocalizations.show);
      await tester.pumpAndSettle();
      expect(container.read(windowReleasedProvider), isFalse);
      expect(port.restores, restoresBeforeShow + 1);
      expect(find.text('dashboard-body'), findsOneWidget);
      expect(find.byType(WindowHeader), findsOneWidget);
      expect(container.read(windowBlurRequestProvider).enabled, isTrue);
      await closeAndPump(tester);
      final restoresBeforeActivate = port.restores;
      trayHost.emit(TraySignalKind.iconActivated);
      await tester.pumpAndSettle();
      expect(container.read(windowReleasedProvider), isFalse);
      expect(port.restores, restoresBeforeActivate + 1);
      expect(find.text('dashboard-body'), findsOneWidget);
      expect(find.byType(WindowHeader), findsOneWidget);
      expect(container.read(windowBlurRequestProvider).enabled, isTrue);
      await tester.pump(const Duration(seconds: 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets('macOS view all in app restores window and opens proxies page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final tray = AppTray.forPlatform(isMacOS: true, isWindows: false);
      await pumpApp(tester, tray: tray);
      await closeAndPump(tester);
      final restoresBefore = port.restores;
      final viewAll = _findItem(
        trayHost.lastShown!.menu,
        currentAppLocalizations.viewAllInApp(105),
      )!;
      trayHost.emit(TraySignalKind.itemSelected, viewAll.id);
      await tester.pumpAndSettle();
      expect(container.read(windowReleasedProvider), isFalse);
      expect(port.restores, restoresBefore + 1);
      expect(find.byType(WindowHeader), findsOneWidget);
      expect(container.read(windowBlurRequestProvider).enabled, isTrue);
      expect(container.read(currentPageLabelProvider), PageLabel.proxies);
      await tester.pump(const Duration(seconds: 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('immediate restore cancels pending follow-up reclaim timer', (
    tester,
  ) async {
    await pumpApp(tester);
    await closeAndPump(tester);
    expect(reclaimer.releaseCount, 1);

    container.read(systemActionProvider.notifier).restoreWindow();
    await tester.pump(const Duration(milliseconds: 600));

    expect(container.read(windowReleasedProvider), isFalse);
    expect(reclaimer.releaseCount, 1);
    await tester.pump(const Duration(seconds: 2));
  });
}
