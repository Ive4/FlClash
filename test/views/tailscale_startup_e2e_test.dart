import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:fl_clash/views/tailscale/tailscale_devices_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_diagnostics_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_overview_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_tunnels_tab.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _workAccount = Tailscale(
  id: 'work',
  label: 'Work Net',
  outbound: 'TAILSCALE-WORK',
  enable: true,
  colorIndex: 1,
  suffixes: ['acme.ts.net'],
  localProxyPort: 10811,
  tunnels: [
    TailscaleTunnel(
      id: 't-api',
      name: 'API Tunnel',
      localPort: 18081,
      targetHost: '100.64.1.10',
      targetPort: 443,
    ),
  ],
);

const _homeAccount = Tailscale(
  id: 'home',
  label: 'Home Net',
  outbound: 'TAILSCALE-HOME',
  enable: true,
  colorIndex: 2,
  suffixes: ['home.example'],
  localProxyPort: 10812,
);

const _workStatus = MeshStatus(
  id: 'work',
  outbound: 'TAILSCALE-WORK',
  state: MeshState.running,
  name: 'work.ts.net',
  own: MeshPeer(
    id: 'w-me',
    name: 'laptop',
    dnsName: 'laptop.acme.ts.net.',
    addrs: ['100.64.1.1'],
  ),
  peers: [
    MeshPeer(
      id: 'w-1',
      name: 'api-box',
      dnsName: 'api.acme.ts.net.',
      online: true,
      os: 'linux',
      addrs: ['100.64.1.10'],
    ),
  ],
);

const _homeStatus = MeshStatus(
  id: 'home',
  outbound: 'TAILSCALE-HOME',
  state: MeshState.running,
  name: 'home.example',
  peers: [
    MeshPeer(
      id: 'h-1',
      name: 'nas',
      dnsName: 'nas.home.example.',
      online: true,
      os: 'linux',
      addrs: ['100.64.2.2'],
    ),
  ],
);

Map<String, Object?> _dec25LegacyJson() => {
  'appSettingProps': {'showTrayTitle': true, 'openLogs': true},
  'themeProps': <String, Object?>{},
  'patchClashConfig': {
    'mixed-port': 7890,
    'tun': {'enable': true},
  },
  'tailscale': {'enable': true, 'hostname': 'legacy-mac', 'acceptRoutes': true},
  'appProxyProps': {'mode': 'whitelist', 'globalScope': <String, Object?>{}},
};

