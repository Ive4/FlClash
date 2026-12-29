import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/common/tray.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:native/tray.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/fake_tray_host.dart';
import '../helpers/test_profiles.dart';

const _group = Group(
  name: 'Proxy',
  type: GroupType.Selector,
  all: [
    Proxy(name: 'Alpha', type: 'Direct'),
    Proxy(name: 'Beta', type: 'Direct'),
  ],
);

class _FakeWindowPort implements WindowPort {
  int shows = 0;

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
  Future<void> hide() async {}

  @override
  Future<void> toggle() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> releaseSurface() async {}

  @override
  Future<void> restoreSurface() async {}

  @override
  void forceExit() {}
}

class _RecordingProfilesAction extends ProfilesAction {
  final List<int> updatedIds = [];
  int updateAllCalls = 0;

  @override
  void build() {}

  @override
  Future<void> updateProfile(Profile profile, {bool ifMissing = false}) async {
    updatedIds.add(profile.id);
  }

  @override
  Future<void> updateProfiles() async {
    updateAllCalls++;
  }
}

class _RecordingAppProxyAction extends AppProxyAction {
  final List<AppProxyProps> saved = [];

  @override
  void build() {}

  @override
  Future<bool> save(AppProxyProps next) async {
    saved.add(next);
    ref.read(appProxySettingProvider.notifier).value = next;
    return true;
  }
}

class _RecordingCoreAction extends CoreAction {
  int restartCalls = 0;

  @override
  void build() {}

  @override
  Future<bool> restartCore() async {
    restartCalls++;
    return true;
  }
}

TrayItem? _findItem(List<TrayItem> items, String label) {
  for (final item in items) {
    if (item.label == label) {
      return item;
    }
    if (item.kind == TrayItemKind.submenu) {
      final nested = _findItem(item.items, label);
      if (nested != null) {
        return nested;
      }
    }
  }
  return null;
}

TrayItem _topItem(TrayContent content, String label) =>
    content.menu.firstWhere((item) => item.label == label);

