import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/tailscale/tailscale_diagnostics_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_snippets_sheet.dart';
import 'package:fl_clash/views/tailscale/tailscale_tunnel_sheet.dart';
import 'package:fl_clash/views/tailscale/tailscale_tunnels_tab.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

const _workAccount = Tailscale(
  id: 'work',
  label: 'Work',
  enable: true,
  outbound: 'TAILSCALE-WORK',
  suffixes: ['corp.example'],
  localProxyPort: 10811,
  colorIndex: 1,
  tunnels: [
    TailscaleTunnel(
      id: 't-ssh',
      name: 'Bastion SSH',
      localPort: 12222,
      targetHost: '100.64.0.10',
      targetPort: 22,
    ),
  ],
);

const _homeAccount = Tailscale(
  id: 'home',
  label: 'Home',
  enable: true,
  outbound: 'TAILSCALE-HOME',
  suffixes: ['home.example'],
  colorIndex: 2,
  tunnels: [
    TailscaleTunnel(
      id: 't-dns',
      name: 'Home DNS',
      network: TailscaleTunnelNetwork.tcpUdp,
      localPort: 15353,
      targetHost: 'nas.home.example',
      targetPort: 53,
      enable: false,
    ),
  ],
);

const _workStatus = MeshStatus(
  state: MeshState.running,
  name: 'work-ts',
  own: MeshPeer(
    id: 'own-w',
    name: 'laptop',
    dnsName: 'laptop.tail1.ts.net.',
    addrs: ['100.64.0.1/32'],
  ),
  peers: [
    MeshPeer(
      id: 'p-bastion',
      name: 'bastion',
      dnsName: 'bastion.tail1.ts.net.',
      addrs: ['100.64.0.10/32'],
      os: 'linux',
      online: true,
      exitOption: true,
    ),
  ],
);

