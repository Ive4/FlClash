import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/ios/core.dart';
import 'package:fl_clash/core/ios/vpn_bridge.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/plugins/wifi_ssid.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:native/native.dart' as native;
import 'package:path/path.dart' as p;

import '../test/helpers/host_scaffold.dart';
import '../test/helpers/test_app.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late IosVpnBridge bridge;
  late String sharedPath;
  late int sdkInt;

  setUpAll(() async {
    bridge = IosVpnBridge();
    sharedPath = (await bridge.getSharedContainerPath()) ?? '';
    if (sharedPath.isNotEmpty) {
      AppPath.setSupportDirectoryOverride(() async => Directory(sharedPath));
    }
    loadAppLocalizations(const Locale('en'));
    await native.RustLib.init();
    sdkInt = await system.init(() => app!.getDeviceInfo());
  });

  tearDownAll(() async {
    await bridge.dispose();
  });

  test('reports iOS platform identity and loads native Rust FFI', () async {
    expect(Platform.isIOS, isTrue);
    expect(system.isIOS, isTrue);
    expect(system.isMobile, isTrue);
    expect(SupportPlatform.currentPlatform, SupportPlatform.IOS);
    expect(await native.osMajorVersion(), greaterThanOrEqualTo(0));
  });

  test('Swift platform plugins respond on iOS Simulator', () async {
    final deviceInfo = await app!.getDeviceInfo();
    expect(deviceInfo.sdkInt, greaterThanOrEqualTo(15));
    expect(deviceInfo.isTelevision, isFalse);

    final names = await app!.getDeviceNames();
    expect(names, isNotEmpty);

    expect(sharedPath, isNotEmpty);
    final homeDir = Directory(sharedPath);
    expect(homeDir.existsSync(), isTrue);

    const marker = 'ios-sim-e2e-check';
    await bridge.logDiagnostic(marker);
    final diag = await bridge.exportDiagnostics();
    expect(diag, contains(marker));

    final vpnStatus = await bridge.getVpnStatus();
    expect(vpnStatus.running, isFalse);

    final permission = await wifiSsidManager.checkPermission();
    expect(permission, isNotNull);
  });

  test(
    'starts real libconcord_ios.a core over concord-ipc/1 and runs proxy-only lifecycle',
    () async {
      final ios = iosCore;
      expect(ios, isNotNull);

      final startResult = await coreController.start();
      expect(startResult.outcome, isNot(equals(CoreLifecycleOutcome.superseded)));
      expect(ios!.vpnRunning, isFalse);

      await coreController.init(sdkInt);

      final caps = await coreController.api.capabilities();
      expect(caps.implementation, isNotEmpty);
      expect(caps.features.mitm, isFalse);

      final profilePath = p.join(
        await appPath.homeDirPath,
        'ios_sim_test_profile.yaml',
      );
      final profileFile = File(profilePath);
      await profileFile.writeAsString(
        'mixed-port: 0\n'
        'mode: rule\n'
        'proxies: []\n'
        'proxy-groups: []\n'
        'rules:\n'
        '  - MATCH,DIRECT\n',
      );
      try {
        final issue = await coreController.validateConfig(profilePath);
        expect(issue, isNull);
      } finally {
        if (profileFile.existsSync()) {
          await profileFile.delete();
        }
      }

      const proxyOnly = VpnOptions(
        enable: false,
        port: 0,
        ipv6: false,
        dnsHijacking: false,
        accessControlProps: AccessControlProps(),
        allowBypass: false,
        systemProxy: false,
        bypassDomain: [],
      );
      await ios.startVpn(proxyOnly);
      expect(ios.vpnRunning, isFalse);

      final stats = await coreController.api.stats();
      expect(stats.rss, greaterThanOrEqualTo(0));
      await coreController.api.releaseMemory();
      await ios.stopVpn();

      final status = await coreController.api.engineStatus();
      expect(status.state, isNot(equals(EngineState.running)));
    },
  );

  AppState testAppState() => AppState(
    brightness: Brightness.light,
    version: sdkInt,
    viewSize: const Size(393, 852),
    requests: ConnectionLog(maxRequestsLength),
    logs: FixedList(maxLogsLength),
    traffics: FixedList(trafficSampleLength),
    totalTraffic: const Traffic(),
    systemUiOverlayStyle: const SystemUiOverlayStyle(),
  );

  testWidgets('ToolsView hides Android/OHOS access control on iOS', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        ...buildAppStateOverrides(testAppState()),
        ...buildConfigOverrides(const Config(themeProps: ThemeProps())),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: ToolsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ToolsView), findsOneWidget);
    expect(find.text(currentAppLocalizations.accessControl), findsNothing);
  });

  testWidgets('NetworkListView shows VPN and hides AllowBypass on iOS', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        ...buildAppStateOverrides(testAppState()),
        ...buildConfigOverrides(const Config(themeProps: ThemeProps())),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: HostScaffold(body: NetworkListView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NetworkListView), findsOneWidget);
    expect(find.text('VPN'), findsWidgets);
    expect(find.text(currentAppLocalizations.allowBypass), findsNothing);
  });
}
