import 'dart:ui' show PointerDeviceKind;

import 'package:fl_clash/common/app_proxy/running_processes.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/app_proxy/app_proxy_view.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _RecordingAppProxyAction extends AppProxyAction {
  final saved = <AppProxyProps>[];

  @override
  Future<bool> save(AppProxyProps next) async {
    saved.add(next);
    ref.read(appProxySettingProvider.notifier).value = next;
    return true;
  }
}

class _FailingAppProxyAction extends AppProxyAction {
  _FailingAppProxyAction({this.throwError = false});

  final bool throwError;
  int calls = 0;

  @override
  Future<bool> save(AppProxyProps next) async {
    calls++;
    if (throwError) throw StateError('save failed');
    return false;
  }
}

class _FakeSetupAction extends SetupAction {
  @override
  void changeMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((s) => s.copyWith(mode: mode));
  }
}

const _primaryProfile = Profile(
  id: 1,
  label: 'Primary',
  autoUpdateDuration: Duration.zero,
);

const _secondaryProfile = Profile(
  id: 2,
  label: 'Sub2',
  autoUpdateDuration: Duration.zero,
);

final _catalogs = <ProfileTargetCatalog>[
  const ProfileTargetCatalog(
    profileId: 1,
    label: 'Primary',
    type: ProfileType.file,
    groups: {'Proxy': 'select'},
    nodes: {'HK': (type: 'ss', fingerprint: 'fp-hk')},
  ),
  const ProfileTargetCatalog(
    profileId: 2,
    label: 'Sub2',
    type: ProfileType.file,
    groups: {'SubSelect': 'select'},
    nodes: {
      'US': (type: 'ss', fingerprint: 'fp-us'),
      'JP': (type: 'ss', fingerprint: 'fp-jp'),
    },
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pumpView(
    WidgetTester tester, {
    bool isAndroid = false,
    AppProxyProps initial = const AppProxyProps(),
    Mode mode = Mode.rule,
    Future<List<RunningProcessInfo>> Function()? loadProcesses,
    AppProxyAction? action,
    List<Override> extraOverrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    loadAppLocalizations(const Locale('en'));

    final appProxyAction = action ?? _RecordingAppProxyAction();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(
          () => TestProfiles(const [_primaryProfile, _secondaryProfile]),
        ),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        appProxySettingProvider.overrideWithBuild((_, _) => initial),
        patchClashConfigProvider.overrideWithBuild(
          (_, _) => PatchClashConfig(mode: mode),
        ),
        appProxyCatalogsProvider.overrideWith((_) async => _catalogs),
        packageIconSourceProvider.overrideWithValue(null),
        appProxyActionProvider.overrideWith(() => appProxyAction),
        setupActionProvider.overrideWith(_FakeSetupAction.new),
        ...extraOverrides,
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 1600));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: AppProxyView(
            isAndroid: isAndroid,
            loadProcesses: loadProcesses,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('off state shows enable CTA and switches mode in settings', (
    tester,
  ) async {
    final container = await pumpView(tester);
    final l = currentAppLocalizations;

    expect(find.byType(SegmentedControl<AppProxyMode>), findsNothing);
    expect(find.byTooltip(l.settings), findsOneWidget);
    expect(find.text(l.appProxyOffDesc), findsOneWidget);
    expect(find.text(l.appProxyEnableRulesMode), findsOneWidget);
    expect(find.byTooltip(l.save), findsNothing);

    await tester.tap(find.text(l.appProxyEnableRulesMode));
    await tester.pumpAndSettle();
    expect(container.read(appProxySettingProvider).mode, AppProxyMode.rules);
    expect(find.text(l.appProxyEmptyRules), findsOneWidget);

    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.mode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyWhitelist).last);
    await tester.pumpAndSettle();
    expect(
      container.read(appProxySettingProvider).mode,
      AppProxyMode.whitelist,
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyWhitelist), findsOneWidget);

    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.mode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyOff).last);
    await tester.pumpAndSettle();
    expect(container.read(appProxySettingProvider).mode, AppProxyMode.off);
    expect(find.text(l.appProxyScope), findsNothing);
    expect(find.text(l.appProxyDefaultOutbound), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyOffDesc), findsOneWidget);
  });

  testWidgets('diagnostics switch to Rules and filter missing targets', (
    tester,
  ) async {
    final initial = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        rules: [
          const AppProxyRule(
            id: 'ok',
            appKey: 'good.exe',
            label: 'GoodApp',
            target: AppProxyTarget.directTarget,
          ),
          AppProxyRule(
            id: 'missing',
            appKey: 'lost.exe',
            label: 'LostApp',
            target: AppProxyTarget.node('MissingNode', profileId: 1),
          ),
        ],
      ),
    );
    final container = await pumpView(
      tester,
      initial: initial,
      mode: Mode.global,
    );
    final l = currentAppLocalizations;

    expect(find.text(l.appProxyRuleModeHint), findsOneWidget);
    expect(find.text(l.appProxyMissingTargets(1)), findsOneWidget);
    expect(find.text('GoodApp'), findsOneWidget);
    expect(find.text('LostApp'), findsOneWidget);

    await tester.tap(find.text(l.appProxyMissingTargets(1)));
    await tester.pumpAndSettle();
    expect(find.text('LostApp'), findsOneWidget);
    expect(find.text('GoodApp'), findsNothing);

    await tester.tap(find.text(l.appProxySwitchToRuleMode));
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).mode, Mode.rule);
    expect(find.text(l.appProxyRuleModeHint), findsNothing);
  });

  testWidgets('target pill switches outbound directly and row opens editor', (
    tester,
  ) async {
    final initial = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        rules: [
          AppProxyRule(
            id: 'cross',
            appKey: 'browser.exe',
            label: 'Browser',
            target: AppProxyTarget.node('US', profileId: 2),
          ),
        ],
      ),
    );
    final container = await pumpView(tester, initial: initial);
    final l = currentAppLocalizations;

    expect(find.text('Sub2 · US'), findsOneWidget);
    await tester.tap(find.text('Sub2 · US'));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyTargetPickerTitle), findsOneWidget);
    expect(find.text('JP'), findsOneWidget);

    await Scrollable.ensureVisible(
      tester.element(find.text('JP')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('JP'));
    await tester.pumpAndSettle();
    expect(find.text('Sub2 · JP'), findsOneWidget);
    expect(
      container
          .read(appProxySettingProvider)
          .globalScope
          .rules
          .single
          .target
          .name,
      'JP',
    );

    await tester.tap(find.text('Browser'));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyEditRule), findsOneWidget);
    expect(find.text(l.appProxyMatchingSection), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l.target).first).dy,
      lessThan(tester.getTopLeft(find.text(l.appProxyMatchingSection)).dy),
    );

    await tester.tap(find.text(l.save));
    await tester.pumpAndSettle();
    expect(find.text('Sub2 · JP'), findsOneWidget);
  });

  testWidgets('context menu applies quick target and deletes rule', (
    tester,
  ) async {
    final initial = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        rules: [
          AppProxyRule(
            id: 'r1',
            appKey: 'app.exe',
            label: 'MyApp',
            target: AppProxyTarget.group('Proxy'),
          ),
        ],
      ),
    );
    final container = await pumpView(tester, initial: initial);
    final l = currentAppLocalizations;

    Future<void> openMenu() async {
      final center = tester.getCenter(find.text('MyApp'));
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await openMenu();
    await tester.tap(find.text(l.direct));
    await tester.pumpAndSettle();
    expect(
      container.read(appProxySettingProvider).globalScope.rules.single.target,
      AppProxyTarget.directTarget,
    );

    await openMenu();
    await tester.tap(find.text(l.delete));
    await tester.pumpAndSettle();
    expect(container.read(appProxySettingProvider).globalScope.rules, isEmpty);
    expect(find.text(l.appProxyEmptyRules), findsOneWidget);
  });

  testWidgets('desktop running picker applies pre-selected target on add', (
    tester,
  ) async {
    const codePath = r'C:\Apps\VSCode\v1.95.0\bin\Code.exe';
    const suggested = r'C:\Apps\VSCode';
    final container = await pumpView(
      tester,
      initial: const AppProxyProps(mode: AppProxyMode.rules),
      loadProcesses: () async => const [
        RunningProcessInfo(
          name: 'Code.exe',
          path: codePath,
          suggestedMatchDir: suggested,
        ),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyAddFromRunning).last);
    await tester.pumpAndSettle();
    expect(find.text('Code.exe'), findsOneWidget);

    await tester.tap(find.text(l.appProxyNewRuleTarget));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.direct));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Code.exe'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('${l.add} (1)'));
    await tester.pumpAndSettle();

    final saved = container.read(appProxySettingProvider).globalScope.rules;
    expect(saved, hasLength(1));
    expect(saved.single.matchMode, AppProxyMatchMode.directoryImage);
    expect(saved.single.matchDirectory, suggested);
    expect(saved.single.target, AppProxyTarget.directTarget);
    expect(find.text(suggested), findsOneWidget);
  });

  testWidgets('Android installed picker toggles system apps from menu', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      isAndroid: true,
      initial: const AppProxyProps(mode: AppProxyMode.rules),
      extraOverrides: [
        packagesProvider.overrideWithBuild(
          (_, _) => const [
            Package(
              packageName: 'com.example.chat',
              label: 'Chat',
              system: false,
              internet: true,
              lastUpdateTime: 0,
            ),
            Package(
              packageName: 'com.android.sys',
              label: 'SysTool',
              system: true,
              internet: true,
              lastUpdateTime: 0,
            ),
          ],
        ),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyChooseInstalledApps).first);
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('SysTool'), findsNothing);

    await tester.tap(find.byTooltip(l.more).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyShowSystemApps));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('SysTool'), findsOneWidget);

    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('${l.add} (1)'));
    await tester.pumpAndSettle();

    final saved = container.read(appProxySettingProvider).globalScope.rules;
    expect(saved.single.matchMode, AppProxyMatchMode.packageName);
    expect(saved.single.appKey, 'com.example.chat');
    expect(find.text('com.example.chat'), findsOneWidget);
  });

  testWidgets('save error keeps optimistic state and supports retry', (
    tester,
  ) async {
    final failing = _FailingAppProxyAction(throwError: true);
    await pumpView(tester, action: failing);
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.mode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyBlacklist).last);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.text(l.appProxySaveFailed), findsOneWidget);
    expect(find.text(l.retry), findsOneWidget);
    expect(failing.calls, 1);

    await tester.tap(find.text(l.retry));
    await tester.pumpAndSettle();
    expect(failing.calls, 2);
    expect(find.text(l.appProxySaveFailed), findsOneWidget);
  });

  testWidgets(
    'settings sheet updates default outbound and shows non-default summary',
    (tester) async {
      final container = await pumpView(
        tester,
        initial: const AppProxyProps(mode: AppProxyMode.rules),
      );
      final l = currentAppLocalizations;

      expect(find.text(l.appProxyScope), findsNothing);
      expect(find.text(l.appProxyDefaultOutbound), findsNothing);

      await tester.tap(find.byTooltip(l.settings));
      await tester.pumpAndSettle();
      expect(find.text(l.mode), findsOneWidget);
      expect(find.text(l.appProxyScope), findsOneWidget);
      expect(find.text(l.appProxyDefaultOutbound), findsOneWidget);

      await tester.tap(find.text(l.appProxyDefaultOutbound));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.direct).last);
      await tester.pumpAndSettle();
      expect(
        container
            .read(appProxySettingProvider)
            .globalScope
            .defaultOutbound
            .target,
        AppProxyTarget.directTarget,
      );

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(
        find.text('${l.appProxyDefaultOutbound}: ${l.direct}'),
        findsOneWidget,
      );
    },
  );

  testWidgets('rule row shows rich metadata and preserves path when missing', (
    tester,
  ) async {
    final initial = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        rules: [
          AppProxyRule(
            id: 'rich',
            appKey: r'C:\Apps\Chat\v2\chat.exe',
            label: 'Chat',
            matchMode: AppProxyMatchMode.directoryImage,
            matchDirectory: r'C:\Apps\Chat',
            target: AppProxyTarget.group('Proxy'),
            routeMode: AppProxyRouteMode.forceOutbound,
            udp: false,
            customRules: const [
              AppProxyCustomRule(
                kind: AppProxyCustomRuleKind.domainSuffix,
                value: 'example.com',
              ),
              AppProxyCustomRule(
                kind: AppProxyCustomRuleKind.dstPort,
                value: '443',
              ),
              AppProxyCustomRule(
                kind: AppProxyCustomRuleKind.domainKeyword,
                value: 'ignored',
                enabled: false,
              ),
            ],
          ),
          AppProxyRule(
            id: 'missing',
            appKey: 'lost.exe',
            label: 'LostApp',
            target: AppProxyTarget.node('MissingNode', profileId: 1),
          ),
          const AppProxyRule(
            id: 'proc-same',
            appKey: r'C:\Apps\Chrome\chrome.exe',
            label: 'chrome.exe',
          ),
          const AppProxyRule(
            id: 'proc-labeled',
            appKey: r'C:\Apps\Editor\code.exe',
            label: 'Editor',
          ),
          const AppProxyRule(
            id: 'proc-empty',
            appKey: r'C:\Apps\Tool\tool.exe',
          ),
          const AppProxyRule(
            id: 'exact',
            appKey: r'C:\Apps\Exact\exact.exe',
            label: 'Exact',
            matchMode: AppProxyMatchMode.exactPath,
          ),
        ],
      ),
    );
    await pumpView(
      tester,
      initial: initial,
      extraOverrides: [
        groupsProvider.overrideWithBuild(
          (_, _) => const [
            Group(name: 'Proxy', type: GroupType.Selector, now: 'HK-01'),
          ],
        ),
      ],
    );
    final l = currentAppLocalizations;

    expect(find.text(r'chat.exe · C:\Apps\Chat'), findsOneWidget);
    expect(find.text(l.appProxyDirectoryImage), findsOneWidget);
    expect(find.text('→ HK-01'), findsOneWidget);
    expect(find.text(l.appProxyForceOutbound), findsOneWidget);
    expect(find.text(l.appProxyCustomRuleCount(2)), findsOneWidget);
    expect(find.text(l.appProxyUdpDisabled), findsOneWidget);
    expect(find.text(l.appProxyMissingBadge), findsOneWidget);
    expect(find.text('lost.exe'), findsOneWidget);
    expect(find.text('chrome.exe'), findsOneWidget);
    expect(find.text(r'C:\Apps\Chrome\chrome.exe'), findsNothing);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('code.exe'), findsOneWidget);
    expect(find.text(r'C:\Apps\Editor\code.exe'), findsNothing);
    expect(find.text('tool.exe'), findsOneWidget);
    expect(find.text(r'C:\Apps\Tool\tool.exe'), findsNothing);
    expect(find.text(r'C:\Apps\Exact\exact.exe'), findsOneWidget);
  });
}
