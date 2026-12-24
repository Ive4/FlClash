part of 'tailscale.dart';

void openTailnet(BuildContext context, {String? accountId}) => unawaited(
  showNestedExtend<void>(
    context,
    builder: (_) => TailnetView(accountId: accountId),
  ),
);

class TailnetView extends ConsumerWidget {
  const TailnetView({super.key, this.accountId, this.fromSettings = false});

  final String? accountId;
  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveId = _effectiveAccountId(ref, accountId);
    final accounts = ref.watch(tailscalesSettingProvider);
    final account = accounts.where((a) => a.id == effectiveId).firstOrNull;
    final title = accounts.length >= 2 && account != null
        ? account.displayName
        : context.appLocalizations.tailscale;
    return Scaffold(
      title: title,
      body: _TailnetBody(effectiveId, fromSettings),
    );
  }
}

class _TailnetBody extends ConsumerWidget {
  const _TailnetBody(this.accountId, this.fromSettings);

  final String accountId;
  final bool fromSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(tailnetPhaseForProvider(accountId));
    if (phase != TailnetPhase.connected) {
      return Column(
        children: [
          Expanded(child: _ConnectionPrompt(accountId, phase, fromSettings)),
          _SavedExit(accountId),
        ],
      );
    }
    final padding = context.listInsets.page(
      top: context.contentTopPadding,
      bottom: context.listInsets.margin + context.bottomInset,
    );
    return ArrivalCacheExtentBuilder(
      builder: (cache) => CustomScrollView(
        scrollCacheExtent: cache,
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(child: _Summary(accountId)),
                TailnetDevices(accountId: accountId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedExit extends ConsumerWidget {
  const _SavedExit(this.accountId);

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final saved = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.exitNode ?? ''),
    );
    if (saved.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: context.listInsets.page(
        bottom: context.listInsets.margin + context.bottomInset,
      ),
      child: generateGroup([
        ListItem(
          title: Text(l.tailnetSavedExit(saved)),
          trailing: Text(l.clearText, style: context.listValueStyle),
          onTap: () {
            if (ref.read(tailnetAccountProvider(accountId))?.exitNode ==
                saved) {
              _updateTailscale(
                ref,
                accountId,
                (s) => s.exitNode,
                (s) => s.copyWith(exitNode: ''),
              );
            }
          },
        ),
      ]),
    );
  }
}

class _ConnectionPrompt extends ConsumerWidget {
  const _ConnectionPrompt(this.accountId, this.phase, this.fromSettings);

  final String accountId;
  final TailnetPhase phase;
  final bool fromSettings;

  void _openSettings(BuildContext context) {
    if (fromSettings) {
      Navigator.of(context).pop();
    } else {
      unawaited(
        pushNestedPage<void>(
          context,
          TailscaleAccountView(accountId: accountId),
        ),
      );
    }
  }

  Widget _prompt(
    BuildContext context, {
    required TailnetPhase scene,
    required String label,
    required String description,
    bool stopped = false,
    Widget? action,
  }) => Align(
    alignment: const Alignment(0, -0.2),
    child: SingleChildScrollView(
      padding: context.listInsets.page(
        top: context.contentTopPadding,
        bottom: context.bottomInset + context.listInsets.margin,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TailnetScene(
            phase: scene,
            stopped: stopped,
            ring: context.surfaceLevel.colorOf(context.colorScheme),
          ),
          const SizedBox(height: infoSectionSpacing),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyle.headline.of(context),
          ),
          const SizedBox(height: infoSectionContentGap),
          Text(
            description,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          if (action != null) ...[
            const SizedBox(height: infoSectionSpacing),
            action,
          ],
        ],
      ),
    ),
  );

