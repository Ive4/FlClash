import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'live_status.dart';
import 'live_status_card.dart';
import 'tailnet_hero.dart';

export 'tailnet_hero.dart' show TailnetBadge;

final class TailnetLiveStatus extends LiveStatus {
  const TailnetLiveStatus(
    this.phase, {
    this.status,
    this.accountId,
    this.accountLabel,
    super.preview,
  });

  final TailnetPhase phase;
  final MeshStatus? status;
  final String? accountId;
  final String? accountLabel;

  @override
  Object get key => preview ?? (runtimeType, accountId);

  @override
  String? pillNumber(int count) => null;

  String _title(AppLocalizations appLocalizations) {
    final base = switch (phase) {
      TailnetPhase.needsLogin => appLocalizations.tailnetSignInTitle,
      TailnetPhase.needsApproval => appLocalizations.tailnetApprovalTitle,
      TailnetPhase.connected => appLocalizations.tailnetConnectedTitle,
      TailnetPhase.failed => appLocalizations.tailnetFailedTitle,
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.suspended ||
      TailnetPhase.connecting => appLocalizations.tailnetConnectingTitle,
    };
    final label = accountLabel;
    return label == null || label.isEmpty ? base : '$base · $label';
  }

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.primary,
      content: colorScheme.onPrimary,
      label: _title(context.appLocalizations),
      glyph: const GlyphIcon(AppGlyphs.computer, fill: 0),
    );
  }

  @override
  Widget pillBadgeOf(BuildContext context) => TailnetBadge(
    phase: phase,
    ring: SurfaceLevel.page.colorOf(context.colorScheme),
  );

  String _body(AppLocalizations appLocalizations) {
    final status = this.status;
    return switch (phase) {
      TailnetPhase.needsLogin => switch (status?.loginError) {
        final error? when error.isNotEmpty => error,
        _ => appLocalizations.tailnetSignInDesc,
      },
      TailnetPhase.needsApproval => appLocalizations.tailnetApprovalDesc,
      TailnetPhase.connected => [
        if (status != null && status.name.isNotEmpty) status.name,
        if (status?.exitPeer case final exit?)
          appLocalizations.exitNodeNamed(status!.nameOf(exit)),
      ].join('\n'),
      TailnetPhase.failed => status?.error ?? '',
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.suspended ||
      TailnetPhase.connecting => appLocalizations.tailnetConnectingDesc,
    };
  }

  void _openPage(BuildContext context) {
    Navigator.of(context).pop();
    openTailnet(context, accountId: accountId);
  }

  LiveStatusAction? _action(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final id = accountId;
    return switch (phase) {
      TailnetPhase.needsLogin => (
        label:
            (id == null
                ? ref.watch(tailnetSignInProvider)
                : ref.watch(tailnetSignInForProvider(id)))
            ? appLocalizations.tailnetSignInPending
            : appLocalizations.signIn,
        onPressed: scope.effect(
          () => unawaited(
            (id == null
                ? ref.read(tailnetSignInProvider.notifier).signIn()
                : ref.read(tailnetSignInForProvider(id).notifier).signIn()),
          ),
        ),
        background: colorScheme.warningFill,
        foreground: colorScheme.onWarningFill,
      ),
      TailnetPhase.connecting ||
      TailnetPhase.needsApproval ||
      TailnetPhase.connected => (
        label: appLocalizations.view,
        onPressed: scope.effect(() => _openPage(context)),
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      TailnetPhase.failed => (
        label: appLocalizations.view,
        onPressed: scope.effect(() => _openPage(context)),
        background: colorScheme.errorFill,
        foreground: colorScheme.onErrorFill,
      ),
      TailnetPhase.off || TailnetPhase.idle || TailnetPhase.suspended => null,
    };
  }

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    return (
      tint: scope.neutral,
      hero: Semantics(
        button: true,
        label: context.appLocalizations.tailnetViewStatus,
        child: PressSurface(
          shape: AppShape.all(liveStatusHeroCorner),
          fill: Colors.transparent,
          onPressed: scope.effect(() => _openPage(context)),
          child: TailnetHero(
            accountId: accountId,
            phase: phase,
            status: status,
            ring: scope.neutral,
            live: scope.live,
          ),
        ),
      ),
      title: _title(context.appLocalizations),
      body: _body(context.appLocalizations),
      action: _action(context, ref, scope),
      ask: null,
    );
  }
}

List<LiveStatus> watchTailnetStatuses(WidgetRef ref) {
  final enabled = ref.watch(enabledTailscalesProvider);
  final live =
      <({Tailscale account, TailnetPhase phase, MeshStatus? status})>[];
  for (final account in enabled) {
    if (!ref.watch(tailnetLiveForProvider(account.id))) continue;
    final phase = ref.watch(tailnetPhaseForProvider(account.id));
    if (phase == TailnetPhase.suspended) continue;
    live.add((
      account: account,
      phase: phase,
      status: ref.watch(tailnetStatusForProvider(account.id)).current,
    ));
  }
  if (live.isEmpty) return const [];
  final showLabel = live.length >= 2;
  return [
    for (final (:account, :phase, :status) in live)
      TailnetLiveStatus(
        phase,
        status: status,
        accountId: account.id,
        accountLabel: showLabel ? account.displayName : null,
      ),
  ];
}

const _previewStatus = MeshStatus(
  state: MeshState.running,
  name: 'example.ts.net',
  error: 'control server unreachable',
  own: MeshPeer(id: '1', name: 'this', addrs: ['100.101.2.3']),
  exitNode: '2',
  peers: [
    MeshPeer(id: '2', name: 'router', online: true),
    MeshPeer(id: '3', name: 'nas', online: true),
    MeshPeer(id: '4', name: 'laptop'),
  ],
);

const tailnetStatusPreviews = <LiveStatus>[
  TailnetLiveStatus(
    TailnetPhase.connected,
    status: _previewStatus,
    preview: 'tailnet',
  ),
  TailnetLiveStatus(TailnetPhase.connecting, preview: 'tailnetConnecting'),
  TailnetLiveStatus(TailnetPhase.needsLogin, preview: 'tailnetSignIn'),
  TailnetLiveStatus(
    TailnetPhase.needsApproval,
    status: _previewStatus,
    preview: 'tailnetApproval',
  ),
  TailnetLiveStatus(
    TailnetPhase.failed,
    status: _previewStatus,
    preview: 'tailnetFailed',
  ),
];
