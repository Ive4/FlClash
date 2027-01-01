import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _EmptySystemAction extends SystemAction {
  @override
  Future<List<Package>> getPackages() async => ref.read(packagesProvider);

  @override
  Future<bool> isInstalledAppsPermissionGranted() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pumpView(
    WidgetTester tester, {
    required bool synthesizeMissingPackages,
    required AccessControlProps props,
    List<Package> packages = const [],
  }) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    loadAppLocalizations(const Locale('en'));

    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        systemActionProvider.overrideWith(_EmptySystemAction.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(packagesProvider.notifier).value = packages;
    container.read(vpnSettingProvider.notifier).value = const VpnProps()
        .copyWith(accessControlProps: props);
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1400));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          child: AccessView(
            synthesizeMissingPackages: synthesizeMissingPackages,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 301));
    return container;
  }

  testWidgets('synthesizes, counts, and toggles missing saved packages', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      synthesizeMissingPackages: true,
      props: const AccessControlProps(
        enable: true,
        rejectList: ['com.example.custom.app'],
      ),
    );
    final l = currentAppLocalizations;

    expect(find.text('com.example.custom.app'), findsWidgets);
    expect(find.text(l.accessControlSelectedCount(1)), findsOneWidget);

    await tester.tap(find.text('com.example.custom.app').first);
    await tester.pump();

    expect(container.read(accessControlStateProvider).rejectList, isEmpty);
    expect(find.text(l.accessControlSelectedCount(0)), findsOneWidget);
    expect(find.text('com.example.custom.app'), findsWidgets);

    await tester.tap(find.text('com.example.custom.app').first);
    await tester.pump();

    expect(container.read(accessControlStateProvider).rejectList, [
      'com.example.custom.app',
    ]);
    expect(find.text(l.accessControlSelectedCount(1)), findsOneWidget);
  });

  testWidgets('hides missing saved packages when synthesis is disabled', (
    tester,
  ) async {
    await pumpView(
      tester,
      synthesizeMissingPackages: false,
      props: const AccessControlProps(
        enable: true,
        rejectList: ['com.example.custom.app'],
      ),
    );
    final l = currentAppLocalizations;

    expect(find.text('com.example.custom.app'), findsNothing);
    expect(find.text(l.accessControlSelectedCount(0)), findsOneWidget);
  });

  test(
    'built-in HarmonyOS app catalog matches querySchemes and keeps all entries',
    () {
      final installedAppsSource = File(
        'ohos/entry/src/main/ets/plugins/InstalledApps.ets',
      ).readAsStringSync();
      final moduleJson =
          jsonDecode(
                File('ohos/entry/src/main/module.json5').readAsStringSync(),
              )
              as Map<String, Object?>;
      final module = moduleJson['module']! as Map<String, Object?>;
      final querySchemes = (module['querySchemes']! as List<Object?>)
          .cast<String>();

      final entryPattern = RegExp(
        r"bundleName:\s*'([^']*)',\s*label:\s*'([^']*)',\s*scheme:\s*'([^']*)'",
      );
      final entries = entryPattern.allMatches(installedAppsSource).toList();
      expect(entries, isNotEmpty);

      final bundleNames = <String>{};
      final catalogSchemes = <String>{};
      for (final match in entries) {
        final bundleName = match.group(1)!;
        final label = match.group(2)!;
        final scheme = match.group(3)!;
        expect(bundleName, isNotEmpty);
        expect(label, isNotEmpty);
        expect(bundleNames.add(bundleName), isTrue, reason: bundleName);
        if (scheme.isNotEmpty) {
          catalogSchemes.add(scheme);
        }
      }

      expect(querySchemes.length, lessThanOrEqualTo(50));
      expect(querySchemes.toSet().length, querySchemes.length);
      expect(catalogSchemes, querySchemes.toSet());
      expect(installedAppsSource, contains('detected.concat(others)'));
      expect(
        installedAppsSource,
        isNot(contains('detected.length > 0 ? detected : fallback')),
      );
    },
  );
}
