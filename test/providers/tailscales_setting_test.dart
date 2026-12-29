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

  test('nodeSettings ignores UI/access fields and tracks routing fields', () {
    const base = Tailscale(id: 'default', enable: true, hostname: 'home');
    expect(base.copyWith(label: 'Home').nodeSettings, base.nodeSettings);
    expect(
      base.copyWith(label: 'Home', exitNode: '100.64.0.2').nodeSettings,
      base.nodeSettings,
    );
    expect(
      base
          .copyWith(
            suffixes: const ['home.ts.net'],
            localProxyPort: 10808,
            colorIndex: 3,
            tunnels: const [
              TailscaleTunnel(
                id: 't1',
                localPort: 2222,
                targetHost: '100.64.0.2',
                targetPort: 22,
              ),
            ],
          )
          .nodeSettings,
      base.nodeSettings,
    );
    expect(
      base.copyWith(hostname: 'office').nodeSettings,
      isNot(base.nodeSettings),
    );
    expect(
      base.copyWith(interfaceName: 'en0').nodeSettings,
      isNot(base.nodeSettings),
    );
    expect(
      base.copyWith(routingMark: 42).nodeSettings,
      isNot(base.nodeSettings),
    );
  });

  test('SetupAction access helpers mutate without touching nodeSettings', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(tailscalesSettingProvider, (_, _) {});
    const initial = Tailscale(
      id: 'work',
      enable: true,
      hostname: 'mac',
      suffixes: ['old.ts.net', 'corp.internal'],
    );
    container.read(tailscalesSettingProvider.notifier).value = const [initial];
    final action = container.read(setupActionProvider.notifier);

    const tunnel = TailscaleTunnel(
      id: 't1',
      name: 'SSH',
      localPort: 2222,
      targetHost: '100.64.0.2',
      targetPort: 22,
    );
    action.upsertTailscaleTunnel('work', tunnel);
    expect(container.read(tailnetAccountProvider('work'))?.tunnels, [tunnel]);
    expect(
      container.read(tailnetAccountProvider('work'))?.nodeSettings,
      initial.nodeSettings,
    );

    action.toggleTailscaleTunnel('work', 't1', false);
    expect(
      container.read(tailnetAccountProvider('work'))?.tunnels.single.enable,
      isFalse,
    );

    action.upsertTailscaleTunnel('work', tunnel.copyWith(localPort: 2223));
    expect(
      container.read(tailnetAccountProvider('work'))?.tunnels.single.localPort,
      2223,
    );

    action.removeTailscaleTunnel('work', 't1');
    expect(container.read(tailnetAccountProvider('work'))?.tunnels, isEmpty);

    action.fixTailscaleSuffixDrift('work', 'new.ts.net');
    expect(container.read(tailnetAccountProvider('work'))?.suffixes, [
      'new.ts.net',
      'corp.internal',
    ]);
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
