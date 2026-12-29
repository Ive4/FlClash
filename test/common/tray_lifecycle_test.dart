import 'dart:io';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/tray.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:native/tray.dart';

import '../helpers/fake_tray_host.dart';
import '../helpers/test_profiles.dart';

TrayState _trayState({
  bool isStart = false,
  bool showTrayIcon = true,
  TrayDisplayMode trayDisplayMode = TrayDisplayMode.iconOnly,
}) {
  return TrayState(
    mode: Mode.rule,
    port: 7890,
    autoLaunch: false,
    systemProxy: false,
    tunEnable: false,
    tunActive: false,
    isStart: isStart,
    groups: const [],
    trayDisplayMode: trayDisplayMode,
    showTrayIcon: showTrayIcon,
    developerBuild: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTrayHost host;
  late ProviderContainer container;

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    host = FakeTrayHost();
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    Tray.instance.resetForTesting(host);
  });

  tearDown(() {
    container.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'TUN failure keeps the menu checked but changes the color icon',
    () async {
      final tray = AppTray.forPlatform(isMacOS: true, isWindows: false);
      container.read(runTimeProvider.notifier).value = 1;
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(monochromeTrayIcon: false));
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: true));

      Future<void> expectIcon(int status) async {
        await tray.update(
          trayState: container.read(trayStateProvider),
          traffic: const Traffic(),
          read: container.read,
        );
        final content = host.lastShown!;
        final tun = content.menu.singleWhere(
          (item) => item.label == currentAppLocalizations.tun,
        );
        expect(tun.checked, isTrue);
        expect(
          content.image.pngs.first,
          File('assets/images/tray/unix/status_$status.png').readAsBytesSync(),
        );
      }

      await expectIcon(3);
      container.read(tunAuthorizationStateProvider.notifier).value =
          const TunDisabled();
      await expectIcon(2);
    },
  );

  test('shutdown stops any later update from resurrecting the tray', () async {
    final tray = AppTray.forPlatform(isMacOS: false, isWindows: false);
    await tray.update(
      trayState: _trayState(),
      traffic: const Traffic(),
      read: container.read,
    );
    expect(host.shown, hasLength(1));

    await tray.shutdown();
    expect(host.hideCount, 1);

    host.clear();
    await tray.update(
      trayState: _trayState(isStart: true),
      traffic: const Traffic(),
      read: container.read,
    );
    await tray.updateTitle(showTrayTitle: true, traffic: const Traffic());

    expect(host.callCount, 0);
  });

  test('macOS shutdown leaves the status item to the process', () async {
    final tray = AppTray.forPlatform(isMacOS: true, isWindows: false);
    await tray.update(
      trayState: _trayState(),
      traffic: const Traffic(),
      read: container.read,
    );

    await tray.shutdown();
    expect(host.hideCount, 0);

    host.clear();
    await tray.update(
      trayState: _trayState(isStart: true),
      traffic: const Traffic(),
      read: container.read,
    );

    expect(host.callCount, 0);
  });

  test('hiding tray icon hides status item and suppresses titles', () async {
    final tray = AppTray.forPlatform(isMacOS: true, isWindows: false);
    await tray.update(
      trayState: _trayState(showTrayIcon: true),
      traffic: const Traffic(),
      read: container.read,
    );
    expect(host.shown, hasLength(1));

    await tray.update(
      trayState: _trayState(showTrayIcon: false),
      traffic: const Traffic(),
      read: container.read,
    );
    expect(host.hideCount, 1);

    host.clear();
    await tray.updateTitle(showTrayTitle: true, traffic: const Traffic());
    expect(host.titles, isEmpty);
  });

  test('macOS tray display modes update icon and title properly', () async {
    final tray = AppTray.forPlatform(isMacOS: true, isWindows: false);
    const traffic = Traffic(up: 1024, down: 2048);

    await tray.update(
      trayState: _trayState(trayDisplayMode: TrayDisplayMode.iconAndSpeed),
      traffic: traffic,
      read: container.read,
    );
    expect(host.lastShown!.image.size, 18);
    expect(host.lastShown!.image.pngs, isNotEmpty);
    expect(host.lastShown!.title, traffic.trayTitle);

    await tray.update(
      trayState: _trayState(trayDisplayMode: TrayDisplayMode.iconOnly),
      traffic: traffic,
      read: container.read,
    );
    expect(host.lastShown!.image.size, 18);
    expect(host.lastShown!.image.pngs, isNotEmpty);
    expect(host.titles.last, isEmpty);

    host.clear();
    await tray.update(
      trayState: _trayState(trayDisplayMode: TrayDisplayMode.speedOnly),
      traffic: traffic,
      read: container.read,
    );
    expect(host.titles, [traffic.trayTitle]);
    expect(host.lastShown!.image.size, 0);
    expect(host.lastShown!.image.pngs, isEmpty);
    expect(host.lastShown!.title, traffic.trayTitle);

    host.clear();
    await tray.update(
      trayState: _trayState(trayDisplayMode: TrayDisplayMode.iconOnly),
      traffic: traffic,
      read: container.read,
    );
    expect(host.lastShown!.image.size, 18);
    expect(host.lastShown!.image.pngs, isNotEmpty);
    expect(host.titles, ['']);
  });

  test('non-macOS always sends the icon even in speedOnly mode', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final tray = AppTray.forPlatform(isMacOS: false, isWindows: false);

    await tray.update(
      trayState: _trayState(trayDisplayMode: TrayDisplayMode.speedOnly),
      traffic: const Traffic(up: 1024, down: 2048),
      read: container.read,
    );
    expect(host.lastShown!.image.size, 16);
    expect(host.lastShown!.image.path, contains('status_1.png'));
    expect(host.titles, isEmpty);
  });

  test('AppSettingProps migrates legacy showTrayTitle values', () {
    expect(
      AppSettingProps.fromJson({}).trayDisplayMode,
      TrayDisplayMode.iconAndSpeed,
    );
    expect(
      AppSettingProps.fromJson({'showTrayTitle': false}).trayDisplayMode,
      TrayDisplayMode.iconOnly,
    );
    expect(
      AppSettingProps.fromJson({'showTrayTitle': true}).trayDisplayMode,
      TrayDisplayMode.iconAndSpeed,
    );
    expect(
      AppSettingProps.fromJson({
        'showTrayTitle': false,
        'trayDisplayMode': 'speedOnly',
      }).trayDisplayMode,
      TrayDisplayMode.speedOnly,
    );
  });
}
