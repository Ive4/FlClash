import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/config/tailscale_devices.dart';
import 'package:fl_clash/views/tailscale/tailscale_identity.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _PeerEntry = ({
  Tailscale account,
  MeshStatus status,
  MeshPeer peer,
  String name,
});

class TailscaleDevicesTab extends ConsumerStatefulWidget {
  const TailscaleDevicesTab({super.key, required this.searchQuery});

  final String searchQuery;

  @override
  ConsumerState<TailscaleDevicesTab> createState() =>
      _TailscaleDevicesTabState();
}

class _TailscaleDevicesTabState extends ConsumerState<TailscaleDevicesTab> {
  String? _selectedAccountId;
  var _onlineOnly = false;
  var _exitNodesOnly = false;

  bool _matchesQuery(_PeerEntry entry, String query) {
    if (query.isEmpty) return true;
    final peer = entry.peer;
    return entry.name.toLowerCase().contains(query) ||
        peer.name.toLowerCase().contains(query) ||
        peer.dnsName.toLowerCase().contains(query) ||
        peer.os.toLowerCase().contains(query) ||
        entry.account.displayName.toLowerCase().contains(query) ||
        peer.addrs.any((a) => a.toLowerCase().contains(query)) ||
        peer.routes.any((r) => r.toLowerCase().contains(query));
  }

  ({List<_PeerEntry> entries, int totalPeers}) _collectEntries({
    required List<Tailscale> enabledAccounts,
    required String? effectiveAccountId,
    required String query,
  }) {
    final entries = <_PeerEntry>[];
    var totalPeers = 0;
    for (final account in enabledAccounts) {
      final status = ref.watch(tailnetStatusForProvider(account.id)).current;
      if (status == null) continue;
      totalPeers += status.peers.length;
      if (effectiveAccountId != null && account.id != effectiveAccountId) {
        continue;
      }
      for (final peer in status.peers) {
        final entry = (
          account: account,
          status: status,
          peer: peer,
          name: status.nameOf(peer),
        );
        if (_onlineOnly && !peer.online) continue;
        if (_exitNodesOnly && !peer.exitOption && status.exitNode != peer.id) {
          continue;
        }
        if (!_matchesQuery(entry, query)) continue;
        entries.add(entry);
      }
    }
    entries.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (byName != 0) return byName;
      final byAccount = a.account.id.compareTo(b.account.id);
      return byAccount != 0 ? byAccount : a.peer.id.compareTo(b.peer.id);
    });
    return (entries: entries, totalPeers: totalPeers);
  }

  List<Widget> _buildPeerSlivers({
    required AppLocalizations l,
    required List<_PeerEntry> allEntries,
    required int totalPeers,
    required bool hasFilters,
  }) {
    if (allEntries.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: generateSection(
            title: l.meshDevices,
            last: true,
            items: [
              ListItem(
                title: Text(
                  totalPeers > 0 && hasFilters
                      ? l.tailscaleNoMatchingDevices
                      : l.tailnetEmpty,
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final online = [
      for (final entry in allEntries)
        if (entry.peer.online) entry,
    ];
    final offline = [
      for (final entry in allEntries)
        if (!entry.peer.online) entry,
    ];
    Widget buildRow(_PeerEntry entry) => TailscalePeerItem(
      key: ValueKey((entry.account.id, entry.peer.id)),
      accountId: entry.account.id,
      peer: entry.peer,
      name: entry.name,
      isExit: entry.peer.id == entry.status.exitNode,
      accountName: entry.account.displayName,
      accountColorIndex: entry.account.colorIndex,
    );
    return [
      generateSliverSection(
        title: l.onlineDevices(online.length),
        items: online,
        itemBuilder: buildRow,
        last: offline.isEmpty,
      ),
      if (offline.isNotEmpty)
        generateSliverSection(
          title: l.offlineDevices(offline.length),
          items: offline,
          itemBuilder: buildRow,
          last: true,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final enabledAccounts = ref.watch(enabledTailscalesProvider);
    final effectiveAccountId =
        _selectedAccountId != null &&
            enabledAccounts.any((a) => a.id == _selectedAccountId)
        ? _selectedAccountId
        : null;
    final query = widget.searchQuery.trim().toLowerCase();
    final collected = _collectEntries(
      enabledAccounts: enabledAccounts,
      effectiveAccountId: effectiveAccountId,
      query: query,
    );
    final hasFilters =
        effectiveAccountId != null ||
        _onlineOnly ||
        _exitNodesOnly ||
        query.isNotEmpty;

    return Builder(
      builder: (context) {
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
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _FilterBar(
                          accounts: enabledAccounts,
                          selectedAccountId: effectiveAccountId,
                          onlineOnly: _onlineOnly,
                          exitNodesOnly: _exitNodesOnly,
                          onSelectAccount: (id) =>
                              setState(() => _selectedAccountId = id),
                          onToggleOnline: () =>
                              setState(() => _onlineOnly = !_onlineOnly),
                          onToggleExit: () =>
                              setState(() => _exitNodesOnly = !_exitNodesOnly),
                        ),
                      ),
                    ),
                    ..._buildPeerSlivers(
                      l: l,
                      allEntries: collected.entries,
                      totalPeers: collected.totalPeers,
                      hasFilters: hasFilters,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.accounts,
    required this.selectedAccountId,
    required this.onlineOnly,
    required this.exitNodesOnly,
    required this.onSelectAccount,
    required this.onToggleOnline,
    required this.onToggleExit,
  });

  final List<Tailscale> accounts;
  final String? selectedAccountId;
  final bool onlineOnly;
  final bool exitNodesOnly;
  final ValueChanged<String?> onSelectAccount;
  final VoidCallback onToggleOnline;
  final VoidCallback onToggleExit;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          if (accounts.length > 1) ...[
            _FilterChip(
              label: l.tailscaleAllAccounts,
              selected: selectedAccountId == null,
              onPressed: () => onSelectAccount(null),
            ),
            for (final account in accounts)
              _FilterChip(
                label: account.displayName,
                selected: selectedAccountId == account.id,
                dotColorIndex: account.colorIndex,
                onPressed: () => onSelectAccount(account.id),
              ),
          ],
          _FilterChip(
            label: l.tailscaleOnlineOnly,
            selected: onlineOnly,
            onPressed: onToggleOnline,
          ),
          _FilterChip(
            label: l.tailscaleExitNodesOnly,
            selected: exitNodesOnly,
            onPressed: onToggleExit,
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onPressed,
    this.dotColorIndex,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final int? dotColorIndex;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final fill = selected ? scheme.primary : SurfaceLevel.block.colorOf(scheme);
    final foreground = selected ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: PressSurface(
        shape: AppShape.full,
        fill: fill,
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (dotColorIndex != null)
                TailscaleAccountDot(colorIndex: dotColorIndex!, size: 8),
              Text(
                label,
                maxLines: 1,
                style: AppTextStyle.footnote
                    .of(context, emphasized: selected)
                    .copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