  Widget _needsLoginPrompt(
    BuildContext context,
    WidgetRef ref,
    MeshStatus? status,
    TonalButton Function(String, VoidCallback) button,
  ) {
    final l = context.appLocalizations;
    final pending = ref.watch(tailnetSignInForProvider(accountId));
    final link = status?.loginUrl ?? '';
    final error = status?.loginError ?? '';
    return _prompt(
      context,
      scene: error.isNotEmpty ? TailnetPhase.failed : phase,
      label: error.isEmpty ? l.needsSignIn : l.tailnetLoginFailed,
      description: error.isNotEmpty
          ? error
          : pending
          ? l.tailnetSignInPending
          : l.tailnetSignInDesc,
      action: pending
          ? const ActivityIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              spacing: infoSectionContentGap,
              children: [
                button(
                  link.isEmpty ? l.signIn : l.tailnetNewLink,
                  () => unawaited(
                    ref
                        .read(tailnetSignInForProvider(accountId).notifier)
                        .signIn(),
                  ),
                ),
                if (link.isNotEmpty)
                  TextButton.icon(
                    onPressed: () {
                      if (ref
                              .read(tailnetStatusForProvider(accountId))
                              .current
                              ?.loginUrl ==
                          link) {
                        unawaited(dialogs.copy(link));
                      }
                    },
                    icon: const GlyphIcon(AppGlyphs.copy),
                    label: Text(l.copyLink),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final snapshot = ref.watch(tailnetStatusForProvider(accountId));
    final status = snapshot.current;
    final stopped = status?.state == MeshState.stopped;
    TonalButton button(String label, VoidCallback onPressed) => TonalButton(
      size: TonalButtonSize.bar,
      label: label,
      onPressed: onPressed,
    );

    if (phase == TailnetPhase.needsLogin) {
      return _needsLoginPrompt(context, ref, status, button);
    }

    return switch (phase) {
      TailnetPhase.off => _prompt(
        context,
        scene: phase,
        label: l.tailnetOff,
        description: l.tailnetEnableHint,
        action: button(
          l.enableTailscale,
          () => _updateTailscale(
            ref,
            accountId,
            (s) => s.enable,
            (s) => s.copyWith(enable: true),
          ),
        ),
      ),
      TailnetPhase.idle => _prompt(
        context,
        scene: phase,
        label: l.notRunning,
        description: l.tailnetStartHint,
      ),
      TailnetPhase.needsApproval => _prompt(
        context,
        scene: phase,
        label: l.tailnetApprovalTitle,
        description: [
          if (status != null && status.name.isNotEmpty) status.name,
          l.tailnetApprovalDesc,
        ].join('\n'),
      ),
      TailnetPhase.suspended => _prompt(
        context,
        scene: TailnetPhase.idle,
        label: l.suspended,
        description: l.tailnetSuspendedDesc,
      ),
      _ when snapshot.hasError || stopped => _prompt(
        context,
        scene: stopped ? TailnetPhase.idle : TailnetPhase.failed,
        stopped: stopped,
        label: stopped ? l.disconnected : l.tailnetWatchFailed,
        description: l.tailnetRetryHint,
        action: button(
          l.retry,
          () => ref.invalidate(tailnetStatusForProvider(accountId)),
        ),
      ),
      TailnetPhase.failed => _prompt(
        context,
        scene: phase,
        label: l.tailnetFailedTitle,
        description: status != null && status.error.isNotEmpty
            ? status.error
            : l.tailnetFailureHint,
        action: button(l.openSettings, () => _openSettings(context)),
      ),
      _ when ref.watch(coreStatusProvider) != CoreStatus.connected => _prompt(
        context,
        scene: TailnetPhase.idle,
        label: l.tailnetWaiting,
        description: l.tailnetStartHint,
      ),
      _ => _prompt(
        context,
        scene: status == null ? TailnetPhase.idle : phase,
        label: l.connecting,
        description: l.tailnetConnectingDesc,
      ),
    };
  }
}

class _Summary extends ConsumerWidget {
  const _Summary(this.accountId);

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(tailnetStatusForProvider(accountId)).current;
    if (status == null) return const SizedBox.shrink();
    final account = ref.watch(tailnetAccountProvider(accountId));
    final outbound = status.outbound.isNotEmpty
        ? status.outbound
        : account?.effectiveOutbound ?? '';
    final own = status.own;
    final l = context.appLocalizations;
    Widget copy(String label, String value) => ListItem(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: infoSectionContentGap,
        children: [
          Flexible(child: Text(value, style: context.listValueStyle.toTabular)),
          const GlyphIcon(AppGlyphs.copy, size: listBadgeGlyphSize),
        ],
      ),
      onTap: () => unawaited(dialogs.copy(value)),
    );
    return Column(
      children: [
        TailnetHero(
          accountId: accountId,
          phase: TailnetPhase.connected,
          status: status,
          ring: context.raisedSurfaceLevel.colorOf(context.colorScheme),
          live: true,
          pageTitle: l.connected,
        ),
        generateSection(
          footer: status.exitNode.isEmpty ? null : l.meshExitNodeNote,
          items: [_ExitNodeItem(accountId, status)],
        ),
        if (own != null || outbound.isNotEmpty)
          generateSection(
            title: l.tailnetThisDevice,
            items: [
              if (outbound.isNotEmpty) copy(l.tailscaleOutboundName, outbound),
              if (own != null) ...[
                if (status.nameOf(own) case final name when name.isNotEmpty)
                  copy(l.deviceName, name),
                for (final address in own.addrs)
                  copy(address.contains(':') ? 'IPv6' : 'IPv4', address),
              ],
            ],
          ),
      ],
    );
  }
}

class _ExitNodeItem extends ConsumerWidget {
  const _ExitNodeItem(this.accountId, this.status);

