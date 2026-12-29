import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart' show CoreStatus;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/tailscale/tailscale_devices_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_diagnostics_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_overview_tab.dart';
import 'package:fl_clash/views/tailscale/tailscale_tunnels_tab.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

const _workAccount = Tailscale(
  id: 'work',
  label: 'Work Net',
  outbound: 'TAILSCALE-WORK',
  enable: true,
  colorIndex: 1,
  suffixes: ['old.ts.net'],
  localProxyPort: 10810,
  tunnels: [
    TailscaleTunnel(
      id: 't1',
      name: 'Docs',
      localPort: 18080,
      targetHost: '100.64.1.2',
      targetPort: 80,
    ),
  ],
);

const _homeAccount = Tailscale(
  id: 'home',
  label: 'Home Net',
  outbound: 'TAILSCALE-HOME',
  enable: true,
  colorIndex: 3,
  suffixes: ['home.example'],
);

const _workStatus = MeshStatus(
  id: 'work',
  outbound: 'TAILSCALE-WORK',
  state: MeshState.running,
  name: 'work.ts.net',
  own: MeshPeer(
    id: 'w-me',
    name: 'laptop',
    dnsName: 'laptop.work.ts.net.',
    addrs: ['100.64.1.1'],
  ),
  peers: [
    MeshPeer(
      id: 'w-1',
      name: 'api-box',
      dnsName: 'api.work.ts.net.',
      online: true,
      os: 'linux',
      addrs: ['100.64.1.2'],
    ),
    MeshPeer(
      id: 'w-2',
      name: 'archive',
      dnsName: 'archive.work.ts.net.',
      online: false,
      addrs: ['100.64.1.3'],
    ),
  ],
);

const _homeStatus = MeshStatus(
  id: 'home',
  outbound: 'TAILSCALE-HOME',
  state: MeshState.running,
  name: 'home.example',
  own: MeshPeer(
    id: 'h-me',
    name: 'desk',
    dnsName: 'desk.home.example.',
    addrs: ['100.64.2.1'],
  ),
  peers: [
    MeshPeer(
      id: 'h-1',
      name: 'nas',
      dnsName: 'nas.home.example.',
      online: true,
      exitOption: true,
      os: 'linux',
      addrs: ['100.64.2.2'],
      routes: ['192.168.10.0/24'],
    ),
  ],
);

void main() {
  Future<ProviderContainer> pumpWorkbench(
    WidgetTester tester, {
    required List<Tailscale> accounts,
    Map<String, MeshStatus> statuses = const {},
    Size size = const Size(1080, 900),
    Widget? child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final core = coreMocks();
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        isStartProvider.overrideWithValue(true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        tailscalesSettingProvider.overrideWithBuild((_, _) => accounts),
        for (final entry in statuses.entries)
          tailnetStatusForProvider(
            entry.key,
          ).overrideWith((_) => Stream.value(entry.value)),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: child ?? const TailscaleView(isAndroid: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('workbench switches across all 4 tabs and handles rapid taps', (
    tester,
  ) async {
    await pumpWorkbench(
      tester,
      accounts: const [_workAccount, _homeAccount],
      statuses: const {'work': _workStatus, 'home': _homeStatus},
    );
    expect(find.byType(TailscaleOverviewTab), findsOneWidget);
    expect(find.byTooltip('Add account'), findsOneWidget);

    await tester.tap(find.text('Devices'));
    await tester.pump();
    await tester.tap(find.text('Tunnels'));
    await tester.pump();
    await tester.tap(find.text('Diagnostics'));
    await tester.pumpAndSettle();
    expect(find.byType(TailscaleDiagnosticsTab), findsOneWidget);

    await tester.tap(find.text('Tunnels'));
    await tester.pumpAndSettle();
    expect(find.byType(TailscaleTunnelsTab), findsOneWidget);
    expect(find.byTooltip('Add tunnel'), findsWidgets);

    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.byType(TailscaleDevicesTab), findsOneWidget);
  });

  testWidgets('overview shows summaries, drift fix, and conflict banners', (
    tester,
  ) async {
    final container = await pumpWorkbench(
      tester,
      accounts: [
        _workAccount,
        _homeAccount.copyWith(
          suffixes: const ['old.ts.net'],
          localProxyPort: 10810,
        ),
      ],
      statuses: const {'work': _workStatus, 'home': _homeStatus},
    );
    expect(find.text('2/2 connected'), findsOneWidget);
    expect(find.text('2 online peers'), findsOneWidget);
    expect(find.text('1 active tunnel'), findsOneWidget);
    expect(find.text('127.0.0.1:10810'), findsNWidgets(2));
    expect(find.text('Overlapping domain suffixes'), findsOneWidget);
    expect(find.text('Local port conflict'), findsOneWidget);
    expect(find.text('MagicDNS suffix mismatch'), findsWidgets);

    await tester.tap(find.text('Fix suffix').first);
    await tester.pumpAndSettle();
    expect(
      container
          .read(tailscalesSettingProvider)
          .firstWhere((a) => a.id == 'work')
          .suffixes,
      ['work.ts.net'],
    );
  });

  testWidgets('devices tab filters by account, online, exit, and peer sheet', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpWorkbench(
      tester,
      accounts: const [_workAccount, _homeAccount],
      statuses: const {'work': _workStatus, 'home': _homeStatus},
    );
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();

    expect(find.text('api'), findsOneWidget);
    expect(find.text('archive'), findsOneWidget);
    expect(find.text('nas'), findsOneWidget);

    await tester.tap(find.text('Online only'));
    await tester.pumpAndSettle();
    expect(find.text('archive'), findsNothing);

    await tester.tap(find.text('Exit nodes only'));
    await tester.pumpAndSettle();
    expect(find.text('api'), findsNothing);
    expect(find.text('nas'), findsOneWidget);

    await tester.tap(find.text('nas'));
    await tester.pumpAndSettle();
    expect(find.text('Copy SSH command'), findsOneWidget);
    expect(find.text('Forward port'), findsOneWidget);

    await tester.tap(find.text('Copy SSH command'));
    await tester.pumpAndSettle();
    expect(copied, contains('ssh -o ProxyCommand='));
    expect(copied, contains('nas.home.example'));
  });

  testWidgets('account settings validates suffixes and updates accent color', (
    tester,
  ) async {
    final container = await pumpWorkbench(
      tester,
      accounts: const [_workAccount, _homeAccount],
      statuses: const {'work': _workStatus, 'home': _homeStatus},
      size: const Size(1080, 1800),
      child: const TailscaleAccountView(accountId: 'work', isAndroid: false),
    );
    await tester.ensureVisible(find.text('Domain suffixes'));
    await tester.pumpAndSettle();
    expect(find.text('Accent color'), findsOneWidget);
    expect(find.text('127.0.0.1:10810'), findsOneWidget);

    await tester.tap(find.text('Domain suffixes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'bad');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('valid domain suffixes'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'home.example');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('conflicts with another account'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextFormField), 'work.ts.net');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(
      container
          .read(tailscalesSettingProvider)
          .firstWhere((a) => a.id == 'work')
          .suffixes,
      ['work.ts.net'],
    );
  });
}