void main() {
  setUp(() {
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
  });

  test(
    'buildConfigOverrides keeps tailscaleSettingProvider and tailnetAccountProvider reactive',
    () {
      const config = Config(
        themeProps: defaultThemeProps,
        tailscale: Tailscale(hostname: 'initial'),
        tailscales: [Tailscale(hostname: 'initial')],
      );
      final container = ProviderContainer(
        overrides: buildConfigOverrides(config),
      );
      addTearDown(container.dispose);

      container.listen(tailscaleSettingProvider, (_, _) {});
      container.listen(
        tailnetAccountProvider(defaultTailscaleAccountId),
        (_, _) {},
      );
      container.listen(tailnetAccountProvider('work'), (_, _) {});

      expect(container.read(tailscaleSettingProvider).enable, isFalse);
      expect(container.read(tailscaleSettingProvider).hostname, 'initial');

      final notifier = container.read(tailscalesSettingProvider.notifier);
      notifier.updateAccount(
        defaultTailscaleAccountId,
        (a) => a.copyWith(enable: true, suffixes: const ['legacy.ts.net']),
      );
      expect(container.read(tailscaleSettingProvider).enable, isTrue);
      expect(container.read(tailscaleSettingProvider).suffixes, const [
        'legacy.ts.net',
      ]);
      expect(
        container
            .read(tailnetAccountProvider(defaultTailscaleAccountId))
            ?.enable,
        isTrue,
      );

      notifier.addAccount(_workAccount);
      expect(container.read(tailnetAccountProvider('work'))?.suffixes, const [
        'acme.ts.net',
      ]);
      expect(container.read(meshOutboundsProvider), [
        'TAILSCALE',
        'TAILSCALE-WORK',
      ]);

      notifier.removeAccount(defaultTailscaleAccountId);
      expect(container.read(tailscaleSettingProvider).id, 'work');
      expect(
        container.read(tailnetAccountProvider(defaultTailscaleAccountId)),
        isNull,
      );
    },
  );

  test('Dec 25 legacy Config.fromJson migrates cleanly with defaults', () {
    final config = Config.fromJson(_dec25LegacyJson());

    expect(
      config.appSettingProps.trayDisplayMode,
      TrayDisplayMode.iconAndSpeed,
    );
    expect(config.patchClashConfig.tun.enable, isTrue);
    expect(config.appProxyProps.mode, AppProxyMode.whitelist);

    final primary = config.tailscale;
    expect(primary.id, defaultTailscaleAccountId);
    expect(primary.enable, isTrue);
    expect(primary.hostname, 'legacy-mac');
    expect(primary.acceptRoutes, isTrue);
    expect(primary.suffixes, isEmpty);
    expect(primary.localProxyPort, isNull);
    expect(primary.tunnels, isEmpty);
    expect(primary.colorIndex, 0);
    expect(primary.interfaceName, isEmpty);
    expect(primary.routingMark, isNull);
    expect(config.resolvedTailscales, [primary]);
  });

  Future<void> pumpTransition(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> mountHomePage(
    WidgetTester tester, {
    required Config config,
    required Size size,
    Map<String, MeshStatus> statuses = const {},
  }) async {
    final core = coreMocks();
    stubSilentFeeds(core.api);
    registerFallbackValue(StatsView.summary);
    when(
      () => core.api.stats(view: any(named: 'view')),
    ).thenAnswer((_) async => const CoreStats(rss: 0));
    final container = ProviderContainer(
      overrides: [
        ...buildConfigOverrides(config),
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(core.controller),
        isStartProvider.overrideWithValue(true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        testViewSize(tester, size),
        for (final MapEntry(:key, :value) in statuses.entries)
          tailnetStatusForProvider(
            key,
          ).overrideWith((_) => Stream.value(value)),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: HomePage()),
      ),
    );
    await pumpTransition(tester);
    return container;
  }

  Future<void> exerciseDesktopTailscale(
    WidgetTester tester, {
    required Config config,
    required String accountTitle,
    Map<String, MeshStatus> statuses = const {},
  }) async {
    final container = await mountHomePage(
      tester,
      config: config,
      size: const Size(1280, 800),
      statuses: statuses,
    );

    expect(tester.takeException(), isNull);
    container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.tailscale);
    await pumpTransition(tester);

    expect(find.byType(TailscaleView), findsOneWidget);
    expect(find.byType(TailscaleOverviewTab), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Devices'));
    await pumpTransition(tester);
    expect(find.byType(TailscaleDevicesTab), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tunnels'));
    await pumpTransition(tester);
    expect(find.byType(TailscaleTunnelsTab), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Diagnostics'));
    await pumpTransition(tester);
    expect(find.byType(TailscaleDiagnosticsTab), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Overview'));
    await pumpTransition(tester);
    expect(find.byType(TailscaleOverviewTab), findsOneWidget);
    expect(tester.takeException(), isNull);

    final accountTile = find.text(accountTitle);
    expect(accountTile, findsWidgets);
    await tester.tap(accountTile.first);
    await pumpTransition(tester);

    expect(find.byType(TailscaleAccountView), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpTransition(tester);
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'desktop HomePage boots with legacy Config and navigates all Tailscale tabs',
    (tester) async {
      final legacyConfig = Config.fromJson(_dec25LegacyJson());
      await exerciseDesktopTailscale(
        tester,
        config: legacyConfig,
        accountTitle: 'legacy-mac',
      );
    },
  );

  testWidgets(
    'desktop HomePage boots with multi-tailnet Config and navigates all tabs',
    (tester) async {
      const multiConfig = Config(
        themeProps: defaultThemeProps,
        tailscale: _workAccount,
        tailscales: [_workAccount, _homeAccount],
        patchClashConfig: PatchClashConfig(
          mixedPort: 7890,
          tun: Tun(enable: true),
        ),
      );
      await exerciseDesktopTailscale(
        tester,
        config: multiConfig,
        accountTitle: 'Work Net',
        statuses: const {'work': _workStatus, 'home': _homeStatus},
      );
    },
  );

  testWidgets(
    'mobile HomePage surfaces Tailscale once via ToolsView moreFull',
    (tester) async {
      const config = Config(
        themeProps: defaultThemeProps,
        tailscale: _workAccount,
        tailscales: [_workAccount],
      );
      final container = await mountHomePage(
        tester,
        config: config,
        size: const Size(390, 844),
      );

      expect(tester.takeException(), isNull);
      final moreItems = container
          .read(moreToolsSelectorStateProvider)
          .navigationItems
          .where((item) => item.label == PageLabel.tailscale)
          .toList();
      expect(moreItems, hasLength(1));
      expect(
        moreItems.single.modes.contains(NavigationItemMode.moreFull),
        isTrue,
      );

      container.read(currentPageLabelProvider.notifier).toPage(PageLabel.tools);
      await pumpTransition(tester);
      expect(find.byType(ToolsView), findsOneWidget);
      expect(find.text('Tailscale'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
