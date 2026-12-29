import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/tailnet_hero.dart';
import 'package:fl_clash/views/tailscale/tailscale_identity.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TailscaleOverviewTab extends ConsumerWidget {
  const TailscaleOverviewTab({
    super.key,
    this.isAndroid,
    required this.onAddAccount,
    required this.onOpenAccount,
    required this.onOpenStatus,
    required this.onSignOut,
    required this.onDelete,
    required this.onToggleEnable,
  });

  final bool? isAndroid;
  final VoidCallback onAddAccount;
  final void Function(Tailscale account) onOpenAccount;
  final void Function(Tailscale account) onOpenStatus;
  final void Function(Tailscale account) onSignOut;
  final void Function(Tailscale account) onDelete;
  final void Function(Tailscale account, bool enable) onToggleEnable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final accounts = ref.watch(tailscalesSettingProvider);
    final clashConfig = ref.watch(patchClashConfigProvider);
    final tun = (isAndroid ?? system.isMobile)
        ? ref.watch(vpnSettingProvider.select((s) => s.enable))
        : ref.watch(patchClashConfigProvider.select((s) => s.tun.enable));

    final desktop = isAndroid == null ? system.isDesktop : !isAndroid!;
    final state = _collectState(ref, accounts);
    final accountById = {for (final a in accounts) a.id: a};
    final notes = [
      if (!tun) l.meshTunOffNote,
      if (state.enabledCount >= 2) l.tailscaleMultiRoutingNote,
    ];
    return SectionsView(
      bottom: context.listInsets.margin,
      children: [
        if (accounts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _SummaryStrip(
              connectedText: l.tailscaleConnectedSummary(
                state.connectedCount,
                accounts.length,
              ),
              peersText: l.tailscaleOnlinePeersSummary(state.onlinePeers),
              tunnelsText: l.tailscaleActiveTunnelsSummary(state.activeTunnels),
            ),
          ),
        ..._buildWarningBanners(
          ref: ref,
          l: l,
          accounts: accounts,
          accountById: accountById,
          statuses: state.statuses,
          clashConfig: clashConfig,
        ),
        generateSection(
          title: l.tailscaleAccounts,
          footer: notes.isEmpty ? null : notes.join('\n'),
          last: !desktop,
          items: accounts.isEmpty
              ? [_emptyItem(l)]
              : [
                  for (final account in accounts)
                    _AccountRow(
                      key: ValueKey(account.id),
                      account: account,
                      phase: state.phases[account.id] ?? TailnetPhase.off,
                      status: state.statuses[account.id],
                      onOpenAccount: () => onOpenAccount(account),
                      onOpenStatus: () => onOpenStatus(account),
                      onSignOut: () => onSignOut(account),
                      onDelete: () => onDelete(account),
                      onToggleEnable: (value) => onToggleEnable(account, value),
                    ),
                ],
        ),
        if (desktop) const _TailscaleCliShimSection(),
      ],
    );
  }

  ({
    Map<String, MeshStatus?> statuses,
    Map<String, TailnetPhase> phases,
    int connectedCount,
    int onlinePeers,
    int activeTunnels,
    int enabledCount,
  })
  _collectState(WidgetRef ref, List<Tailscale> accounts) {
    final statuses = <String, MeshStatus?>{};
    final phases = <String, TailnetPhase>{};
    var connectedCount = 0;
    var onlinePeers = 0;
    var activeTunnels = 0;
    var enabledCount = 0;
    for (final account in accounts) {
      final phase = ref.watch(tailnetPhaseForProvider(account.id));
      final status = ref.watch(tailnetStatusForProvider(account.id)).current;
      phases[account.id] = phase;
      statuses[account.id] = status;
      if (account.enable) {
        enabledCount++;
        if (phase == TailnetPhase.connected) {
          connectedCount++;
          if (status != null) {
            onlinePeers += status.peers.where((p) => p.online).length;
          }
        }
        activeTunnels += account.tunnels.where((t) => t.enable).length;
      }
    }
    return (
      statuses: statuses,
      phases: phases,
      connectedCount: connectedCount,
      onlinePeers: onlinePeers,
      activeTunnels: activeTunnels,
      enabledCount: enabledCount,
    );
  }

  List<Widget> _buildWarningBanners({
    required WidgetRef ref,
    required AppLocalizations l,
    required List<Tailscale> accounts,
    required Map<String, Tailscale> accountById,
    required Map<String, MeshStatus?> statuses,
    required PatchClashConfig clashConfig,
  }) {
    final suffixConflicts = detectTailscaleSuffixConflicts(accounts);
    final drifts = detectMagicDnsDrifts(accounts, statuses);
    final portConflicts = detectTailscalePortConflicts(accounts, clashConfig);
    return [
      for (final conflict in suffixConflicts)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _WarningBanner(
            title: l.tailscaleSuffixConflictTitle,
            description: l.tailscaleSuffixConflictDesc(conflict.suffix),
            isError: true,
          ),
        ),
      for (final drift in drifts)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _WarningBanner(
            title: l.tailscaleSuffixDriftTitle,
            description: l.tailscaleSuffixDriftDesc(
              accountById[drift.accountId]?.displayName ?? drift.accountId,
              drift.expectedSuffix,
            ),
            isError: false,
            actionLabel: l.tailscaleFixSuffix,
            onAction: () => ref
                .read(setupActionProvider.notifier)
                .fixTailscaleSuffixDrift(drift.accountId, drift.expectedSuffix),
          ),
        ),
      for (final conflict in portConflicts)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _WarningBanner(
            title: l.tailscalePortConflictTitle,
            description: l.tailscalePortConflictDesc(conflict.port),
            isError: true,
          ),
        ),
    ];
  }

  Widget _emptyItem(AppLocalizations l) => ListItem(
    leading: const GlyphIcon(AppGlyphs.computer),
    title: Text(l.tailscaleNoAccounts),
    trailing: TonalButton(
      size: TonalButtonSize.compact,
      label: l.tailscaleAddAccount,
      onPressed: onAddAccount,
    ),
    onTap: onAddAccount,
  );
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.connectedText,
    required this.peersText,
    required this.tunnelsText,
  });

  final String connectedText;
  final String peersText;
  final String tunnelsText;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 8,
      children: [
        Expanded(child: _SummaryChip(label: connectedText)),
        Expanded(child: _SummaryChip(label: peersText)),
        Expanded(child: _SummaryChip(label: tunnelsText)),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Card(
      radius: AppCorner.lg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTextStyle.footnote
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: context.colorScheme.onSurface),
        ),
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({
    required this.title,
    required this.description,
    required this.isError,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String description;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final background = isError
        ? scheme.errorContainer
        : scheme.warningContainer;
    final foreground = isError
        ? scheme.onErrorContainer
        : scheme.onWarningContainer;
    return DecoratedBox(
      decoration: ShapeDecoration(color: background, shape: AppShape.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 12,
          children: [
            GlyphIcon(
              isError ? AppGlyphs.error : AppGlyphs.info,
              color: foreground,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: foreground),
                  ),
                  Text(
                    description,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: foreground),
                  ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null)
              TonalButton(
                size: TonalButtonSize.compact,
                label: actionLabel!,
                onPressed: onAction!,
              ),
          ],
        ),
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    super.key,
    required this.account,
    required this.phase,
    required this.status,
    required this.onOpenAccount,
    required this.onOpenStatus,
    required this.onSignOut,
    required this.onDelete,
    required this.onToggleEnable,
  });

  final Tailscale account;
  final TailnetPhase phase;
  final MeshStatus? status;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenStatus;
  final VoidCallback onSignOut;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggleEnable;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final running = account.enable && status?.state == MeshState.running;
    final suffixText = account.suffixes.isEmpty
        ? null
        : account.suffixes.length == 1
        ? account.suffixes.first
        : '${account.suffixes.first} +${account.suffixes.length - 1}';
    final subtitleParts = [
      account.effectiveOutbound,
      if (status != null && status!.name.isNotEmpty) status!.name,
      ?suffixText,
      if (account.enable) phase.label,
    ];
    final localPort = account.localProxyPort;
    return ContextMenuRegion(
      menuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.radar,
          label: l.status,
          onPressed: onOpenStatus,
        ),
        PopupMenuItem(
          glyph: AppGlyphs.settings,
          label: l.settings,
          onPressed: onOpenAccount,
        ),
        if (running)
          PopupMenuItem(
            glyph: AppGlyphs.account,
            label: l.signOut,
            onPressed: onSignOut,
          ),
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: l.delete,
          onPressed: onDelete,
        ),
      ],
      child: ListItem(
        leading: _AccountLeading(
          phase: phase,
          ring: context.raisedSurfaceLevel.colorOf(context.colorScheme),
        ),
        title: Row(
          spacing: 8,
          children: [
            TailscaleAccountDot(colorIndex: account.colorIndex, size: 8),
            Flexible(
              child: Text(
                account.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(subtitleParts.join(' · ')),
            if (localPort != null)
              RecordLabel(
                label: '127.0.0.1:$localPort',
                tone: RecordTone.neutral,
              ),
          ],
        ),
        trailing: Switch(value: account.enable, onChanged: onToggleEnable),
        onTap: onOpenAccount,
      ),
    );
  }
}

