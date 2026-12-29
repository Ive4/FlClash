import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/tailscale/tailscale_identity.dart';
import 'package:fl_clash/views/tailscale/tailscale_tunnel_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _pingTimeout = Duration(seconds: 5);

DateTime _time(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

class TailnetDevices extends ConsumerWidget {
  const TailnetDevices({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final String effectiveId =
        accountId ?? ref.watch(tailscaleSettingProvider.select((s) => s.id));
    final status = ref.watch(tailnetStatusForProvider(effectiveId)).current;
    final names = {
      if (status != null)
        for (final peer in status.peers) peer.id: status.nameOf(peer),
    };
    final peers = [...?status?.peers]
      ..sort((a, b) {
        final order = names[a.id]!.toLowerCase().compareTo(
          names[b.id]!.toLowerCase(),
        );
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    if (peers.isEmpty) {
      return SliverToBoxAdapter(
        child: generateSection(
          title: l.meshDevices,
          items: [ListItem(title: Text(l.tailnetEmpty))],
        ),
      );
    }
    final online = peers.where((p) => p.online).toList();
    final offline = peers.where((p) => !p.online).toList();
    Widget row(MeshPeer peer) => TailscalePeerItem(
      accountId: effectiveId,
      peer: peer,
      name: names[peer.id]!,
      isExit: peer.id == status?.exitNode,
      key: ValueKey(peer.id),
    );
    return SliverMainAxisGroup(
      slivers: [
        generateSliverSection(
          title: l.onlineDevices(online.length),
          items: online,
          itemBuilder: row,
        ),
        generateSliverSection(
          title: l.offlineDevices(offline.length),
          items: offline,
          itemBuilder: row,
          last: true,
        ),
      ],
    );
  }
}

class TailscalePeerItem extends StatelessWidget {
  const TailscalePeerItem({
    required this.accountId,
    required this.peer,
    required this.name,
    required this.isExit,
    this.accountName,
    this.accountColorIndex,
    super.key,
  });

  final String accountId;
  final MeshPeer peer;
  final String name;
  final bool isExit;
  final String? accountName;
  final int? accountColorIndex;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final address = peer.addrs.firstOrNull;
    final badge = isExit
        ? l.tailnetCurrentExit
        : peer.exitOption
        ? l.tailnetExitOption
        : peer.routes.isEmpty
        ? null
        : l.tailnetRouteCount(peer.routes.length);
    final Widget? subtitle = accountName != null
        ? Row(
            spacing: 6,
            children: [
              TailscaleAccountDot(colorIndex: accountColorIndex ?? 0, size: 8),
              Flexible(
                child: Text(
                  address == null ? accountName! : '$accountName · $address',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          )
        : address == null
        ? null
        : Text(address);
    return ListItem(
      leading: const GlyphIcon(AppGlyphs.computer),
      title: Text(name),
      subtitle: subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: infoSectionContentGap,
        children: [
          if (badge != null)
            Flexible(
              child: RecordLabel(
                label: badge,
                tone: isExit ? RecordTone.success : RecordTone.neutral,
              ),
            ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      onTap: () => unawaited(
        showNestedSheet<void>(
          context,
          builder: (_) => TailscalePeerSheet(accountId: accountId, id: peer.id),
        ),
      ),
    );
  }
}

class TailscalePeerSheet extends ConsumerWidget {
  const TailscalePeerSheet({
    super.key,
    required this.accountId,
    required this.id,
  });

  final String accountId;
  final String id;

  Future<void> _forwardPort(
    BuildContext context,
    WidgetRef ref,
    Tailscale account,
    String targetHost,
    String name,
  ) async {
    final accounts = ref.read(tailscalesSettingProvider);
    final clashConfig = ref.read(patchClashConfigProvider);
    final result = await showTailscaleTunnelSheet(
      context,
      accounts: accounts,
      clashConfig: clashConfig,
      initialAccountId: account.id,
      initialTargetHost: targetHost.isEmpty ? null : targetHost,
      initialName: name,
    );
    if (result == null || !context.mounted) return;
    ref
        .read(setupActionProvider.notifier)
        .upsertTailscaleTunnel(result.accountId, result.tunnel);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final status = ref.watch(tailnetStatusForProvider(accountId)).current;
    final peer = status?.peers.where((item) => item.id == id).firstOrNull;
    if (status == null || peer == null) {
      return DetailSheet(
        title: l.meshDevices,
        child: Center(child: Text(l.tailnetPeerGone)),
      );
    }
    final account = ref.watch(tailnetAccountProvider(accountId));
    final dnsName = peer.dnsName.endsWith('.')
        ? peer.dnsName.substring(0, peer.dnsName.length - 1)
        : peer.dnsName;
    final address = peer.addrs.firstOrNull;
    final name = status.nameOf(peer);
    final targetHost = address == null
        ? dnsName
        : address.split('/').first.trim();
    final hasActions = account != null;
    final hasPing = peer.online && address != null;
    return DetailSheet(
      title: name,
      child: Builder(
        builder: (context) => SectionsView(
          children: [
            generateSection(
              last: !hasPing && !hasActions,
              items: [
                DetailRow.text(
                  title: l.deviceName,
                  value: name,
                  copyable: true,
                ),
                if (peer.exitOption || status.exitNode == id)
                  DetailRow.text(
                    title: l.exitNode,
                    value: status.exitNode == id
                        ? l.tailnetCurrentExit
                        : l.tailnetExitOption,
                  ),
                for (final item in peer.addrs)
                  DetailRow.text(title: l.address, value: item, copyable: true),
                if (dnsName.isNotEmpty)
                  DetailRow.stacked(
                    title: l.domain,
                    value: dnsName,
                    copyable: true,
                  ),
                if (peer.os.isNotEmpty)
                  DetailRow.text(title: l.system, value: peer.os),
                if (peer.routes.isNotEmpty)
                  DetailRow.stacked(
                    title: l.subnetRoutes,
                    value: peer.routes.join('\n'),
                    copyable: true,
                  ),
                if (!peer.online && peer.lastSeen > 0)
                  DetailRow.text(
                    title: l.status,
                    value: l.lastSeenAt(_time(peer.lastSeen).show),
                  ),
                if (peer.keyExpiry > 0)
                  DetailRow.text(
                    title: l.keyExpiry,
                    value: _time(peer.keyExpiry).show,
                  ),
              ],
            ),
            if (hasPing)
              generateSection(
                last: !hasActions,
                items: [
                  _PingItem(
                    address,
                    accountId: accountId,
                    key: ValueKey((accountId, address)),
                  ),
                ],
              ),
            if (hasActions)
              generateSection(
                last: true,
                items: [
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.code),
                    title: Text(l.tailscaleCopySsh),
                    onTap: () {
                      final mixedPort = ref.read(
                        patchClashConfigProvider.select((s) => s.mixedPort),
                      );
                      final command = generatePeerSshCommand(
                        account: account,
                        peer: peer,
                        status: status,
                        fallbackMixedPort: mixedPort,
                      );
                      unawaited(dialogs.copy(command));
                    },
                  ),
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.swap),
                    title: Text(l.tailscaleForwardPort),
                    onTap: () => unawaited(
                      _forwardPort(context, ref, account, targetHost, name),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _PingItem extends ConsumerStatefulWidget {
  const _PingItem(this.address, {required this.accountId, super.key});

  final String address;
  final String accountId;

  @override
  ConsumerState<_PingItem> createState() => _PingItemState();
}

class _PingItemState extends ConsumerState<_PingItem> {
  var _pinging = false;
  MeshPingResult? _result;
  String? _error;

  Future<void> _ping() async {
    if (_pinging) {
      return;
    }
    setState(() => _pinging = true);
    MeshPingResult? result;
    String? error;
    try {
      final rpcId = tailnetRpcId(
        ref.read(tailscalesSettingProvider),
        widget.accountId,
      );
      result = await ref
          .read(coreHandlerProvider)
          .api
          .pingPeer(widget.address, timeout: _pingTimeout, id: rpcId);
    } catch (e) {
      error = compactError(e);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _pinging = false;
      _result = result;
      _error = error;
    });
  }

  String? get _label {
    final result = _result;
    if (result == null) {
      return _error;
    }
    final appLocalizations = context.appLocalizations;
    final path = switch (result.path) {
      MeshPath.direct => appLocalizations.direct,
      MeshPath.relay => appLocalizations.pingRelayed(result.via),
      MeshPath.peer => appLocalizations.pingViaPeer(result.via),
    };
    return '$path ${result.latency.inMilliseconds} ms';
  }

  @override
  Widget build(BuildContext context) {
    final label = _label;
    return ListItem(
      title: Text(context.appLocalizations.ping),
      subtitle: label == null ? null : Text(label),
      trailing: _pinging
          ? const ActivityIndicator(size: 20)
          : const GlyphIcon(AppGlyphs.radar),
      onTap: () => unawaited(_ping()),
    );
  }
}