  final String accountId;
  final MeshStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final saved = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.exitNode ?? ''),
    );
    final pending = ref.watch(tailnetExitForProvider(accountId));
    final actual = status.exitPeer;
    final candidates = status.peers.where(
      (p) => p.exitOption && p.online && p.addrs.isNotEmpty,
    );
    final byId = {for (final p in candidates) p.id: p};
    final names = <String>{};
    final duplicate = {
      for (final p in byId.values)
        if (!names.add(status.nameOf(p))) status.nameOf(p),
    };
    final mismatch =
        saved.isNotEmpty &&
        saved != actual?.name &&
        !(actual?.addrs.contains(saved) ?? false);
    final current = status.exitNode.isNotEmpty
        ? status.exitNode
        : mismatch
        ? null
        : '';
    String label(String? id) {
      if (id == '') return l.tailnetNoExit;
      final p = byId[id];
      if (p == null) {
        return actual == null ? l.tailnetUnavailable : status.nameOf(actual);
      }
      final name = status.nameOf(p);
      return duplicate.contains(name) ? '$name (${p.addrs.first})' : name;
    }

    final title = Text(l.exitNode);
    const icon = GlyphIcon(AppGlyphs.swap);
    if (pending != null || byId.isEmpty && current == '') {
      return ListItem(
        leading: icon,
        title: title,
        subtitle: pending == null
            ? null
            : Text(
                l.tailnetSwitching(pending.isEmpty ? l.tailnetNoExit : pending),
              ),
        trailing: pending == null
            ? Text(l.tailnetNoCandidates)
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: infoSectionContentGap,
                children: [
                  Flexible(child: Text(label(current))),
                  const ActivityIndicator(),
                ],
              ),
      );
    }
    final node = _runningNode(ref, accountId, status);
    return ListItem<String?>.options(
      leading: icon,
      title: title,
      subtitle: mismatch ? Text(l.tailnetSavedExit(saved)) : null,
      value: current,
      options: ['', ...byId.keys],
      textBuilder: label,
      onChanged: (id) {
        if (id == null ||
            id == current && !mismatch ||
            !context.mounted ||
            node == null) {
          return;
        }
        final latest = ref.read(tailnetStatusForProvider(accountId)).current;
        if (_runningNode(ref, accountId, latest) != node ||
            latest?.exitNode != status.exitNode ||
            ref.read(tailnetAccountProvider(accountId))?.exitNode != saved) {
          return;
        }
        unawaited(
          ref.read(tailnetExitForProvider(accountId).notifier).select(byId[id]),
        );
      },
    );
  }
}
