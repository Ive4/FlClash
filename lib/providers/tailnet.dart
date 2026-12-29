import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'action.dart';
import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'state.dart';

part 'generated/tailnet.g.dart';

String? tailnetRpcId(List<Tailscale> accounts, String accountId) =>
    accounts.length == 1 &&
        accountId == defaultTailscaleAccountId &&
        accounts.single.isLegacyDefaultAccount
    ? null
    : accountId;

@riverpod
List<Tailscale> enabledTailscales(Ref ref) {
  return [
    for (final account in ref.watch(tailscalesSettingProvider))
      if (account.enable) account,
  ];
}

@riverpod
Tailscale? tailnetAccount(Ref ref, String accountId) {
  return ref.watch(
    tailscalesSettingProvider.select(
      (list) => list.firstWhereOrNull((account) => account.id == accountId),
    ),
  );
}

@riverpod
bool tailnetEnabled(Ref ref) {
  return ref.watch(enabledTailscalesProvider.select((list) => list.isNotEmpty));
}

/// The outbounds the Core adds for the joined networks.
@riverpod
List<String> meshOutbounds(Ref ref) {
  return meshOutboundsOfAccounts(ref.watch(tailscalesSettingProvider));
}

@riverpod
List<String> ruleBaseTargets(Ref ref) {
  return [...RuleTarget.baseTargetNames, ...ref.watch(meshOutboundsProvider)];
}

@Riverpod(keepAlive: true)
Future<String> tailnetDefaultHostname(Ref ref) async {
  return defaultTailscaleHostname(await readDeviceNames());
}

extension TailnetSnapshot on AsyncValue<MeshStatus?> {
  MeshStatus? get current => isLoading || hasError ? null : value;
}

extension TailnetNode on MeshStatus {
  (String, String?) get localNode => (name, own?.id);
}

extension TailnetConfig on Tailscale {
  (String, String, bool) get registration => (controlUrl, authKey, ephemeral);
  Tailscale get withoutInbound => copyWith(
    inbound: const TailscaleInbound(),
    suffixes: const <String>[],
    localProxyPort: null,
    tunnels: const <TailscaleTunnel>[],
    colorIndex: 0,
  );
  Tailscale get nodeSettings =>
      withoutInbound.copyWith(exitNode: '', label: '');
}

List<Tailscale> get appliedTailnets => switch (globalState.appliedConfig) {
  AppliedRunning(:final built) => built.inputs.$2.resolvedTailscales,
  _ => const [],
};

Tailscale? appliedTailnetFor(String accountId) =>
    appliedTailnets.firstWhereOrNull((account) => account.id == accountId);

Tailscale? get appliedTailnet => switch (globalState.appliedConfig) {
  AppliedRunning(:final built) => primaryTailscaleOf(
    built.inputs.$2.resolvedTailscales,
  ),
  _ => null,
};

@riverpod
bool tailnetAppliedFor(Ref ref, String accountId) {
  final wanted = ref.watch(
    tailnetAccountProvider(accountId).select((s) => s?.nodeSettings),
  );
  return wanted != null &&
      wanted.enable &&
      appliedTailnetFor(accountId)?.nodeSettings == wanted;
}

@riverpod
bool tailnetApplied(Ref ref) {
  final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
  return ref.watch(tailnetAppliedForProvider(id));
}

@riverpod
Stream<MeshStatus?> tailnetStatusFor(Ref ref, String accountId) {
  final settings = ref.watch(
    tailnetAccountProvider(accountId).select((s) => s?.nodeSettings),
  );
  if (settings == null ||
      !settings.enable ||
      !ref.watch(isStartProvider) ||
      ref.watch(coreStatusProvider) != CoreStatus.connected ||
      !ref.watch(tailnetAppliedForProvider(accountId))) {
    return Stream.value(null);
  }
  final isLegacySingle = ref.watch(
    enabledTailscalesProvider.select(
      (list) =>
          list.length == 1 &&
          accountId == defaultTailscaleAccountId &&
          list.single.isLegacyDefaultAccount,
    ),
  );
  return ref
      .watch(coreHandlerProvider)
      .api
      .watchTailnet(id: isLegacySingle ? null : accountId);
}

@riverpod
Stream<MeshStatus?> tailnetStatus(Ref ref) {
  final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
  final controller = StreamController<MeshStatus?>();
  void emit(AsyncValue<MeshStatus?> next) {
    if (controller.isClosed) return;
    switch (next) {
      case AsyncData(:final value):
        controller.add(value);
      case AsyncError(:final error, :final stackTrace):
        controller.addError(error, stackTrace);
      case AsyncLoading():
        break;
    }
  }

  emit(ref.read(tailnetStatusForProvider(id)));
  ref.listen(tailnetStatusForProvider(id), (_, next) => emit(next));
  ref.onDispose(() => unawaited(controller.close()));
  return controller.stream;
}

const _linkTimeout = Duration(seconds: 30);

@Riverpod(keepAlive: true)
class TailnetSignInFor extends _$TailnetSignInFor {
  @override
  bool build(String accountId) => false;

