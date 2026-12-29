import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart' show CoreStatus;
import 'package:fl_clash/manager/tailscale_shim_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/tailscale/tailscale_overview_tab.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:prism_ui/prism_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

const _shimPath = '/usr/local/bin/tailscale';
const _officialPath = '/Applications/Tailscale.app/Contents/MacOS/Tailscale';

const _workAccount = Tailscale(
  id: 'work',
  label: 'Work Net',
  outbound: 'TAILSCALE-WORK',
  enable: true,
  colorIndex: 1,
  suffixes: ['work.ts.net'],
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
  ],
);

final class _RealHttpOverrides extends HttpOverrides {}

final class _FakeShimInstaller implements TailscaleShimInstaller {
  _FakeShimInstaller({
    TailscaleShimCheck initial = const TailscaleShimCheck.notInstalled(),
  }) : _current = initial;

  TailscaleShimCheck _current;
  Exception? installError;
  Exception? uninstallError;
  int installCalls = 0;
  int uninstallCalls = 0;

  @override
  Future<TailscaleShimCheck> check() async => _current;

  @override
  Future<TailscaleShimCheck> install({required String appSupportDir}) async {
    installCalls++;
    final error = installError;
    if (error != null) throw error;
    _current = const TailscaleShimCheck(
      status: TailscaleShimStatus.installed,
      installedPaths: [_shimPath],
    );
    return _current;
  }

  @override
  Future<TailscaleShimCheck> uninstall({required String appSupportDir}) async {
    uninstallCalls++;
    final error = uninstallError;
    if (error != null) throw error;
    _current = const TailscaleShimCheck.notInstalled();
    return _current;
  }
}

