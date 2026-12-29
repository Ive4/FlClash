part of '../action.dart';

typedef TailnetPick = ({Profile profile, String? name, bool Function() valid});

mixin _SetupTailnet on _$SetupAction {
  SerialTaskScheduler get _setupScheduler;
  RunMark get _runMark;
  void applyProfileDebounce({bool silence, bool force});
  CoreController get _core;
  Future<SetupResult> _applyQueued({bool silence});

  String get _primaryTailscaleId => ref.read(tailscaleSettingProvider).id;

  bool _accepts(TailnetPick pick, String accountId) {
    final (:profile, :name, :valid) = pick;
    final row = ref.read(currentProfileProvider);
    if (!valid() ||
        row?.id != profile.id ||
        row?.overrides.dialerProxyFor(accountId) !=
            profile.overrides.dialerProxyFor(accountId)) {
      return false;
    }
    if (name == null) return true;
    final targets = ref.read(tailnetTargetsProvider(profile.id));
    return targets.value?.contains(name) == true;
  }

  Future<void> updateTailnet(
    Object Function(Tailscale) select,
    Tailscale Function(Tailscale) edit, {
    String? accountId,
    TailnetPick? pick,
    required Future<bool> Function(
      MeshState? state,
      bool disabling,
      bool identity,
    )
    confirm,
  }) async {
    final targetId = accountId ?? _primaryTailscaleId;
    final original = ref.read(tailnetAccountProvider(targetId));
    if (original == null) return;
    final proposed = edit(original);
    if (pick == null && original == proposed) return;
    final asked = _runMark;
    final session = _core.session;
    if (proposed.enable &&
        (proposed.hostname.isEmpty ||
            appliedTailnetFor(targetId)?.hostname.isEmpty == true)) {
      try {
        await ref.read(tailnetDefaultHostnameProvider.future);
      } catch (_) {
        // An unresolved default cannot establish that the two nodes are the same.
      }
    }
    ({
      Record registration,
      MeshState? phase,
      (String, String?)? boundNode,
      bool disabling,
      bool identity,
    })?
    approved;
    while (ref.mounted) {
      final question = await _setupScheduler.run(() async {
        final run = _runMark;
        if (!ref.mounted ||
            run.request != asked.request ||
            run.confirmedStart != asked.confirmedStart ||
            _core.session != session) {
          return null;
        }
        final current = ref.read(tailnetAccountProvider(targetId));
        if (current == null) return null;
        final boundToNetwork =
            original.enable ||
            current.enable ||
            proposed.exitNode != original.exitNode;
        if (select(current) != select(original) ||
            boundToNetwork && current.registration != original.registration) {
          return null;
        }
        if (pick != null && !_accepts(pick, targetId)) return null;
        final next = edit(current);
        final active =
            ref.read(coreStatusProvider) == CoreStatus.connected && run.settled
            ? appliedTailnetFor(targetId)
            : null;
        final status = active?.enable == true
            ? ref.read(tailnetStatusForProvider(targetId)).current
            : null;
        final via = switch (globalState.appliedConfig) {
          AppliedRunning(:final built, :final via) when pick != null =>
            targetId == _primaryTailscaleId
                ? via
                : built.inputs.$1.overrides.dialerProxyFor(targetId),
          _ => null,
        };
        final evidence = (
          registration: (active?.registration, current.registration, via),
          phase: status?.state,
          boundNode: status?.localNode ?? approved?.boundNode,
          disabling: !next.enable,
          identity: (active ?? current).registration != next.registration,
        );
        if (approved != null &&
            (approved.registration != evidence.registration ||
                approved.boundNode != null &&
                    approved.boundNode != evidence.boundNode)) {
          return null;
        }
        if ((current.enable || next.enable) &&
            !_unaffected(active, next, via != pick?.name) &&
            evidence != approved) {
          return evidence;
        }
        if (pick == null) {
          ref
              .read(tailscalesSettingProvider.notifier)
              .updateAccount(targetId, (_) => next);
        } else {
          final profiles = ref.read(profilesProvider.notifier);
          profiles.updateProfile(
            pick.profile.id,
            (p) => p.copyWith(
              overrides: p.overrides.withTailscaleDialerProxy(
                targetId,
                pick.name,
              ),
            ),
          );
          if (current.enable) applyProfileDebounce(silence: true);
        }
        return null;
      });
      if (question == null) return;
      if (!await confirm(
        question.phase,
        question.disabling,
        question.identity,
      )) {
        return;
      }
      approved = question;
    }
  }

  bool _unaffected(Tailscale? active, Tailscale next, bool changedPath) {
    if (_runMark.idle && ref.read(initProvider)) return true;
    if (active == null) return false;
    if (!active.enable) return true;
    if (!next.enable || changedPath) return false;
    if (active.hostname.isNotEmpty && next.hostname.isNotEmpty) {
      return active.withoutInbound == next.withoutInbound;
    }
    final name = ref.read(tailnetDefaultHostnameProvider).asData?.value;
    if (name == null || name.isEmpty) return false;
    Tailscale resolve(Tailscale s) =>
        (s.hostname.isEmpty ? s.copyWith(hostname: name) : s).withoutInbound;
    return resolve(active) == resolve(next);
  }

  Future<void> logoutTailnet({String? accountId}) async {
    final targetId = accountId ?? _primaryTailscaleId;
    final rpcId = tailnetRpcId(ref.read(tailscalesSettingProvider), targetId);
    await _core.api.logoutTailnet(id: rpcId);
  }

  Future<void> removeTailscaleAccount(String accountId) async {
    await _setupScheduler.run(() async {
      final accounts = ref.read(tailscalesSettingProvider);
      final removed = accounts.where((a) => a.id == accountId).firstOrNull;
      if (removed == null) return;
      ref.read(tailscalesSettingProvider.notifier).removeAccount(accountId);
      if (removed.enable && ref.read(isStartProvider)) {
        applyProfileDebounce(silence: true);
      }
    });
  }

  void updateTailscaleAccess(
    String accountId,
    Tailscale Function(Tailscale current) edit,
  ) {
    ref.read(tailscalesSettingProvider.notifier).updateAccount(accountId, (
      current,
    ) {
      final next = edit(current);
      return current.copyWith(
        suffixes: next.suffixes,
        localProxyPort: next.localProxyPort,
        tunnels: next.tunnels,
        colorIndex: next.colorIndex,
      );
    });
  }

  void upsertTailscaleTunnel(String accountId, TailscaleTunnel tunnel) {
    updateTailscaleAccess(accountId, (current) {
      final index = current.tunnels.indexWhere((t) => t.id == tunnel.id);
      final nextTunnels = index < 0
          ? [...current.tunnels, tunnel]
          : [
              for (final (i, item) in current.tunnels.indexed)
                if (i == index) tunnel else item,
            ];
      return current.copyWith(tunnels: nextTunnels);
    });
  }

  void removeTailscaleTunnel(String accountId, String tunnelId) {
    updateTailscaleAccess(
      accountId,
      (current) => current.copyWith(
        tunnels: [
          for (final tunnel in current.tunnels)
            if (tunnel.id != tunnelId) tunnel,
        ],
      ),
    );
  }

  void toggleTailscaleTunnel(String accountId, String tunnelId, bool enable) {
    updateTailscaleAccess(
      accountId,
      (current) => current.copyWith(
        tunnels: [
          for (final tunnel in current.tunnels)
            if (tunnel.id == tunnelId)
              tunnel.copyWith(enable: enable)
            else
              tunnel,
        ],
      ),
    );
  }

  void fixTailscaleSuffixDrift(String accountId, String expectedSuffix) {
    final normalized = normalizeTailscaleSuffix(expectedSuffix);
    if (!isValidTailscaleSuffix(normalized)) return;
    updateTailscaleAccess(accountId, (current) {
      final isTsNet = normalized == 'ts.net' || normalized.endsWith('.ts.net');
      final next = <String>[];
      var replaced = false;
      for (final raw in current.suffixes) {
        final item = normalizeTailscaleSuffix(raw);
        if (!isValidTailscaleSuffix(item)) continue;
        if (item == normalized) {
          if (!next.contains(normalized)) next.add(normalized);
          replaced = true;
          continue;
        }
        if (isTsNet && (item == 'ts.net' || item.endsWith('.ts.net'))) {
          if (!replaced && !next.contains(normalized)) {
            next.add(normalized);
            replaced = true;
          }
          continue;
        }
        if (!next.contains(item)) next.add(item);
      }
      if (!replaced && !next.contains(normalized)) {
        next.add(normalized);
      }
      return current.copyWith(suffixes: next);
    });
  }

  Future<bool> selectTailnetExit(MeshPeer? peer, {String? accountId}) async {
    final targetId = accountId ?? _primaryTailscaleId;
    final wanted = ref.read(tailnetAccountProvider(targetId));
    if (wanted == null) return false;
    final address = peer?.addrs.firstOrNull ?? '';
    final run = _runMark.request;
    final session = _core.session;
    final statusProvider = tailnetStatusForProvider(targetId);
    final node = ref.read(statusProvider).current?.localNode;
    late final ProviderSubscription<AsyncValue<MeshStatus?>> watch;
    watch = ref.listen(statusProvider, (_, next) {
      if (next.current?.state != MeshState.running ||
          next.current?.localNode != node) {
        watch.close();
      }
    });
    bool eligible() {
      if (watch.closed ||
          run != _runMark.request ||
          _core.session != session ||
          ref.read(tailnetAccountProvider(targetId)) != wanted ||
          !ref.read(tailnetAppliedForProvider(targetId))) {
        return false;
      }
      final status = watch.read().current;
      return status != null &&
          status.state == MeshState.running &&
          (peer == null ||
              address.isNotEmpty &&
                  status.peers.any(
                    (p) =>
                        p.id == peer.id &&
                        p.online &&
                        p.exitOption &&
                        p.addrs.contains(address),
                  ));
    }

    try {
      return await _setupScheduler.run(() async {
        if (!eligible()) return false;
        final settings = ref.read(tailscalesSettingProvider.notifier);
        settings.updateAccount(
          targetId,
          (current) => current.copyWith(exitNode: address),
        );
        if (await _applyQueued(silence: true) is SetupApplied) return true;
        // A Core that never answered may have taken it.
        if (globalState.appliedConfig is! AppliedUnknown) {
          settings.updateAccount(
            targetId,
            (current) => current.exitNode == address
                ? current.copyWith(exitNode: wanted.exitNode)
                : current,
          );
        }
        return false;
      });
    } finally {
      watch.close();
    }
  }
}
