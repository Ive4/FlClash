import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tailscale_identity.dart';
import 'tailscale_snippets_sheet.dart';
import 'tailscale_tunnel_sheet.dart';

typedef _TunnelEntry = ({Tailscale account, TailscaleTunnel tunnel});

class TailscaleTunnelsTab extends ConsumerWidget {
  const TailscaleTunnelsTab({super.key});

  Future<void> _openTunnelSheet(
    BuildContext context,
    WidgetRef ref, {
    Tailscale? account,
    TailscaleTunnel? existing,
  }) async {
    final accounts = ref.read(tailscalesSettingProvider);
    if (accounts.isEmpty) return;
    final clashConfig = ref.read(patchClashConfigProvider);
    final saved = await showTailscaleTunnelSheet(
      context,
      accounts: accounts,
      clashConfig: clashConfig,
      initialAccountId: account?.id,
      existing: existing,
    );
    if (saved == null || !context.mounted) return;
    ref
        .read(setupActionProvider.notifier)
        .upsertTailscaleTunnel(saved.accountId, saved.tunnel);
  }

  Future<void> _confirmDeleteTunnel(
    BuildContext context,
    WidgetRef ref,
    _TunnelEntry entry,
  ) async {
    final l = context.appLocalizations;
    final label = entry.tunnel.name.trim().isNotEmpty
        ? entry.tunnel.name.trim()
        : '${entry.tunnel.targetHost}:${entry.tunnel.targetPort}';
    final confirmed = await dialogs.showMessage(
      context: context,
      title: l.tailscaleDeleteTunnel,
      message: TextSpan(text: l.tailscaleDeleteTunnelConfirm(label)),
      confirmText: l.delete,
      destructive: true,
    );
    if (confirmed != true || !context.mounted) return;
    ref
        .read(setupActionProvider.notifier)
        .removeTailscaleTunnel(entry.account.id, entry.tunnel.id);
  }

  Future<void> _editLocalProxyPort(
    BuildContext context,
    WidgetRef ref,
    Tailscale account,
  ) async {
    final l = context.appLocalizations;
    final accounts = ref.read(tailscalesSettingProvider);
    final clashConfig = ref.read(patchClashConfigProvider);
    final result = await dialogs.showCommonDialog<String>(
      context: context,
      child: InputDialog(
        title: l.tailscaleLocalProxyPort,
        value: account.localProxyPort?.toString() ?? '',
        hintText: l.tailscaleLocalProxyPortHint,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        validator: (text) {
          final trimmed = text?.trim() ?? '';
          if (trimmed.isEmpty) return null;
          final port = int.tryParse(trimmed);
          if (port == null || port < 1024 || port > 65535) {
            return l.tailscalePortInvalid;
          }
          final candidateAccounts = [
            for (final item in accounts)
              if (item.id == account.id)
                item.copyWith(enable: true, localProxyPort: port)
              else
                item,
          ];
          final conflict = detectTailscalePortConflicts(
            candidateAccounts,
            clashConfig,
          ).any((c) => c.port == port);
          if (conflict) return l.tailscalePortInUse(port);
          return null;
        },
      ),
    );
    if (result == null || !context.mounted) return;
    final trimmed = result.trim();
    final nextPort = trimmed.isEmpty ? null : int.tryParse(trimmed);
    if (nextPort == account.localProxyPort) return;
    ref
        .read(setupActionProvider.notifier)
        .updateTailscaleAccess(
          account.id,
          (current) => current.copyWith(localProxyPort: nextPort),
        );
  }

  void _openSnippet(
    BuildContext context,
    WidgetRef ref,
    TailscaleSnippetKind kind,
  ) {
    final accounts = ref.read(tailscalesSettingProvider);
    final statuses = {
      for (final account in accounts)
        account.id: ref.read(tailnetStatusForProvider(account.id)).current,
    };
    final fallbackMixedPort = ref.read(
      patchClashConfigProvider.select((c) => c.mixedPort),
    );
    unawaited(
      showTailscaleSnippetsSheet(
        context,
        kind: kind,
        accounts: accounts,
        statuses: statuses,
        fallbackMixedPort: fallbackMixedPort,
      ),
    );
  }

