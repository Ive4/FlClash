import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/app_proxy/app_proxy_fingerprint.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/database.dart';
import '../helpers/preferences.dart';
import '../helpers/test_profiles.dart';

class _NoopSetupAction extends SetupAction {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;

  setUpAll(() async {
    await mockPreferences({'version': 1});
    loadAppLocalizations(const Locale('en'));
    home = Directory.systemTemp.createTempSync('flclash-app-proxy-test-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() {
    useTestDatabase();
  });

  group('Config JSON round-trip', () {
    test('round-trips default and populated appProxyProps', () {
      const defaults = Config(themeProps: defaultThemeProps);
      final encodedDefault =
          jsonDecode(jsonEncode(defaults.toJson())) as Map<String, Object?>;
      expect(
        Config.fromJson(encodedDefault).appProxyProps,
        defaultAppProxyProps,
      );

      final populated = defaults.copyWith(
        appProxyProps: AppProxyProps(
          mode: AppProxyMode.rules,
          globalScope: AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'r1',
                appKey: 'code.exe',
                label: 'VS Code',
                matchMode: AppProxyMatchMode.directoryImage,
                matchDirectory: r'C:\Apps\VSCode',
                target: AppProxyTarget.node(
                  'US',
                  profileId: 2,
                  fingerprint: 'fp',
                ),
                routeMode: AppProxyRouteMode.forceOutbound,
                udp: false,
              ),
            ],
            defaultOutbound: const AppProxyDefaultOutbound(
              target: AppProxyTarget.directTarget,
            ),
          ),
          profileScopes: {
            '1': const AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 'p1',
                  appKey: 'com.example.mail',
                  matchMode: AppProxyMatchMode.packageName,
                  target: AppProxyTarget.rejectTarget,
                ),
              ],
            ),
          },
        ),
      );
      final encoded =
          jsonDecode(jsonEncode(populated.toJson())) as Map<String, Object?>;
      expect(Config.fromJson(encoded).appProxyProps, populated.appProxyProps);
    });

    test('legacy JSON missing appProxyProps defaults cleanly', () {
      const defaults = Config(themeProps: defaultThemeProps);
      final json =
          (jsonDecode(jsonEncode(defaults.toJson())) as Map<String, Object?>)
            ..remove('appProxyProps');
      expect(Config.fromJson(json).appProxyProps, defaultAppProxyProps);
    });
  });

  group('AppProxyPropsExt', () {
    test('scopeOf, withScope, and withoutProfile manage scoped entries', () {
      const globalScope = AppProxyScope(
        rules: [AppProxyRule(id: 'g1', appKey: 'a.exe')],
      );
      const profileScope = AppProxyScope(
        rules: [AppProxyRule(id: 'p1', appKey: 'b.exe')],
      );
      final props = defaultAppProxyProps
          .withScope(null, globalScope)
          .withScope(7, profileScope);
      expect(props.scopeOf(null), globalScope);
      expect(props.scopeOf(7), profileScope);
      expect(props.scopeOf(99), const AppProxyScope());

      expect(props.withScope(7, const AppProxyScope()).profileScopes, isEmpty);
      expect(props.withoutProfile(7).profileScopes, isEmpty);
      expect(identical(props.withoutProfile(99), props), isTrue);
    });

    test('effectiveRulesFor merges global precedence and platform filter', () {
      const props = AppProxyProps(
        mode: AppProxyMode.rules,
        globalScope: AppProxyScope(
          rules: [
            AppProxyRule(id: 'g-desk', appKey: 'App.exe', label: 'Global'),
            AppProxyRule(
              id: 'g-and',
              appKey: 'com.example.app',
              matchMode: AppProxyMatchMode.packageName,
            ),
          ],
        ),
        profileScopes: {
          '1': AppProxyScope(
            rules: [
              AppProxyRule(id: 's-desk', appKey: 'app.exe', label: 'Sub'),
              AppProxyRule(id: 's-other', appKey: 'other.exe'),
            ],
          ),
        },
      );
      final desktop = props.effectiveRulesFor(profileId: 1, isAndroid: false);
      expect(desktop.map((r) => r.id), ['g-desk', 's-other']);
      final android = props.effectiveRulesFor(profileId: 1, isAndroid: true);
      expect(android.map((r) => r.id), ['g-and']);
    });

    test(
      'effectiveRulesFor normalizes trailing slashes and preserves roots',
      () {
        const props = AppProxyProps(
          mode: AppProxyMode.rules,
          globalScope: AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'g-win',
                appKey: 'app.exe',
                matchMode: AppProxyMatchMode.directoryImage,
                matchDirectory: r'C:\Apps\Foo\',
              ),
              AppProxyRule(
                id: 'g-unix',
                appKey: 'tool',
                matchMode: AppProxyMatchMode.directoryImage,
                matchDirectory: '/opt/foo/',
              ),
              AppProxyRule(
                id: 'g-root-win',
                appKey: 'sys.exe',
                matchMode: AppProxyMatchMode.directoryImage,
                matchDirectory: r'C:\',
              ),
              AppProxyRule(
                id: 'g-root-unix',
                appKey: 'init',
                matchMode: AppProxyMatchMode.directoryImage,
                matchDirectory: '/',
              ),
            ],
          ),
          profileScopes: {
            '1': AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 's-win',
                  appKey: 'app.exe',
                  matchMode: AppProxyMatchMode.directoryImage,
                  matchDirectory: r'c:/apps/foo',
                ),
                AppProxyRule(
                  id: 's-unix',
                  appKey: 'tool',
                  matchMode: AppProxyMatchMode.directoryImage,
                  matchDirectory: '/opt/foo',
                ),
              ],
            ),
          },
        );
        final ids = props
            .effectiveRulesFor(profileId: 1, isAndroid: false)
            .map((r) => r.id)
            .toList();
        expect(
          ids,
          containsAll(['g-win', 'g-unix', 'g-root-win', 'g-root-unix']),
        );
        expect(ids, isNot(contains('s-win')));
        expect(ids, isNot(contains('s-unix')));
      },
    );

    test('default outbound, secondary profile ids, and hasActiveEffect', () {
      final props = AppProxyProps(
        mode: AppProxyMode.rules,
        globalScope: AppProxyScope(
          defaultOutbound: AppProxyDefaultOutbound(
            target: AppProxyTarget.group('SubGrp', profileId: 3),
          ),
        ),
        profileScopes: {
          '1': AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'r1',
                appKey: 'a.exe',
                target: AppProxyTarget.node('N1', profileId: 2),
                customRules: [
                  AppProxyCustomRule(
                    kind: AppProxyCustomRuleKind.domain,
                    value: 'x.example',
                    target: AppProxyTarget.profile(4),
                  ),
                ],
              ),
              AppProxyRule(
                id: 'disabled',
                appKey: 'b.exe',
                enabled: false,
                target: AppProxyTarget.node('N2', profileId: 9),
              ),
            ],
            defaultOutbound: const AppProxyDefaultOutbound(
              target: AppProxyTarget.directTarget,
            ),
          ),
        },
      );
      expect(
        props.effectiveDefaultOutboundFor(1).target,
        AppProxyTarget.directTarget,
      );
      expect(props.effectiveDefaultOutboundFor(2).target.profileId, 3);
      expect(
        props.referencedSecondaryProfileIds(
          activeProfileId: 1,
          isAndroid: false,
        ),
        {2, 4},
      );
      expect(props.hasActiveEffect(profileId: 1, isAndroid: false), isTrue);
      expect(
        const AppProxyProps().hasActiveEffect(profileId: 1, isAndroid: false),
        isFalse,
      );
      expect(
        const AppProxyProps(
          mode: AppProxyMode.whitelist,
        ).hasActiveEffect(profileId: 1, isAndroid: false),
        isTrue,
      );
      expect(
        const AppProxyProps(
          mode: AppProxyMode.blacklist,
        ).hasActiveEffect(profileId: 1, isAndroid: false),
        isFalse,
      );
    });
  });

  group('resolveRuntimeProxyName', () {
    test('resolves local and synthesized secondary targets only when live', () {
      const prefix = 'flc-sub-12345678-';
      const live = {'Proxy', '${prefix}US'};
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.followTarget,
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        isNull,
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.directTarget,
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        isNull,
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.rejectTarget,
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        isNull,
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.profile(2),
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        isNull,
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.group('Proxy', profileId: 1),
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        'Proxy',
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.node('US', profileId: 2),
          activeProfileId: 1,
          activePrefixes: {2: prefix},
          liveProxyNames: live,
        ),
        '${prefix}US',
      );
      expect(
        resolveRuntimeProxyName(
          AppProxyTarget.node('US', profileId: 2),
          activeProfileId: 1,
          activePrefixes: const {},
          liveProxyNames: live,
        ),
        isNull,
      );
    });
  });

  group('shown groups filtering', () {
    test(
      'hides synthesized flc-sub-* and flc-app-* in rule and global modes',
      () {
        final groups = [
          const Group(type: GroupType.Selector, name: 'Proxy', hidden: false),
          const Group(type: GroupType.Selector, name: 'Hidden', hidden: true),
          Group(
            type: GroupType.Selector,
            name: '${allocateSecondaryPrefix(2, const {})}Auto',
            hidden: false,
          ),
          const Group(
            type: GroupType.Selector,
            name: '${appProxyInternalPrefixBase}helper',
            hidden: false,
          ),
        ];
        final container = ProviderContainer(
          overrides: [groupsProvider.overrideWithBuild((_, _) => groups)],
        );
        addTearDown(container.dispose);

        container
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith(mode: Mode.rule));
        expect(
          container.read(currentGroupsStateProvider).value.map((g) => g.name),
          ['Proxy'],
        );

        container
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith(mode: Mode.global));
        expect(
          container.read(currentGroupsStateProvider).value.map((g) => g.name),
          ['Proxy', 'Hidden'],
        );

        container
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith(mode: Mode.direct));
        expect(container.read(currentGroupsStateProvider).value, isEmpty);
      },
    );
  });

  group('backup restore platform merge', () {
    test(
      'Android-only backup preserves desktop rules on desktop host',
      () async {
        final target = ProviderContainer()..listen(configProvider, (_, _) {});
        addTearDown(target.dispose);
        const desktopRule = AppProxyRule(
          id: 'desk',
          appKey: 'code.exe',
          target: AppProxyTarget.directTarget,
        );
        target
            .read(appProxySettingProvider.notifier)
            .value = const AppProxyProps(
          mode: AppProxyMode.rules,
          globalScope: AppProxyScope(rules: [desktopRule]),
        );

        const androidBackup = Config(
          themeProps: defaultThemeProps,
          appProxyProps: AppProxyProps(
            mode: AppProxyMode.rules,
            globalScope: AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 'and',
                  appKey: 'com.example.chat',
                  matchMode: AppProxyMatchMode.packageName,
                  target: AppProxyTarget.directTarget,
                ),
              ],
            ),
          ),
        );
        final configMap =
            jsonDecode(jsonEncode(androidBackup.toJson()))
                as Map<String, Object?>;
        await target
            .read(backupActionProvider.notifier)
            .applyRestore(
              MigrationData(configMap: configMap),
              RestoreOption.all,
            );

        final merged = target.read(appProxySettingProvider).globalScope.rules;
        expect(merged.map((r) => r.id), ['and', 'desk']);
        expect(target.read(appProxySettingProvider).mode, AppProxyMode.rules);
      },
    );

    test('off Android-only backup preserves active desktop mode', () async {
      final target = ProviderContainer()..listen(configProvider, (_, _) {});
      addTearDown(target.dispose);
      target.read(appProxySettingProvider.notifier).value = const AppProxyProps(
        mode: AppProxyMode.whitelist,
      );
      const emptyOffBackup = Config(
        themeProps: defaultThemeProps,
        appProxyProps: AppProxyProps(mode: AppProxyMode.off),
      );
      final configMap =
          jsonDecode(jsonEncode(emptyOffBackup.toJson()))
              as Map<String, Object?>;
      await target
          .read(backupActionProvider.notifier)
          .applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(target.read(appProxySettingProvider).mode, AppProxyMode.whitelist);
    });

    test('desktop backup replaces desktop rules', () async {
      final target = ProviderContainer()..listen(configProvider, (_, _) {});
      addTearDown(target.dispose);
      target.read(appProxySettingProvider.notifier).value = const AppProxyProps(
        mode: AppProxyMode.rules,
        globalScope: AppProxyScope(
          rules: [AppProxyRule(id: 'old', appKey: 'old.exe')],
        ),
      );
      const desktopBackup = Config(
        themeProps: defaultThemeProps,
        appProxyProps: AppProxyProps(
          mode: AppProxyMode.rules,
          globalScope: AppProxyScope(
            rules: [AppProxyRule(id: 'new', appKey: 'new.exe')],
          ),
        ),
      );
      final configMap =
          jsonDecode(jsonEncode(desktopBackup.toJson()))
              as Map<String, Object?>;
      await target
          .read(backupActionProvider.notifier)
          .applyRestore(MigrationData(configMap: configMap), RestoreOption.all);

      expect(
        target.read(appProxySettingProvider).globalScope.rules.map((r) => r.id),
        ['new'],
      );
    });
  });

  group('ProfilesAction.deleteProfile', () {
    test('removes stale profileScopes entry for deleted profile', () async {
      final deleted = Profile.normal(label: 'Deleted');
      final kept = Profile.normal(label: 'Kept');
      final mocks = coreMocks();
      when(() => mocks.api.clearEffect(any())).thenAnswer((_) async {});
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => kept.id),
          profilesProvider.overrideWith(() => TestProfiles([deleted, kept])),
          coreHandlerProvider.overrideWithValue(mocks.controller),
          setupActionProvider.overrideWith(_NoopSetupAction.new),
        ],
      );
      addTearDown(container.dispose);
      container.listen(appProxySettingProvider, (_, _) {});
      container.read(appProxySettingProvider.notifier).value = AppProxyProps(
        mode: AppProxyMode.rules,
        profileScopes: {
          '${deleted.id}': const AppProxyScope(
            rules: [AppProxyRule(id: 'r1', appKey: 'gone.exe')],
          ),
          '${kept.id}': const AppProxyScope(
            rules: [AppProxyRule(id: 'r2', appKey: 'kept.exe')],
          ),
        },
      );

      await container
          .read(profilesActionProvider.notifier)
          .deleteProfile(deleted.id);

      final scopes = container.read(appProxySettingProvider).profileScopes;
      expect(scopes.containsKey('${deleted.id}'), isFalse);
      expect(scopes.containsKey('${kept.id}'), isTrue);
    });
  });
}
