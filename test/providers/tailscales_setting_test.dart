import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/applied.dart';
import '../helpers/core_mocks.dart';

void main() {
  ProviderContainer makeContainer() {
    final container = ProviderContainer()
      ..listen(configProvider, (_, _) {})
      ..listen(tailscaleSettingProvider, (_, _) {})
      ..listen(tailscalesSettingProvider, (_, _) {});
    addTearDown(container.dispose);
    return container;
  }

  test('TailscalesSetting CRUD stays synced with tailscaleSettingProvider', () {
    final container = makeContainer();
    final notifier = container.read(tailscalesSettingProvider.notifier);

    expect(container.read(tailscalesSettingProvider), [defaultTailscale]);
    expect(container.read(tailscaleSettingProvider), defaultTailscale);

    const work = Tailscale(id: 'work', label: 'Work', enable: true);
    notifier.addAccount(work);
    expect(container.read(tailscalesSettingProvider), [defaultTailscale, work]);
    expect(
      () => notifier.addAccount(const Tailscale(id: 'work')),
      throwsArgumentError,
    );

    notifier.updateAccount('work', (a) => a.copyWith(hostname: 'office'));
    expect(container.read(tailnetAccountProvider('work'))?.hostname, 'office');
    expect(container.read(tailnetEnabledProvider), isTrue);
    expect(container.read(meshOutboundsProvider), ['TAILSCALE-WORK']);

    container
        .read(tailscaleSettingProvider.notifier)
        .update((s) => s.copyWith(enable: true, hostname: 'home'));
    expect(
      container
          .read(tailnetAccountProvider(defaultTailscaleAccountId))
          ?.hostname,
      'home',
    );
    expect(container.read(meshOutboundsProvider), [
      'TAILSCALE',
      'TAILSCALE-WORK',
    ]);

    notifier.removeAccount(defaultTailscaleAccountId);
    expect(container.read(tailscaleSettingProvider).id, 'work');

    notifier.removeAccount('work');
    expect(container.read(tailscalesSettingProvider), isEmpty);
    expect(container.read(tailnetEnabledProvider), isFalse);

    notifier.ensurePrimary();
    expect(container.read(tailscalesSettingProvider), [defaultTailscale]);
  });

  test('account-keyed tailnet providers isolate state per account', () async {
    final container = ProviderContainer(
      overrides: [
        tailscalesSettingProvider.overrideWithBuild(
          (_, _) => const [
            Tailscale(id: 'default', enable: true, hostname: 'home'),
            Tailscale(id: 'work', enable: false, hostname: 'office'),
          ],
        ),
        isStartProvider.overrideWithValue(true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        tailnetStatusForProvider('default').overrideWith(
          (_) => Stream.value(
            const MeshStatus(
              id: 'default',
              outbound: 'TAILSCALE',
              state: MeshState.running,
            ),
          ),
        ),
        tailnetStatusForProvider(
          'work',
        ).overrideWith((_) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);

    container.listen(tailnetStatusProvider, (_, _) {});
    expect(
      (await container.read(tailnetStatusProvider.future))?.outbound,
      'TAILSCALE',
    );
    expect(
      container.read(tailnetPhaseForProvider('default')),
      TailnetPhase.connected,
    );
    expect(container.read(tailnetPhaseForProvider('work')), TailnetPhase.off);
    expect(container.read(tailnetPhaseProvider), TailnetPhase.connected);
    expect(container.read(tailnetLiveForProvider('default')), isTrue);
    expect(container.read(tailnetLiveForProvider('work')), isFalse);
    expect(container.read(tailnetLiveProvider), isTrue);
    expect(
      tailnetRpcId(const [Tailscale()], defaultTailscaleAccountId),
      isNull,
    );
    expect(
      tailnetRpcId(const [
        Tailscale(),
        Tailscale(id: 'work'),
      ], defaultTailscaleAccountId),
      'default',
    );
    expect(
      tailnetRpcId(const [
        Tailscale(id: 'default', autoClaimIp: false),
      ], defaultTailscaleAccountId),
      'default',
    );
  });

  test('nodeSettings ignores UI-only label changes', () {
    const base = Tailscale(id: 'default', enable: true, hostname: 'home');
    expect(base.copyWith(label: 'Home').nodeSettings, base.nodeSettings);
    expect(
      base.copyWith(label: 'Home', exitNode: '100.64.0.2').nodeSettings,
      base.nodeSettings,
    );
    expect(
      base.copyWith(hostname: 'office').nodeSettings,
      isNot(base.nodeSettings),
    );
  });

  test('tailnetStatusFor keeps legacy watch until a 2nd account enables', () {
    final mocks = coreMocks();
    final watchedIds = <String?>[];
    when(() => mocks.api.watchTailnet(id: any(named: 'id'))).thenAnswer((
      invocation,
    ) {
      watchedIds.add(invocation.namedArguments[#id] as String?);
      return Stream.value(const MeshStatus(state: MeshState.running));
    });
    final prev = globalState.appliedConfig;
    addTearDown(() => globalState.appliedConfig = prev);
    const home = Tailscale(enable: true, hostname: 'home');
    const workOff = Tailscale(id: 'work', enable: false, hostname: 'office');
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        isStartProvider.overrideWithValue(true),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
      ],
    );
    addTearDown(container.dispose);
    container.read(tailscalesSettingProvider.notifier).value = const [home];
    globalState.appliedConfig = AppliedRunning(appliedKey, (
      counts: (groups: 0, proxies: 0, rules: 0),
      inputs: (
        const SetupState(
          profileId: null,
          profileLastUpdateDate: null,
          profileType: ProfileType.file,
          rules: [],
          proxyGroups: [],
          addedRules: [],
          script: null,
          overrides: ProfileOverrides(),
        ),
        container
            .read(configInputsProvider)
            .copyWith(tailscale: home, tailscales: const [home]),
        const CoreOptions(testUrl: 'https://example.org'),
      ),
    ));
    container.listen(tailnetStatusForProvider('default'), (_, _) {});
    expect(watchedIds, [null]);

    container.read(tailscalesSettingProvider.notifier).value = const [
      home,
      workOff,
    ];
    container.read(tailnetStatusForProvider('default'));
    expect(watchedIds, [null]);

    container.read(tailscalesSettingProvider.notifier).value = [
      home,
      workOff.copyWith(enable: true),
    ];
    container.read(tailnetStatusForProvider('default'));
    expect(watchedIds, [null, 'default']);
  });
}