const _homeStatus = MeshStatus(
  state: MeshState.running,
  name: 'home-ts',
  peers: [
    MeshPeer(
      id: 'p-nas',
      name: 'nas',
      dnsName: 'nas.tail2.ts.net.',
      addrs: ['100.64.0.20/32'],
      os: 'linux',
      online: true,
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(Duration.zero));

  late CoreMocks core;
  String? copiedText;

  setUp(() {
    core = coreMocks();
    copiedText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  Future<ProviderContainer> pumpTab(
    WidgetTester tester,
    Widget child, {
    List<Tailscale> accounts = const [_workAccount, _homeAccount],
    Map<String, MeshStatus?> statuses = const {
      'work': _workStatus,
      'home': _homeStatus,
    },
    bool devBuild = false,
    PatchClashConfig? clashConfig,
  }) async {
    const size = Size(800, 1400);
    setTestView(tester, size);
    final container = ProviderContainer(
      overrides: <Override>[
        coreHandlerProvider.overrideWithValue(core.controller),
        isDeveloperBuildProvider.overrideWithValue(devBuild),
        tailscalesSettingProvider.overrideWithBuild((_, _) => accounts),
        viewSizeProvider.overrideWithBuild((_, _) => size),
        for (final a in accounts)
          tailnetStatusForProvider(
            a.id,
          ).overrideWith((_) => Stream.value(statuses[a.id])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    if (clashConfig != null) {
      container
          .read(patchClashConfigProvider.notifier)
          .update((_) => clashConfig);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: Scaffold(title: 'Tailscale', body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> pumpSheet(
    WidgetTester tester,
    Future<void> Function(BuildContext) open,
  ) async {
    setTestView(tester, const Size(800, 1400));
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => Scaffold(
            title: 'Host',
            body: Center(
              child: FilledButton(
                onPressed: () => unawaited(open(context)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  AppLocalizations loc<T extends Widget>(WidgetTester tester) =>
      tester.element(find.byType(T)).appLocalizations;

  group('TailscaleTunnelsTab', () {
    testWidgets('shows dev build note and brackets IPv6 targets', (
      tester,
    ) async {
      await pumpTab(
        tester,
        const TailscaleTunnelsTab(),
        devBuild: true,
        accounts: const [
          Tailscale(
            id: 'v6',
            label: 'IPv6',
            enable: true,
            tunnels: [
              TailscaleTunnel(
                id: 't-v6',
                localPort: 18086,
                targetHost: 'fd7a:115c:a1e0::1',
                targetPort: 443,
              ),
            ],
          ),
        ],
        statuses: const {'v6': null},
      );
      final l = loc<TailscaleTunnelsTab>(tester);
      expect(find.text(l.tailscaleDevBuildListenersNote), findsOneWidget);
      expect(find.text('[fd7a:115c:a1e0::1]:443'), findsOneWidget);
      expect(
        find.text('127.0.0.1:18086 → [fd7a:115c:a1e0::1]:443'),
        findsOneWidget,
      );
      await pumpTab(tester, const TailscaleTunnelsTab());
      expect(find.text(l.tailscaleDevBuildListenersNote), findsNothing);
    });

    testWidgets('shows empty state when no tunnels exist', (tester) async {
      await pumpTab(
        tester,
        const TailscaleTunnelsTab(),
        accounts: const [Tailscale(id: 'work', label: 'Work', enable: true)],
        statuses: const {'work': null},
      );
      expect(
        find.text(loc<TailscaleTunnelsTab>(tester).tailscaleNoTunnels),
        findsOneWidget,
      );
    });

    testWidgets('renders tunnels, toggles switch, and copies endpoint', (
      tester,
    ) async {
      final container = await pumpTab(tester, const TailscaleTunnelsTab());
      final l = loc<TailscaleTunnelsTab>(tester);
      expect(find.text('Bastion SSH'), findsOneWidget);
      expect(find.text('TCP'), findsOneWidget);
      expect(find.text('127.0.0.1:12222 → 100.64.0.10:22'), findsOneWidget);
      expect(find.text('Home DNS'), findsOneWidget);
      expect(find.text('TCP+UDP'), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      final work = container
          .read(tailscalesSettingProvider)
          .firstWhere((a) => a.id == 'work');
      expect(work.tunnels.single.enable, isFalse);

      await tester.tap(find.byTooltip(l.tailscaleCopyEndpoint).first);
      await tester.pumpAndSettle();
      expect(copiedText, '127.0.0.1:12222');
    });

    testWidgets('deletes tunnel via context menu confirmation', (tester) async {
      final container = await pumpTab(tester, const TailscaleTunnelsTab());
      final l = loc<TailscaleTunnelsTab>(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Bastion SSH')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.tailscaleDeleteTunnel));
      await tester.pumpAndSettle();
      expect(
        find.text(l.tailscaleDeleteTunnelConfirm('Bastion SSH')),
        findsOneWidget,
      );
      await tester.tap(find.text(l.delete));
      await tester.pumpAndSettle();
      expect(
        container
            .read(tailscalesSettingProvider)
            .firstWhere((a) => a.id == 'work')
            .tunnels,
        isEmpty,
      );
    });

    testWidgets('displays and validates local proxy port edits', (
      tester,
    ) async {
      final container = await pumpTab(
        tester,
        const TailscaleTunnelsTab(),
        clashConfig: const PatchClashConfig(mixedPort: 7890),
      );
      final l = loc<TailscaleTunnelsTab>(tester);
      expect(find.text('127.0.0.1:10811'), findsOneWidget);
      expect(find.text(l.none), findsOneWidget);

      await tester.tap(find.byTooltip(l.copy));
      await tester.pumpAndSettle();
      expect(copiedText, 'http://127.0.0.1:10811');

      Future<void> submitPort(String port) async {
        await tester.enterText(find.byType(TextFormField), port);
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await submitPort('7890');
      expect(find.text(l.tailscalePortInUse(7890)), findsOneWidget);
      await submitPort('80');
      expect(find.text(l.tailscalePortInvalid), findsOneWidget);
      await submitPort('10812');
      expect(
        container
            .read(tailscalesSettingProvider)
            .firstWhere((a) => a.id == 'home')
            .localProxyPort,
        10812,
      );
    });

    testWidgets('opens PAC, SSH config with peers, and Shell env snippets', (
      tester,
    ) async {
      await pumpTab(
        tester,
        const TailscaleTunnelsTab(),
        clashConfig: const PatchClashConfig(mixedPort: 7890),
      );
      final l = loc<TailscaleTunnelsTab>(tester);
      await tester.ensureVisible(find.text(l.tailscalePacScript));
      await tester.tap(find.text(l.tailscalePacScript));
      await tester.pumpAndSettle();
      expect(find.textContaining('FindProxyForURL'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DetailSheet),
          matching: find.textContaining('127.0.0.1:10811'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(l.copy));
      await tester.pumpAndSettle();
      expect(copiedText, contains('FindProxyForURL'));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.tailscaleSshConfig));
      await tester.pumpAndSettle();
      expect(find.textContaining('Host *.corp.example'), findsOneWidget);
      expect(find.textContaining('Host bastion'), findsOneWidget);
      expect(
        find.textContaining('HostName bastion.tail1.ts.net'),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.tailscaleShellEnv));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('export HTTP_PROXY="http://127.0.0.1:10811"'),
        findsOneWidget,
      );
    });
  });

  group('showTailscaleTunnelSheet', () {
    testWidgets('validates fields and returns new tunnel with protocol', (
      tester,
    ) async {
      ({String accountId, TailscaleTunnel tunnel})? saved;
      await pumpSheet(tester, (context) async {
        saved = await showTailscaleTunnelSheet(
          context,
          accounts: const [_workAccount, _homeAccount],
          clashConfig: const PatchClashConfig(mixedPort: 7890),
          initialAccountId: 'work',
        );
      });
      final l = loc<SegmentedControl<TailscaleTunnelNetwork>>(tester);
      final save = find.widgetWithText(TextButton, l.save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(l.tailscalePortInvalid), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'API Tunnel');
      await tester.tap(find.text('TCP+UDP'));
      await tester.pumpAndSettle();
      await tester.enterText(fields.at(1), '7890');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(l.tailscalePortInUse(7890)), findsOneWidget);

      await tester.enterText(fields.at(1), '18080');
      await tester.enterText(fields.at(2), '100.64.0.10');
      await tester.enterText(fields.at(3), '8080');
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(saved?.accountId, 'work');
      expect(saved?.tunnel.name, 'API Tunnel');
      expect(saved?.tunnel.network, TailscaleTunnelNetwork.tcpUdp);
      expect(saved?.tunnel.localPort, 18080);
      expect(saved?.tunnel.targetHost, '100.64.0.10');
      expect(saved?.tunnel.targetPort, 8080);
      expect(saved?.tunnel.id, isNotEmpty);
    });

    testWidgets('editing keeps id, allows same port, and locks account', (
      tester,
    ) async {
      ({String accountId, TailscaleTunnel tunnel})? saved;
      final existing = _workAccount.tunnels.single;
      await pumpSheet(tester, (context) async {
        saved = await showTailscaleTunnelSheet(
          context,
          accounts: const [_workAccount, _homeAccount],
          clashConfig: const PatchClashConfig(mixedPort: 7890),
          initialAccountId: 'work',
          existing: existing,
        );
      });
      final l = loc<SegmentedControl<TailscaleTunnelNetwork>>(tester);
      await tester.tap(find.text('Work'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionSheet<String>), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, l.save));
      await tester.pumpAndSettle();
      expect(saved?.accountId, 'work');
      expect(saved?.tunnel.id, existing.id);
      expect(saved?.tunnel.localPort, existing.localPort);
    });
  });

  group('TailscaleSnippetsSheet', () {
    testWidgets('switches account for shell env with multiple accounts', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        (context) => showTailscaleSnippetsSheet(
          context,
          kind: TailscaleSnippetKind.shellEnv,
          accounts: const [_workAccount, _homeAccount],
          statuses: const {},
          fallbackMixedPort: 7890,
        ),
      );
      expect(
        find.textContaining('export HTTP_PROXY="http://127.0.0.1:10811"'),
        findsOneWidget,
      );
      await tester.tap(find.text('Work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('export HTTP_PROXY="http://127.0.0.1:7890"'),
        findsOneWidget,
      );
    });
  });

  group('TailscaleDiagnosticsTab', () {
    testWidgets('resolves exact peer, runs ping and port probes', (
      tester,
    ) async {
      when(
        () => core.api.pingPeer(
          '100.64.0.10',
          timeout: any(named: 'timeout'),
          id: 'work',
        ),
      ).thenAnswer(
        (_) async => const MeshPingResult(
          latency: Duration(milliseconds: 18),
          path: MeshPath.relay,
          via: 'tok',
        ),
      );
      await pumpTab(
        tester,
        TailscaleDiagnosticsTab(
          initialQuery: '100.64.0.10:22',
          portProbe: (port) async => port == 10811,
        ),
      );
      final l = loc<TailscaleDiagnosticsTab>(tester);
      await tester.tap(find.text(l.tailscaleDiagRun));
      await tester.pumpAndSettle();
      expect(find.text('Work'), findsNWidgets(2));
      expect(find.text(l.tailscaleDiagMatchExactPeer), findsOneWidget);
      expect(find.text(l.tailscaleDiagPeerVisible), findsOneWidget);
      expect(find.textContaining('18 ms'), findsOneWidget);
      expect(find.text('tok'), findsOneWidget);
      expect(find.text(l.tailscaleDiagPortListening), findsOneWidget);
      expect(find.text(l.tailscaleDiagPortClosed), findsOneWidget);
    });

    testWidgets('handles unmatched, ambiguous conflict, and ping errors', (
      tester,
    ) async {
      await pumpTab(
        tester,
        TailscaleDiagnosticsTab(
          initialQuery: 'unknown.invalid',
          portProbe: (_) async => false,
        ),
      );
      final l = loc<TailscaleDiagnosticsTab>(tester);
      await tester.tap(find.text(l.tailscaleDiagRun));
      await tester.pumpAndSettle();
      expect(find.text(l.tailscaleDiagUnmatched), findsNWidgets(2));

      when(
        () => core.api.pingPeer(
          '100.64.0.10',
          timeout: any(named: 'timeout'),
          id: 'work',
        ),
      ).thenThrow(StateError('timeout'));
      await tester.enterText(find.byType(TextFormField), '100.64.0.10');
      await tester.tap(find.text(l.tailscaleDiagRun));
      await tester.pumpAndSettle();
      expect(find.textContaining('timeout'), findsOneWidget);

      await pumpTab(
        tester,
        const TailscaleDiagnosticsTab(initialQuery: 'a.shared.example'),
        accounts: [
          _workAccount.copyWith(suffixes: const ['shared.example']),
          _homeAccount.copyWith(suffixes: const ['shared.example']),
        ],
      );
      await tester.tap(find.text(l.tailscaleDiagRun));
      await tester.pumpAndSettle();
      expect(find.text(l.tailscaleDiagAmbiguous), findsOneWidget);
      expect(find.text('Work, Home'), findsOneWidget);
    });

    testWidgets('disposing during pending ping does not throw', (tester) async {
      final pending = Completer<MeshPingResult>();
      when(
        () => core.api.pingPeer(
          '100.64.0.10',
          timeout: any(named: 'timeout'),
          id: 'work',
        ),
      ).thenAnswer((_) => pending.future);
      await pumpTab(
        tester,
        TailscaleDiagnosticsTab(
          initialQuery: '100.64.0.10',
          portProbe: (_) async => true,
        ),
      );
      await tester.tap(
        find.text(loc<TailscaleDiagnosticsTab>(tester).tailscaleDiagRun),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(
        const MeshPingResult(
          latency: Duration(milliseconds: 5),
          path: MeshPath.direct,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
