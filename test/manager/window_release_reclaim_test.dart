import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/memory_reclaim.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/manager/window_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/plugins/app_icon.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:native/window.dart' show WindowListener;

import '../helpers/core_mocks.dart';
import '../helpers/fake_desktop_window.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _FakeAppIconSource extends AppIconSource {
  @override
  Future<String?> loadIconFile(String id) async => '/tmp/$id.png';
}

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

class _CountingReclaimer implements DesktopMemoryReclaimer {
  int shrinkCount = 0;
  int restoreCount = 0;
  int releaseCount = 0;

  @override
  void shrinkWindowSurface() => shrinkCount++;

  @override
  void restoreWindowSurface() => restoreCount++;

  @override
  void releaseUnusedMemory() => releaseCount++;
}

class _StubWindowPort implements WindowPort {
  int hides = 0;
  int shows = 0;
  int releases = 0;
  int restores = 0;

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async => null;

  @override
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  }) async => null;

  @override
  Future<void> show() async => shows++;

  @override
  Future<void> hide() async => hides++;

  @override
  Future<void> toggle() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> releaseSurface() async => releases++;

  @override
  Future<void> restoreSurface() async => restores++;

  @override
  void forceExit() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _CountingReclaimer reclaimer;
  late DesktopMemoryReclaimer previousReclaimer;
  late _StubWindowPort port;
  late ProviderContainer container;

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    await mockPreferences();
    reclaimer = _CountingReclaimer();
    previousReclaimer = desktopMemoryReclaimer;
    desktopMemoryReclaimer = reclaimer;
    port = _StubWindowPort();
    windowPort = port;
    FakeDesktopWindow().install();
  });

  tearDown(() {
    desktopMemoryReclaimer = previousReclaimer;
    windowPort = null;
  });

  Future<WindowListener> pumpApp(
    WidgetTester tester, {
    AppIconSource? iconSource,
    CoreMocks? mocks,
  }) async {
    setTestView(tester, const Size(1200, 800));
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        iconSetsProvider.overrideWith(_EmptyIconSets.new),
        systemActionProvider.overrideWith(_NoExitSystemAction.new),
        if (iconSource != null)
          packageIconSourceProvider.overrideWithValue(iconSource),
        if (mocks != null) ...[
          coreHandlerProvider.overrideWithValue(mocks.controller),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        ],
        viewSizeProvider.overrideWithBuild((_, _) => const Size(1200, 800)),
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              NavigationItem(
                glyph: AppGlyphs.dashboard,
                label: PageLabel.dashboard,
                builder: (_) => const Text('dashboard-body'),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(appSettingProvider.notifier)
        .update(
          (s) => s.copyWith(minimizeOnExit: true, releaseMemoryOnClose: true),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HostApp(
          navigatorKey: globalState.navigatorKey,
          builder: (context, child) => wrapAppScopes(
            context,
            WindowManager(
              child: AppStateManager(
                child: WindowHeaderContainer(child: child!),
              ),
            ),
          ),
          home: const HomePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.state(find.byType(WindowManager)) as WindowListener;
  }

  Future<void> closeAndPump(WidgetTester tester) async {
    final closing = container.read(systemActionProvider.notifier).handleClose();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await closing;
    await tester.pumpAndSettle();
  }

  testWidgets('close clears package icon cache', (tester) async {
    final iconSource = _FakeAppIconSource();
    await pumpApp(tester, iconSource: iconSource);
    expect(await iconSource.getPackageIcon('app'), isNotNull);
    expect(iconSource.getCachedPackageIcon('app'), isNotNull);

    await closeAndPump(tester);

    expect(container.read(windowReleasedProvider), isTrue);
    expect(iconSource.getCachedPackageIcon('app'), isNull);
    expect(find.text('dashboard-body'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('onWindowActivate restores UI and cancels reclaim timer', (
    tester,
  ) async {
    final listener = await pumpApp(tester);
    await closeAndPump(tester);
    expect(reclaimer.releaseCount, 1);

    listener.onWindowActivate();
    await tester.pump(const Duration(milliseconds: 600));

    expect(container.read(windowReleasedProvider), isFalse);
    expect(reclaimer.releaseCount, 1);
    expect(port.restores, 1);
    expect(port.shows, 1);
    expect(find.text('dashboard-body'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('close trims core memory when connected', (tester) async {
    final mocks = coreMocks();
    when(() => mocks.api.releaseMemory()).thenAnswer((_) async {});
    await pumpApp(tester, mocks: mocks);

    await closeAndPump(tester);

    verify(() => mocks.api.releaseMemory()).called(1);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'shrunk non-empty surface size while released preserves viewSizeProvider',
    (tester) async {
      await pumpApp(tester);
      await closeAndPump(tester);

      container
          .read(themeActionProvider.notifier)
          .updateViewSize(const Size(0.5, 0.5));
      await tester.pump();
      expect(container.read(viewSizeProvider), const Size(1200, 800));

      container.read(systemActionProvider.notifier).restoreWindow();
      container
          .read(themeActionProvider.notifier)
          .updateViewSize(const Size(1000, 700));
      await tester.pump();
      expect(container.read(viewSizeProvider), const Size(1000, 700));
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'close unmounts promptly on first frame even when lifecycle is already hidden',
    (tester) async {
      await pumpApp(tester);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

      final closing = container
          .read(systemActionProvider.notifier)
          .handleClose();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(find.text('dashboard-body'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      await closing;
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
