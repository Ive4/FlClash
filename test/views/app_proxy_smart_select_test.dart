import 'package:fl_clash/common/app_proxy/running_processes.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/app_proxy/app_proxy_view.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _RecordingAppProxyAction extends AppProxyAction {
  @override
  Future<bool> save(AppProxyProps next) async {
    ref.read(appProxySettingProvider.notifier).value = next;
    return true;
  }
}

const _primaryProfile = Profile(
  id: 1,
  label: 'Primary',
  autoUpdateDuration: Duration.zero,
);

const _catalogs = <ProfileTargetCatalog>[
  ProfileTargetCatalog(
    profileId: 1,
    label: 'Primary',
    type: ProfileType.file,
    groups: {'Proxy': 'select'},
    nodes: {'HK': (type: 'ss', fingerprint: 'fp-hk')},
  ),
];

const _sampleProcesses = <RunningProcessInfo>[
  RunningProcessInfo(
    name: 'WeChat.exe',
    path: r'C:\Program Files\Tencent\WeChat\WeChat.exe',
  ),
  RunningProcessInfo(
    name: 'QQ.exe',
    path: r'C:\Program Files\Tencent\QQNT\QQ.exe',
  ),
  RunningProcessInfo(
    name: 'chrome.exe',
    path: r'C:\Program Files\Google\Chrome\Application\chrome.exe',
  ),
  RunningProcessInfo(
    name: 'svchost.exe',
    path: r'C:\Windows\System32\svchost.exe',
  ),
  RunningProcessInfo(name: 'idletool.exe', path: r'D:\Tools\idletool.exe'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pumpView(
    WidgetTester tester, {
    required AppProxyProps initial,
    List<TrackerInfo> recentConnections = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    loadAppLocalizations(const Locale('en'));

    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(
          () => TestProfiles(const [_primaryProfile]),
        ),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        appProxySettingProvider.overrideWithBuild((_, _) => initial),
        patchClashConfigProvider.overrideWithBuild(
          (_, _) => const PatchClashConfig(mode: Mode.rule),
        ),
        appProxyCatalogsProvider.overrideWith((_) async => _catalogs),
        packageIconSourceProvider.overrideWithValue(null),
        appProxyActionProvider.overrideWith(_RecordingAppProxyAction.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 1600));
    if (recentConnections.isNotEmpty) {
      container.read(requestsProvider.notifier).addRequests(recentConnections);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: AppProxyView(
            isAndroid: false,
            loadProcesses: () async => _sampleProcesses,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  TrackerInfo recentTracker(int id, String process, String path) => TrackerInfo(
    id: id,
    start: DateTime(2025),
    metadata: Metadata(process: process, processPath: path),
    chains: const ['DIRECT'],
    rule: 'MATCH',
    rulePayload: '',
  );

  testWidgets('rules smart select defaults to DIRECT and skips existing apps', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      initial: const AppProxyProps(
        mode: AppProxyMode.rules,
        globalScope: AppProxyScope(
          rules: [
            AppProxyRule(
              id: 'qq',
              appKey: r'C:\Program Files\Tencent\QQNT\QQ.exe',
              label: 'QQ.exe',
              matchMode: AppProxyMatchMode.exactPath,
              target: AppProxyTarget.directTarget,
            ),
          ],
        ),
      ),
      recentConnections: [
        recentTracker(1, 'customnet.exe', r'D:\Tools\customnet.exe'),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.intelligentSelected).last);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text(l.appProxyNewRuleTarget),
          matching: find.byType(DecorationListItem),
        ),
        matching: find.text(l.direct),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('${l.add} (1)'), findsOneWidget);

    await tester.tap(find.byTooltip('${l.add} (1)'));
    await tester.pumpAndSettle();

    final saved = container.read(appProxySettingProvider).globalScope.rules;
    expect(saved.map((r) => r.label), containsAll(['QQ.exe', 'WeChat.exe']));
    expect(saved, hasLength(2));
    expect(
      saved.firstWhere((r) => r.label == 'WeChat.exe').target,
      AppProxyTarget.directTarget,
    );
  });

  testWidgets('blacklist smart select chooses domestic apps only', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      initial: const AppProxyProps(mode: AppProxyMode.blacklist),
      recentConnections: [
        recentTracker(1, 'customnet.exe', r'D:\Tools\customnet.exe'),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.intelligentSelected).last);
    await tester.pumpAndSettle();

    expect(find.byTooltip('${l.add} (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('${l.add} (2)'));
    await tester.pumpAndSettle();

    final labels = container
        .read(appProxySettingProvider)
        .globalScope
        .rules
        .map((r) => r.label)
        .toList();
    expect(labels, containsAll(['WeChat.exe', 'QQ.exe']));
    expect(labels, hasLength(2));
  });

  testWidgets('whitelist smart select chooses global and recent unknown apps', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      initial: const AppProxyProps(mode: AppProxyMode.whitelist),
      recentConnections: [
        recentTracker(1, 'customnet.exe', r'D:\Tools\customnet.exe'),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.intelligentSelected).last);
    await tester.pumpAndSettle();

    expect(find.byTooltip('${l.add} (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('${l.add} (2)'));
    await tester.pumpAndSettle();

    final labels = container
        .read(appProxySettingProvider)
        .globalScope
        .rules
        .map((r) => r.label)
        .toList();
    expect(labels, containsAll(['chrome.exe', 'customnet.exe']));
    expect(labels, hasLength(2));
  });

  testWidgets('sparkle button re-selects after switching target', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      initial: const AppProxyProps(mode: AppProxyMode.rules),
      recentConnections: [
        recentTracker(1, 'customnet.exe', r'D:\Tools\customnet.exe'),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyAddFromRunning).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(l.intelligentSelected));
    await tester.pumpAndSettle();
    expect(find.byTooltip('${l.add} (2)'), findsOneWidget);

    await tester.tap(find.text(l.appProxyNewRuleTarget));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.direct));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.intelligentSelected));
    await tester.pumpAndSettle();
    expect(find.byTooltip('${l.add} (2)'), findsOneWidget);

    await tester.tap(find.text(l.appProxyNewRuleTarget));
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
      tester.element(find.text('Proxy')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proxy'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.intelligentSelected));
    await tester.pumpAndSettle();
    expect(find.byTooltip('${l.add} (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('${l.add} (2)'));
    await tester.pumpAndSettle();

    final saved = container.read(appProxySettingProvider).globalScope.rules;
    expect(
      saved.map((r) => r.label),
      containsAll(['chrome.exe', 'customnet.exe']),
    );
    expect(saved, hasLength(2));
    for (final rule in saved) {
      expect(rule.target, AppProxyTarget.group('Proxy', profileId: 1));
    }
  });
}
