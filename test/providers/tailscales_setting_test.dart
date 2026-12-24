import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