  Widget _buildDevBuildNote(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: infoSectionSpacing),
        child: Card(
          shape: AppShape.all(AppCorner.lg),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              spacing: 12,
              children: [
                GlyphIcon(
                  AppGlyphs.info,
                  color: context.colorScheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    context.appLocalizations.tailscaleDevBuildListenersNote,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: context.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTunnelsSection(
    BuildContext context,
    WidgetRef ref,
    List<Tailscale> accounts,
    List<_TunnelEntry> entries,
  ) {
    final l = context.appLocalizations;
    final addActions = [
      if (accounts.isNotEmpty)
        IconButtonData(
          glyph: AppGlyphs.addCircle,
          tooltip: l.tailscaleAddTunnel,
          onPressed: () => unawaited(_openTunnelSheet(context, ref)),
        ),
    ];
    if (entries.isEmpty) {
      return SliverToBoxAdapter(
        child: generateSection(
          title: l.tailscaleTunnels,
          actions: addActions,
          items: [
            ListItem(
              leading: const GlyphIcon(AppGlyphs.swap),
              title: Text(l.tailscaleNoTunnels),
              trailing: accounts.isEmpty
                  ? null
                  : const GlyphIcon(AppGlyphs.addCircle),
              onTap: accounts.isEmpty
                  ? null
                  : () => unawaited(_openTunnelSheet(context, ref)),
            ),
          ],
        ),
      );
    }
    return generateSliverSection<_TunnelEntry>(
      title: l.tailscaleTunnels,
      actions: addActions,
      items: entries,
      itemBuilder: (entry) => _TunnelRow(
        key: ValueKey('${entry.account.id}:${entry.tunnel.id}'),
        entry: entry,
        onEdit: () => unawaited(
          _openTunnelSheet(
            context,
            ref,
            account: entry.account,
            existing: entry.tunnel,
          ),
        ),
        onDelete: () => unawaited(_confirmDeleteTunnel(context, ref, entry)),
      ),
    );
  }

  Widget _buildSnippetsSection(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return SliverToBoxAdapter(
      child: generateSection(
        title: l.tailscaleQuickSnippets,
        last: true,
        items: [
          ListItem(
            leading: const GlyphIcon(AppGlyphs.dns),
            title: Text(l.tailscalePacScript),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: () => _openSnippet(context, ref, TailscaleSnippetKind.pac),
          ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.code),
            title: Text(l.tailscaleSshConfig),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: () =>
                _openSnippet(context, ref, TailscaleSnippetKind.sshConfig),
          ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.layers),
            title: Text(l.tailscaleShellEnv),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: () =>
                _openSnippet(context, ref, TailscaleSnippetKind.shellEnv),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final accounts = ref.watch(tailscalesSettingProvider);
    for (final account in accounts) {
      ref.watch(
        tailnetStatusForProvider(account.id).select((value) => value.current),
      );
    }
    final isDevBuild = ref.watch(isDeveloperBuildProvider);
    final entries = <_TunnelEntry>[
      for (final account in accounts)
        for (final tunnel in account.tunnels)
          (account: account, tunnel: tunnel),
    ];

    return ArrivalCacheExtentBuilder(
      builder: (cache) => CustomScrollView(
        scrollCacheExtent: cache,
        slivers: [
          SliverSections(
            bottom: context.listInsets.margin,
            slivers: [
              if (isDevBuild) _buildDevBuildNote(context),
              _buildTunnelsSection(context, ref, accounts, entries),
              if (accounts.isNotEmpty)
                generateSliverSection<Tailscale>(
                  title: l.tailscaleLocalProxies,
                  items: accounts,
                  itemBuilder: (account) => _LocalProxyRow(
                    key: ValueKey('proxy:${account.id}'),
                    account: account,
                    onEdit: () =>
                        unawaited(_editLocalProxyPort(context, ref, account)),
                  ),
                ),
              _buildSnippetsSection(context, ref),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatTarget(String host, int port) {
  final trimmed = host.trim();
  final formattedHost = trimmed.contains(':') && !trimmed.startsWith('[')
      ? '[$trimmed]'
      : trimmed;
  return '$formattedHost:$port';
}

class _TunnelRow extends ConsumerWidget {
  const _TunnelRow({
    super.key,
    required this.entry,
    required this.onEdit,
    required this.onDelete,
  });

  final _TunnelEntry entry;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final tunnel = entry.tunnel;
    final account = entry.account;
    final endpoint = '127.0.0.1:${tunnel.localPort}';
    final target = _formatTarget(tunnel.targetHost, tunnel.targetPort);
    final displayTitle = tunnel.name.trim().isNotEmpty
        ? tunnel.name.trim()
        : target;
    return ContextMenuRegion(
      menuItems: [
        copyMenuItem(l.tailscaleCopyEndpoint, endpoint),
        PopupMenuItem(
          glyph: AppGlyphs.edit,
          label: l.tailscaleEditTunnel,
          onPressed: onEdit,
        ),
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: l.tailscaleDeleteTunnel,
          onPressed: onDelete,
        ),
      ],
      child: ListItem(
        leading: TailscaleAccountDot(colorIndex: account.colorIndex),
        title: Row(
          spacing: infoSectionContentGap,
          children: [
            Flexible(
              child: Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            RecordLabel(
              label: tunnelProtocolLabel(tunnel.network),
              tone: RecordTone.neutral,
            ),
          ],
        ),
        subtitle: Text(
          '$endpoint → $target',
          style: context.listSubtitleStyle.toTabular,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            MinIconButtonTheme(
              child: IconButton(
                tooltip: l.tailscaleCopyEndpoint,
                icon: const GlyphIcon(AppGlyphs.copy),
                onPressed: () => unawaited(dialogs.copy(endpoint)),
              ),
            ),
            Switch(
              value: tunnel.enable,
              onChanged: (value) => ref
                  .read(setupActionProvider.notifier)
                  .toggleTailscaleTunnel(account.id, tunnel.id, value),
            ),
          ],
        ),
        onTap: onEdit,
      ),
    );
  }
}

class _LocalProxyRow extends StatelessWidget {
  const _LocalProxyRow({
    super.key,
    required this.account,
    required this.onEdit,
  });

  final Tailscale account;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final port = account.localProxyPort;
    final hasPort = port != null && port > 0;
    final url = hasPort ? 'http://127.0.0.1:$port' : null;
    return ListItem(
      leading: TailscaleAccountDot(colorIndex: account.colorIndex),
      title: Text(account.displayName),
      subtitle: Text(
        hasPort ? '127.0.0.1:$port' : l.none,
        style: context.listSubtitleStyle.toTabular,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (url != null)
            MinIconButtonTheme(
              child: IconButton(
                tooltip: l.copy,
                icon: const GlyphIcon(AppGlyphs.copy),
                onPressed: () => unawaited(dialogs.copy(url)),
              ),
            ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      onTap: onEdit,
    );
  }
}