  Future<void> signIn() async {
    final statusProvider = tailnetStatusForProvider(accountId);
    if (state ||
        ref.read(statusProvider).current?.state != MeshState.needsLogin) {
      return;
    }
    state = true;
    final ready = Completer<String?>();
    late final ProviderSubscription<AsyncValue<MeshStatus?>> watch;
    late final Timer timeout;
    void stop() {
      timeout.cancel();
      if (watch.closed) return;
      watch.close();
      if (!ready.isCompleted) ready.complete(null);
      if (ref.mounted) state = false;
    }

    watch = ref.listen(statusProvider, (previous, next) {
      final status = next.current;
      if (status == null || status.state != MeshState.needsLogin) {
        stop();
      } else if (!ready.isCompleted &&
          status.login is MeshLoginReady &&
          previous?.current?.loginUrl != status.loginUrl) {
        ready.complete(status.loginUrl);
      }
    });
    timeout = Timer(_linkTimeout, stop);
    final unregister = ref.onDispose(() {
      timeout.cancel();
      if (!ready.isCompleted) ready.complete(null);
    });
    try {
      final rpcId = tailnetRpcId(
        ref.read(tailscalesSettingProvider),
        accountId,
      );
      await ref.read(coreHandlerProvider).api.loginTailnet(id: rpcId);
      final url = await ready.future;
      timeout.cancel();
      if (watch.closed ||
          url == null ||
          url.isEmpty ||
          watch.read().current?.loginUrl != url) {
        return;
      }
      if (!url.startsWith(RegExp('https?://'))) {
        final l = currentAppLocalizations;
        final confirmed = await dialogs.showMessage(
          message: TextSpan(text: url),
          title: l.externalLink,
          confirmText: l.go,
        );
        if (confirmed != true ||
            !ref.mounted ||
            watch.closed ||
            watch.read().current?.loginUrl != url) {
          return;
        }
      }
      await launchUrl(Uri.parse(url));
    } catch (error) {
      if (ref.mounted && !watch.closed) {
        dialogs.showBanner(
          userFacingErrorMessage(error, currentAppLocalizations),
          level: BannerLevel.error,
        );
      }
    } finally {
      unregister();
      stop();
    }
  }
}

@Riverpod(keepAlive: true)
class TailnetSignIn extends _$TailnetSignIn {
  @override
  bool build() {
    final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
    return ref.watch(tailnetSignInForProvider(id));
  }

  Future<void> signIn() => ref
      .read(
        tailnetSignInForProvider(
          ref.read(tailscaleSettingProvider).id,
        ).notifier,
      )
      .signIn();
}

@Riverpod(keepAlive: true)
class TailnetExitFor extends _$TailnetExitFor {
  @override
  String? build(String accountId) => null;

  Future<void> select(MeshPeer? peer) async {
    if (state != null) return;
    state = peer == null
        ? ''
        : ref.read(tailnetStatusForProvider(accountId)).current?.nameOf(peer) ??
              peer.name;
    try {
      final applied = await ref
          .read(setupActionProvider.notifier)
          .selectTailnetExit(peer, accountId: accountId);
      if (!applied) {
        dialogs.showBanner(
          currentAppLocalizations.tailnetCheckExit,
          level: BannerLevel.warning,
        );
      }
    } catch (error) {
      dialogs.showBanner(compactError(error), level: BannerLevel.error);
    } finally {
      if (ref.mounted) state = null;
    }
  }
}

@Riverpod(keepAlive: true)
class TailnetExit extends _$TailnetExit {
  @override
  String? build() {
    final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
    return ref.watch(tailnetExitForProvider(id));
  }

  Future<void> select(MeshPeer? peer) => ref
      .read(
        tailnetExitForProvider(ref.read(tailscaleSettingProvider).id).notifier,
      )
      .select(peer);
}

@riverpod
TailnetPhase tailnetPhaseFor(Ref ref, String accountId) {
  final enabled = ref.watch(
    tailnetAccountProvider(accountId).select((s) => s?.enable ?? false),
  );
  if (!enabled) {
    return TailnetPhase.off;
  }
  if (!ref.watch(isStartProvider)) {
    return TailnetPhase.idle;
  }
  final status = ref.watch(tailnetStatusForProvider(accountId));
  if (status.hasError) return TailnetPhase.failed;
  return switch (status.current?.state) {
    null || MeshState.starting || MeshState.stopped =>
      ref.watch(servicePausedProvider)
          ? TailnetPhase.suspended
          : TailnetPhase.connecting,
    MeshState.needsLogin => TailnetPhase.needsLogin,
    MeshState.needsApproval => TailnetPhase.needsApproval,
    MeshState.running => TailnetPhase.connected,
    MeshState.failed => TailnetPhase.failed,
  };
}

@riverpod
TailnetPhase tailnetPhase(Ref ref) {
  final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
  return ref.watch(tailnetPhaseForProvider(id));
}

@riverpod
bool tailnetLiveFor(Ref ref, String accountId) {
  final phase = ref.watch(tailnetPhaseForProvider(accountId));
  return phase != TailnetPhase.off &&
      phase != TailnetPhase.idle &&
      ref.watch(heldCoreStatusProvider) != CoreStatus.disconnected;
}

@riverpod
bool tailnetLive(Ref ref) {
  final id = ref.watch(tailscaleSettingProvider.select((s) => s.id));
  return ref.watch(tailnetLiveForProvider(id));
}