class _TailscaleCliShimSection extends ConsumerStatefulWidget {
  const _TailscaleCliShimSection();

  @override
  ConsumerState<_TailscaleCliShimSection> createState() =>
      _TailscaleCliShimSectionState();
}

class _TailscaleCliShimSectionState
    extends ConsumerState<_TailscaleCliShimSection> {
  bool _busy = false;

  Future<void> _toggle({required bool wasInstalled}) async {
    if (_busy) return;
    final l = context.appLocalizations;
    setState(() => _busy = true);
    try {
      final notifier = ref.read(tailscaleShimStateProvider.notifier);
      if (wasInstalled) {
        await notifier.uninstall();
      } else {
        await notifier.install();
      }
      dialogs.showBanner(
        wasInstalled
            ? l.tailscaleCliShimRemovedBanner
            : l.tailscaleCliShimInstalledBanner,
        level: BannerLevel.info,
      );
    } catch (error) {
      dialogs.showBanner(
        userFacingErrorMessage(error, l),
        level: BannerLevel.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final isDevBuild = ref.watch(isDeveloperBuildProvider);
    final check = ref.watch(tailscaleShimStateProvider).value;
    final isInstalled = check?.isInstalled ?? false;
    final subtitle = switch (check) {
      TailscaleShimCheck(
        status: TailscaleShimStatus.installed,
        :final installedPaths,
      )
          when installedPaths.isNotEmpty =>
        l.tailscaleCliShimInstalled(installedPaths.first),
      TailscaleShimCheck(
        status: TailscaleShimStatus.shadowedByOfficial,
        :final conflictingPath,
      ) =>
        l.tailscaleCliShimShadowed(conflictingPath ?? ''),
      TailscaleShimCheck(:final conflictingPath?) => l.tailscaleCliShimShadowed(
        conflictingPath,
      ),
      _ => l.tailscaleCliShimDesc,
    };
    final row = ListItem(
      leading: const GlyphIcon(AppGlyphs.code),
      title: Text(l.tailscaleCliShim),
      subtitle: Text(subtitle),
      trailing: TonalButton(
        size: TonalButtonSize.compact,
        label: isInstalled
            ? l.tailscaleCliShimRemove
            : l.tailscaleCliShimInstall,
        onPressed: isDevBuild || _busy
            ? null
            : () => unawaited(_toggle(wasInstalled: isInstalled)),
      ),
    );
    final item = isInstalled && check != null && check.installedPaths.isNotEmpty
        ? ContextMenuRegion(
            menuItems: [copyMenuItem(l.copy, check.installedPaths.first)],
            child: row,
          )
        : row;
    return generateSection(
      title: l.tailscaleCliCompat,
      footer: isDevBuild ? l.tailscaleCliShimDevNote : null,
      last: true,
      items: [item],
    );
  }
}

class _AccountLeading extends StatelessWidget {
  const _AccountLeading({required this.phase, required this.ring});

  final TailnetPhase phase;
  final Color ring;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: 28,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Center(child: GlyphIcon(AppGlyphs.computer)),
          Positioned.fill(
            child: TailnetBadge(phase: phase, ring: ring),
          ),
        ],
      ),
    ),
  );
}