Future<void> _select(FakeTrayHost host, TrayItem item) async {
  host.emit(TraySignalKind.itemSelected, item.id);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTrayHost host;
  late _FakeWindowPort window;
  late CoreMocks mocks;
  late _RecordingProfilesAction profilesAction;
  late _RecordingAppProxyAction appProxyAction;
  late _RecordingCoreAction coreAction;
  late ProviderContainer container;

  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
  });

  setUp(() {
    host = FakeTrayHost();
    window = _FakeWindowPort();
    windowPort = window;
    mocks = coreMocks();
    when(() => mocks.api.closeConnections()).thenAnswer((_) async {});
    profilesAction = _RecordingProfilesAction();
    appProxyAction = _RecordingAppProxyAction();
    coreAction = _RecordingCoreAction();
    Tray.instance.resetForTesting(host);
  });

  tearDown(() {
    windowPort = null;
    debugDefaultTargetPlatformOverride = null;
    container.dispose();
  });

  void createContainer({
    List<Profile> profiles = const [],
    int? currentProfileId,
    AppProxyProps appProxy = const AppProxyProps(),
    bool allowLan = false,
  }) {
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(() => TestProfiles(profiles)),
        currentProfileIdProvider.overrideWithBuild((_, _) => currentProfileId),
        profilesActionProvider.overrideWith(() => profilesAction),
        appProxyActionProvider.overrideWith(() => appProxyAction),
        coreActionProvider.overrideWith(() => coreAction),
        trayDelaysProvider.overrideWithValue(
          const TrayDelays(
            urlOf: {'Proxy': 'https://probe.test'},
            byUrl: {
              'https://probe.test': {'Alpha': 88, 'Beta': -1},
            },
          ),
        ),
      ],
    );
    container.listen(currentProfileIdProvider, (_, _) {});
    container.listen(appProxySettingProvider, (_, _) {});
    container.listen(patchClashConfigProvider, (_, _) {});
    container.read(appProxySettingProvider.notifier).value = appProxy;
    container
        .read(patchClashConfigProvider.notifier)
        .update((s) => s.copyWith(allowLan: allowLan));
  }

  Future<TrayContent> render(
    AppTray tray, {
    bool isStart = true,
    List<Group> groups = const [_group],
    Map<String, String> selectedNames = const {'Proxy': 'Alpha'},
  }) async {
    final extras = container.read(trayExtrasProvider);
    await tray.update(
      trayState: TrayState(
        mode: Mode.rule,
        port: 7890,
        autoLaunch: false,
        systemProxy: false,
        tunEnable: false,
        tunActive: false,
        isStart: isStart,
        groups: groups,
        selectedNames: selectedNames,
        trayDisplayMode: TrayDisplayMode.iconOnly,
        developerBuild: false,
        extras: extras,
      ),
      traffic: const Traffic(),
      read: container.read,
    );
    return host.lastShown!;
  }

  for (final (name, isMacOS, isWindows, target) in [
    ('Windows', false, true, TargetPlatform.windows),
    ('Linux', false, false, TargetPlatform.linux),
    ('macOS', true, false, TargetPlatform.macOS),
  ]) {
    test('renders groups, delays and delay test on $name', () async {
      debugDefaultTargetPlatformOverride = target;
      createContainer();
      final tray = AppTray.forPlatform(isMacOS: isMacOS, isWindows: isWindows);

      final content = await render(tray);
      final proxiesMenu = _topItem(content, currentAppLocalizations.proxies);
      final submenu = _findItem(proxiesMenu.items, 'Proxy')!;
      expect(submenu.kind, TrayItemKind.submenu);
      expect(submenu.detail, '88');
      expect(submenu.items.map((item) => item.detail), [
        '88',
        currentAppLocalizations.timeout,
      ]);
      expect(
        _findItem(proxiesMenu.items, HotAction.delayTest.label),
        isNotNull,
      );
    });
  }

  test('hides profiles submenu when there are no profiles', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    createContainer();
    final tray = AppTray.forPlatform(isMacOS: false, isWindows: true);

    final content = await render(tray);
    expect(
      content.menu.where(
        (item) => item.label == currentAppLocalizations.profiles,
      ),
      isEmpty,
    );
  });

  test('profiles submenu switches, updates remote and opens page', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final remote = Profile.normal(
      label: 'Remote',
      url: 'https://example.com/sub.yaml',
    );
    final local = Profile.normal(label: 'Local');
    createContainer(profiles: [remote, local], currentProfileId: remote.id);
    final tray = AppTray.forPlatform(isMacOS: false, isWindows: false);
    final l = currentAppLocalizations;

    final remoteContent = await render(tray);
    final remoteMenu = _topItem(remoteContent, l.profiles);
    expect(remoteMenu.detail, 'Remote');
    expect(_findItem(remoteMenu.items, 'Remote')?.checked, isTrue);
    expect(_findItem(remoteMenu.items, 'Local')?.checked, isFalse);
    expect(_findItem(remoteMenu.items, l.update), isNotNull);
    expect(_findItem(remoteMenu.items, l.updateAllProfiles), isNotNull);

    await _select(host, _findItem(remoteMenu.items, l.update)!);
    await _select(host, _findItem(remoteMenu.items, l.updateAllProfiles)!);
    await _select(host, _findItem(remoteMenu.items, 'Local')!);
    expect(profilesAction.updatedIds, [remote.id]);
    expect(profilesAction.updateAllCalls, 1);
    expect(container.read(currentProfileIdProvider), local.id);

    final localContent = await render(tray);
    final localMenu = _topItem(localContent, l.profiles);
    expect(localMenu.detail, 'Local');
    expect(_findItem(localMenu.items, l.update), isNull);
    expect(_findItem(localMenu.items, l.updateAllProfiles), isNotNull);

    await _select(host, localMenu.items.last);
    expect(window.shows, 1);
    expect(container.read(currentPageLabelProvider), PageLabel.profiles);
  });

  test('profiles submenu hides remote actions when all are local', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final local = Profile.normal(label: 'OnlyLocal');
    createContainer(profiles: [local], currentProfileId: local.id);
    final tray = AppTray.forPlatform(isMacOS: false, isWindows: true);
    final l = currentAppLocalizations;

    final content = await render(tray);
    final menu = _topItem(content, l.profiles);
    expect(_findItem(menu.items, l.update), isNull);
    expect(_findItem(menu.items, l.updateAllProfiles), isNull);
  });

  test(
    'app proxy submenu formats count, switches mode and opens tools',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      const rules = [
        AppProxyRule(id: '1', appKey: 'curl.exe', enabled: true),
        AppProxyRule(id: '2', appKey: 'git.exe', enabled: false),
        AppProxyRule(id: '3', appKey: 'node.exe', enabled: true),
      ];
      createContainer(
        appProxy: const AppProxyProps(
          mode: AppProxyMode.off,
          globalScope: AppProxyScope(rules: rules),
        ),
      );
      final tray = AppTray.forPlatform(isMacOS: false, isWindows: true);
      final l = currentAppLocalizations;

      final offMenu = _topItem(await render(tray), l.appProxy);
      expect(offMenu.detail, l.appProxyOff);

      await _select(host, _findItem(offMenu.items, l.appProxyWhitelist)!);
      expect(appProxyAction.saved, hasLength(1));
      expect(appProxyAction.saved.single.mode, AppProxyMode.whitelist);

      final activeMenu = _topItem(await render(tray), l.appProxy);
      expect(activeMenu.detail, '${l.appProxyWhitelist} (2)');
      expect(_findItem(activeMenu.items, l.appProxyWhitelist)?.checked, isTrue);

      await _select(host, _findItem(activeMenu.items, l.appProxy)!);
      expect(window.shows, 1);
      expect(container.read(currentPageLabelProvider), PageLabel.appProxy);
    },
  );

  test(
    'runtime extras appear inside More when running and invoke actions',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      createContainer(allowLan: true);
      final tray = AppTray.forPlatform(isMacOS: false, isWindows: true);
      final l = currentAppLocalizations;

      final stopped = await render(tray, isStart: false);
      final stoppedMore = _topItem(stopped, l.more);
      expect(
        stopped.menu.map((item) => item.label),
        isNot(contains(l.allowLan)),
      );
      expect(_findItem(stoppedMore.items, l.closeActiveConnections), isNull);
      expect(_findItem(stoppedMore.items, l.restartCore), isNull);
      expect(_findItem(stoppedMore.items, l.copyEnvVar), isNotNull);

      final running = await render(tray, isStart: true);
      final runningMore = _topItem(running, l.more);
      expect(_findItem(runningMore.items, l.allowLan), isNull);

      await _select(
        host,
        _findItem(runningMore.items, l.closeActiveConnections)!,
      );
      await _select(host, _findItem(runningMore.items, l.restartCore)!);

      verify(() => mocks.api.closeConnections()).called(1);
      expect(coreAction.restartCalls, 1);
    },
  );

  test('trayExtras computes equality cleanly', () {
    const a = TrayExtras(
      profiles: [TrayProfileSummary(id: 1, label: 'P1', isRemote: true)],
      currentProfileId: 1,
      appProxyMode: AppProxyMode.rules,
      appProxyRuleCount: 3,
      allowLan: true,
    );
    const b = TrayExtras(
      profiles: [TrayProfileSummary(id: 1, label: 'P1', isRemote: true)],
      currentProfileId: 1,
      appProxyMode: AppProxyMode.rules,
      appProxyRuleCount: 3,
      allowLan: true,
    );
    const c = TrayExtras(
      profiles: [TrayProfileSummary(id: 2, label: 'P2', isRemote: false)],
      currentProfileId: 2,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
  });
}