void main() {
  late Directory tempDir;
  late CoreMocks core;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('flclash-shim-view-');
    await useAppPaths(tempDir);
    core = coreMocks();
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<ProviderContainer> pumpOverview(
    WidgetTester tester, {
    required bool isAndroid,
    required _FakeShimInstaller installer,
    bool isDeveloperBuild = false,
    List<Override> extraOverrides = const [],
  }) async {
    setTestView(tester, const Size(1080, 900));
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        isStartProvider.overrideWithValue(true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        tailscalesSettingProvider.overrideWithBuild((_, _) => const []),
        isDeveloperBuildProvider.overrideWithValue(isDeveloperBuild),
        tailscaleShimInstallerProvider.overrideWithValue(installer),
        ...extraOverrides,
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1080, 900));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: TailscaleOverviewTab(
            isAndroid: isAndroid,
            onAddAccount: () {},
            onOpenAccount: (_) {},
            onOpenStatus: (_) {},
            onSignOut: (_) {},
            onDelete: (_) {},
            onToggleEnable: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<bool> waitForFileExists(
    File file, {
    required bool expected,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (file.existsSync() == expected) return true;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return file.existsSync() == expected;
  }

  Future<({int statusCode, String body})> postCli(
    String endpointContent,
    List<String> args,
  ) async {
    final lines = const LineSplitter().convert(endpointContent);
    final url = Uri.parse(lines[0]);
    final token = lines[1];
    final client = HttpOverrides.runWithHttpOverrides(
      () => HttpClient(),
      _RealHttpOverrides(),
    );
    try {
      final request = await client.postUrl(url);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.write('${args.join('\n')}\n');
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      return (statusCode: response.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  testWidgets('desktop overview installs and removes the CLI shim', (
    tester,
  ) async {
    final installer = _FakeShimInstaller();
    await pumpOverview(tester, isAndroid: false, installer: installer);

    expect(find.text('System CLI'), findsOneWidget);
    expect(find.text('Tailscale CLI shim'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);
    expect(
      find.text(
        'Lets local apps detect this tailnet via standard tailscale commands.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Install'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(installer.installCalls, 1);
    expect(find.text('Installed at $_shimPath'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Tailscale CLI shim installed'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(installer.uninstallCalls, 1);
    expect(find.text('Install'), findsOneWidget);
    expect(find.text('Installed at $_shimPath'), findsNothing);
    expect(find.text('Tailscale CLI shim removed'), findsOneWidget);
  });

  testWidgets('desktop overview shows shadowedByOfficial subtitle', (
    tester,
  ) async {
    final installer = _FakeShimInstaller(
      initial: const TailscaleShimCheck(
        status: TailscaleShimStatus.shadowedByOfficial,
        installedPaths: [_shimPath],
        conflictingPath: _officialPath,
      ),
    );
    await pumpOverview(tester, isAndroid: false, installer: installer);

    expect(
      find.text('Shadowed by existing Tailscale at $_officialPath'),
      findsOneWidget,
    );
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets(
    'desktop overview shows error banner and re-enables button on install failure',
    (tester) async {
      final installer = _FakeShimInstaller()
        ..installError = const MessageException('permission denied');
      await pumpOverview(tester, isAndroid: false, installer: installer);

      await tester.tap(find.text('Install'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(installer.installCalls, 1);
      expect(find.text('permission denied'), findsOneWidget);

      final buttonFinder = find.ancestor(
        of: find.text('Install'),
        matching: find.byType(TonalButton),
      );
      expect(tester.widget<TonalButton>(buttonFinder).onPressed, isNotNull);

      installer.installError = null;
      await tester.tap(find.text('Install'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(installer.installCalls, 2);
      expect(find.text('Installed at $_shimPath'), findsOneWidget);
    },
  );

  testWidgets('mobile overview omits the System CLI section', (tester) async {
    final installer = _FakeShimInstaller();
    await pumpOverview(tester, isAndroid: true, installer: installer);

    expect(find.text('System CLI'), findsNothing);
    expect(find.text('Tailscale CLI shim'), findsNothing);
  });

  testWidgets(
    'developer build disables shim button, shows note, and writes no endpoint',
    (tester) async {
      final installer = _FakeShimInstaller();
      await pumpOverview(
        tester,
        isAndroid: false,
        installer: installer,
        isDeveloperBuild: true,
      );

      expect(
        find.text('Developer builds do not install the system CLI shim.'),
        findsOneWidget,
      );
      final buttonFinder = find.ancestor(
        of: find.text('Install'),
        matching: find.byType(TonalButton),
      );
      expect(tester.widget<TonalButton>(buttonFinder).onPressed, isNull);

      final endpointFile = File(
        p.join(
          tempDir.path,
          tailscaleShimDirName,
          tailscaleShimEndpointFileName,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(core.controller),
          isStartProvider.overrideWithValue(true),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          tailscalesSettingProvider.overrideWithBuild(
            (_, _) => const [_workAccount],
          ),
          isDeveloperBuildProvider.overrideWithValue(true),
          tailscaleShimInstallerProvider.overrideWithValue(installer),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const TailscaleShimManager(child: SizedBox.shrink()),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      expect(endpointFile.existsSync(), isFalse);
    },
  );

  testWidgets(
    'TailscaleShimManager writes endpoint, serves CLI commands, and cleans up on unmount',
    (tester) async {
      when(
        () => core.api.tailnetStatus(id: any(named: 'id')),
      ).thenAnswer((_) async => _workStatus);
      final installer = _FakeShimInstaller();
      final endpointFile = File(
        p.join(
          tempDir.path,
          tailscaleShimDirName,
          tailscaleShimEndpointFileName,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(core.controller),
          isStartProvider.overrideWithValue(true),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          tailscalesSettingProvider.overrideWithBuild(
            (_, _) => const [_workAccount],
          ),
          isDeveloperBuildProvider.overrideWithValue(false),
          tailscaleShimInstallerProvider.overrideWithValue(installer),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const TailscaleShimManager(child: SizedBox.shrink()),
          ),
        );
        final created = await waitForFileExists(endpointFile, expected: true);
        expect(created, isTrue);

        final content = await endpointFile.readAsString();
        final statusResp = await postCli(content, ['status', '--json']);
        expect(statusResp.statusCode, 200);
        final payload = jsonDecode(statusResp.body) as Map<String, Object?>;
        expect(payload['BackendState'], 'Running');
        expect(payload['MagicDNSSuffix'], 'work.ts.net');
        expect(payload['TailscaleIPs'], ['100.64.1.1']);
        final peers = payload['Peer']! as Map<String, Object?>;
        expect(peers.containsKey('w-1'), isTrue);

        final ipResp = await postCli(content, ['ip', '-4']);
        expect(ipResp.statusCode, 200);
        expect(ipResp.body.trim(), '100.64.1.1');

        await tester.pumpWidget(const SizedBox.shrink());
        final removed = await waitForFileExists(endpointFile, expected: false);
        expect(removed, isTrue);
      });
    },
  );
}
