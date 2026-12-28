import 'package:fl_clash/common/app_proxy/running_processes.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/mapping.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/app_proxy/app_proxy_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _NoOpAppProxyAction extends AppProxyAction {
  @override
  Future<bool> save(AppProxyProps next) async {
    ref.read(appProxySettingProvider.notifier).value = next;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'effectiveConfigOf forces findProcessMode always when appProxyActive',
    () {
      const base = PatchClashConfig(findProcessMode: FindProcessMode.strict);
      final off = effectiveConfigOf(
        base,
        trafficStatistics: false,
        tunAllowed: true,
        developerBuild: false,
        appProxyActive: false,
      );
      final on = effectiveConfigOf(
        base,
        trafficStatistics: false,
        tunAllowed: true,
        developerBuild: false,
        appProxyActive: true,
      );
      expect(off.findProcessMode, FindProcessMode.strict);
      expect(on.findProcessMode, FindProcessMode.always);
    },
  );

  testWidgets(
    'running apps picker marks path-bearing process already added for processName rules',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      loadAppLocalizations(const Locale('en'));

      const profile = Profile(
        id: 1,
        label: 'Primary',
        autoUpdateDuration: Duration.zero,
      );
      const initial = AppProxyProps(
        mode: AppProxyMode.rules,
        globalScope: AppProxyScope(
          rules: [
            AppProxyRule(
              id: 'r-name',
              appKey: 'curl',
              label: 'curl',
              matchMode: AppProxyMatchMode.processName,
            ),
            AppProxyRule(
              id: 'r-bundle',
              appKey: 'Slack.app',
              label: 'Slack',
              matchMode: AppProxyMatchMode.processName,
            ),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles(const [profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          appProxySettingProvider.overrideWithBuild((_, _) => initial),
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => const PatchClashConfig(mode: Mode.rule),
          ),
          appProxyCatalogsProvider.overrideWith(
            (_) async => const [
              ProfileTargetCatalog(
                profileId: 1,
                label: 'Primary',
                type: ProfileType.file,
                groups: {'Proxy': 'select'},
              ),
            ],
          ),
          packageIconSourceProvider.overrideWithValue(null),
          appProxyActionProvider.overrideWith(_NoOpAppProxyAction.new),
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
              isAndroid: false,
              loadProcesses: () async => const [
                RunningProcessInfo(name: 'curl', path: '/usr/bin/curl'),
                RunningProcessInfo(
                  name: 'Slack',
                  path: '/Applications/Slack.app/Contents/MacOS/Slack',
                ),
                RunningProcessInfo(name: 'chrome.exe', path: r'D:\chrome.exe'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l = currentAppLocalizations;
      await tester.tap(find.byTooltip(l.appProxyAddRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.appProxyAddFromRunning).last);
      await tester.pumpAndSettle();

      expect(find.text(l.appProxyAlreadyAdded), findsNWidgets(2));

      await tester.tap(find.byTooltip(l.intelligentSelected));
      await tester.pumpAndSettle();
      expect(find.byTooltip('${l.add} (1)'), findsOneWidget);
    },
  );

  Future<ProviderContainer> pumpPickerView(
    WidgetTester tester, {
    required List<RunningProcessInfo> processes,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    loadAppLocalizations(const Locale('en'));

    const profile = Profile(
      id: 1,
      label: 'Primary',
      autoUpdateDuration: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles(const [profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        appProxySettingProvider.overrideWithBuild(
          (_, _) => const AppProxyProps(mode: AppProxyMode.rules),
        ),
        patchClashConfigProvider.overrideWithBuild(
          (_, _) => const PatchClashConfig(mode: Mode.rule),
        ),
        appProxyCatalogsProvider.overrideWith(
          (_) async => const [
            ProfileTargetCatalog(
              profileId: 1,
              label: 'Primary',
              type: ProfileType.file,
              groups: {'Proxy': 'select'},
            ),
          ],
        ),
        packageIconSourceProvider.overrideWithValue(null),
        appProxyActionProvider.overrideWith(_NoOpAppProxyAction.new),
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
            isAndroid: false,
            loadProcesses: () async => processes,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'batch picker applies unified route mode and processName match mode',
    (tester) async {
      final container = await pumpPickerView(
        tester,
        processes: const [
          RunningProcessInfo(name: 'curl', path: '/usr/bin/curl'),
          RunningProcessInfo(
            name: 'Slack',
            path: '/Applications/Slack.app/Contents/MacOS/Slack',
          ),
        ],
      );
      final l = currentAppLocalizations;
      await tester.tap(find.byTooltip(l.appProxyAddRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.appProxyAddFromRunning).last);
      await tester.pumpAndSettle();

      expect(find.text(l.appProxyRouteMode), findsNothing);
      await tester.tap(find.text(l.appProxyNewRuleTarget));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proxy').last);
      await tester.pumpAndSettle();

      expect(find.text(l.appProxyRouteMode), findsOneWidget);
      await tester.tap(find.text(l.appProxyRouteMode));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.appProxyForceOutbound).last);
      await tester.pumpAndSettle();

      await tester.tap(find.text(l.appProxyMatchMode));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.appProxyProcessName).last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('curl'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Slack'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('${l.add} (2)'));
      await tester.pumpAndSettle();

      final rules = container.read(appProxySettingProvider).globalScope.rules;
      expect(rules, hasLength(2));
      for (final rule in rules) {
        expect(rule.routeMode, AppProxyRouteMode.forceOutbound);
        expect(rule.matchMode, AppProxyMatchMode.processName);
        expect(rule.target, AppProxyTarget.group('Proxy', profileId: 1));
      }
      final curl = rules.firstWhere((r) => r.appKey == 'curl');
      expect(curl.label, 'curl');
      final slack = rules.firstWhere((r) => r.appKey == 'Slack.app');
      expect(slack.label, 'Slack');
    },
  );

  testWidgets('batch picker directoryImage match mode uses parent directory', (
    tester,
  ) async {
    final container = await pumpPickerView(
      tester,
      processes: const [
        RunningProcessInfo(name: 'tool', path: '/opt/mytool/bin/tool'),
      ],
    );
    final l = currentAppLocalizations;
    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyAddFromRunning).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.appProxyMatchMode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyDirectoryImage).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('tool'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('${l.add} (1)'));
    await tester.pumpAndSettle();

    final rule = container
        .read(appProxySettingProvider)
        .globalScope
        .rules
        .single;
    expect(rule.matchMode, AppProxyMatchMode.directoryImage);
    expect(rule.matchDirectory, '/opt/mytool/bin');
  });

  test('pinUnboundTargetsTo pins legacy group and node targets cleanly', () {
    final alreadyBound = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        rules: [
          AppProxyRule(
            id: 'bound',
            appKey: 'a.exe',
            target: AppProxyTarget.group('Proxy', profileId: 2),
          ),
          const AppProxyRule(
            id: 'direct',
            appKey: 'b.exe',
            target: AppProxyTarget.directTarget,
          ),
        ],
      ),
    );
    expect(
      identical(alreadyBound.pinUnboundTargetsTo(1), alreadyBound),
      isTrue,
    );

    final unbound = AppProxyProps(
      mode: AppProxyMode.rules,
      globalScope: AppProxyScope(
        defaultOutbound: AppProxyDefaultOutbound(
          target: AppProxyTarget.group('DefaultGrp'),
        ),
        rules: [
          AppProxyRule(
            id: 'g',
            appKey: 'c.exe',
            target: AppProxyTarget.group('Grp'),
            customRules: [
              AppProxyCustomRule(
                kind: AppProxyCustomRuleKind.domain,
                value: 'example.com',
                target: AppProxyTarget.node('NodeA'),
              ),
              const AppProxyCustomRule(
                kind: AppProxyCustomRuleKind.domain,
                value: 'direct.com',
                target: AppProxyTarget.followTarget,
              ),
            ],
          ),
          AppProxyRule(
            id: 'other',
            appKey: 'd.exe',
            target: AppProxyTarget.node('NodeB', profileId: 2),
          ),
        ],
      ),
      profileScopes: {
        '1': AppProxyScope(
          rules: [
            AppProxyRule(
              id: 'scoped',
              appKey: 'e.exe',
              target: AppProxyTarget.node('ScopedNode'),
            ),
          ],
        ),
      },
    );

    final pinned = unbound.pinUnboundTargetsTo(1);
    expect(
      pinned.globalScope.defaultOutbound.target,
      AppProxyTarget.group('DefaultGrp', profileId: 1),
    );
    final rules = pinned.globalScope.rules;
    expect(rules[0].target, AppProxyTarget.group('Grp', profileId: 1));
    expect(
      rules[0].customRules[0].target,
      AppProxyTarget.node('NodeA', profileId: 1),
    );
    expect(rules[0].customRules[1].target, AppProxyTarget.followTarget);
    expect(rules[1].target, AppProxyTarget.node('NodeB', profileId: 2));
    expect(
      pinned.profileScopes['1']!.rules.single.target,
      AppProxyTarget.node('ScopedNode', profileId: 1),
    );
  });

  testWidgets('target picker allows pinning entire active subscription', (
    tester,
  ) async {
    final container = await pumpPickerView(
      tester,
      processes: const [
        RunningProcessInfo(name: 'curl', path: '/usr/bin/curl'),
      ],
    );
    final l = currentAppLocalizations;
    await tester.tap(find.byTooltip(l.appProxyAddRule));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.appProxyAddFromRunning).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.appProxyNewRuleTarget));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyUseEntireSubscription), findsOneWidget);
    await tester.tap(find.text(l.appProxyUseEntireSubscription));
    await tester.pumpAndSettle();
    expect(find.text(l.appProxyRouteMode), findsNothing);

    await tester.tap(find.text('curl'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('${l.add} (1)'));
    await tester.pumpAndSettle();

    final rule = container
        .read(appProxySettingProvider)
        .globalScope
        .rules
        .single;
    expect(rule.target, AppProxyTarget.profile(1, name: 'Primary'));
  });
}
