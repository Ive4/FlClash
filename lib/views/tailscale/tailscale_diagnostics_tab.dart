import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tailscale_identity.dart';

const _pingTimeout = Duration(seconds: 5);
const _portTimeout = Duration(seconds: 1);

Future<bool> _defaultPortProbe(int port) async {
  Socket? socket;
  try {
    socket = await Socket.connect('127.0.0.1', port, timeout: _portTimeout);
    return true;
  } catch (_) {
    return false;
  } finally {
    socket?.destroy();
  }
}

typedef _PortProbeTarget = ({int port, String label});

class TailscaleDiagnosticsTab extends ConsumerStatefulWidget {
  const TailscaleDiagnosticsTab({super.key, this.initialQuery, this.portProbe});

  final String? initialQuery;
  final Future<bool> Function(int port)? portProbe;

  @override
  ConsumerState<TailscaleDiagnosticsTab> createState() =>
      _TailscaleDiagnosticsTabState();
}

class _TailscaleDiagnosticsTabState
    extends ConsumerState<TailscaleDiagnosticsTab> {
  late final TextEditingController _hostController;
  var _runToken = 0;
  TailscaleRouteResult? _result;
  List<String> _conflictingAccountNames = const [];
  var _pingRunning = false;
  String? _pingTargetIp;
  MeshPingResult? _pingResult;
  String? _pingError;
  List<_PortProbeTarget> _portTargets = const [];
  final _portStates = <int, bool?>{};
  var _portsRunning = false;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.initialQuery ?? '');
  }

  @override
  void didUpdateWidget(TailscaleDiagnosticsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialQuery;
    if (next != null && next != oldWidget.initialQuery && next.isNotEmpty) {
      _hostController.text = next;
    }
  }

  @override
  void dispose() {
    _hostController.dispose();
    super.dispose();
  }

  String _stripCidr(String address) {
    final slash = address.indexOf('/');
    return (slash < 0 ? address : address.substring(0, slash)).trim();
  }

  List<_PortProbeTarget> _collectPortTargets(
    TailscaleRouteResult result,
    PatchClashConfig clashConfig,
  ) {
    final targets = <_PortProbeTarget>[];
    final seen = <int>{};
    final proxyPort = result.effectiveLocalProxyPort;
    if (proxyPort != null && proxyPort > 0 && seen.add(proxyPort)) {
      targets.add((
        port: proxyPort,
        label: result.account?.displayName ?? 'local-proxy',
      ));
    } else if (result.account != null &&
        clashConfig.mixedPort > 0 &&
        seen.add(clashConfig.mixedPort)) {
      targets.add((port: clashConfig.mixedPort, label: 'mixed-port'));
    }
    for (final tunnel in result.matchingTunnels) {
      if (tunnel.localPort > 0 && seen.add(tunnel.localPort)) {
        final label = tunnel.name.trim().isNotEmpty
            ? tunnel.name.trim()
            : '${tunnel.targetHost}:${tunnel.targetPort}';
        targets.add((port: tunnel.localPort, label: label));
      }
    }
    return targets;
  }

  Future<void> _run() async {
    final query = _hostController.text.trim();
    if (query.isEmpty) return;
    final token = ++_runToken;
    final accounts = ref.read(tailscalesSettingProvider);
    final clashConfig = ref.read(patchClashConfigProvider);
    final statuses = {
      for (final account in accounts)
        account.id: ref.read(tailnetStatusForProvider(account.id)).current,
    };
    final result = resolveTailscaleRoute(
      input: query,
      accounts: accounts,
      statuses: statuses,
    );
    final namesById = {
      for (final account in accounts) account.id: account.displayName,
    };
    final conflictingNames = [
      for (final id in result.conflictingAccountIds) namesById[id] ?? id,
    ];
    final rawPeerIp = result.peer?.addrs.firstOrNull;
    final peerIp = rawPeerIp == null ? null : _stripCidr(rawPeerIp);
    final shouldPing =
        result.account != null && peerIp != null && peerIp.isNotEmpty;
    final portTargets = _collectPortTargets(result, clashConfig);

    setState(() {
      _result = result;
      _conflictingAccountNames = conflictingNames;
      _pingRunning = shouldPing;
      _pingTargetIp = shouldPing ? peerIp : null;
      _pingResult = null;
      _pingError = null;
      _portTargets = portTargets;
      _portStates
        ..clear()
        ..addEntries([
          for (final target in portTargets) MapEntry(target.port, null),
        ]);
      _portsRunning = portTargets.isNotEmpty;
    });

    final futures = <Future<void>>[];
    if (shouldPing) {
      futures.add(_runPing(token, accounts, result.account!, peerIp));
    }
    if (portTargets.isNotEmpty) {
      futures.add(_runPortProbes(token, portTargets));
    }
    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }
  }

  Future<void> _runPing(
    int token,
    List<Tailscale> accounts,
    Tailscale account,
    String peerIp,
  ) async {
    MeshPingResult? pingResult;
    String? pingError;
    try {
      final rpcId = tailnetRpcId(accounts, account.id);
      pingResult = await ref
          .read(coreHandlerProvider)
          .api
          .pingPeer(peerIp, timeout: _pingTimeout, id: rpcId);
    } catch (error) {
      pingError = compactError(error);
    }
    if (!mounted || token != _runToken) return;
    setState(() {
      _pingRunning = false;
      _pingResult = pingResult;
      _pingError = pingError;
    });
  }

  Future<void> _runPortProbes(int token, List<_PortProbeTarget> targets) async {
    final probe = widget.portProbe ?? _defaultPortProbe;
    final results = await Future.wait([
      for (final target in targets)
        probe(target.port).then((open) => (target.port, open)),
    ]);
    if (!mounted || token != _runToken) return;
    setState(() {
      _portsRunning = false;
      for (final (port, open) in results) {
        _portStates[port] = open;
      }
    });
  }

  String _matchReasonLabel(BuildContext context, TailscaleRouteMatchKind kind) {
    final l = context.appLocalizations;
    return switch (kind) {
      TailscaleRouteMatchKind.peerIp ||
      TailscaleRouteMatchKind.peerFqdn ||
      TailscaleRouteMatchKind.peerShortname => l.tailscaleDiagMatchExactPeer,
      TailscaleRouteMatchKind.configuredSuffix => l.tailscaleDiagMatchSuffix,
      TailscaleRouteMatchKind.magicDnsSuffix => l.tailscaleDiagMatchMagicDns,
      TailscaleRouteMatchKind.ambiguousConflict => l.tailscaleDiagAmbiguous,
      TailscaleRouteMatchKind.unmatched => l.tailscaleDiagUnmatched,
    };
  }

  String _pingPathText(BuildContext context, MeshPingResult result) {
    final l = context.appLocalizations;
    final path = switch (result.path) {
      MeshPath.direct => l.direct,
      MeshPath.relay => l.pingRelayed(result.via),
      MeshPath.peer => l.pingViaPeer(result.via),
    };
    return '$path · ${result.latency.inMilliseconds} ms';
  }

  Widget _buildInputRow(BuildContext context) {
    final l = context.appLocalizations;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: infoSectionSpacing),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 12,
          children: [
            Expanded(
              child: TextFormField(
                controller: _hostController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: l.tailscaleDiagHostHint),
                onFieldSubmitted: (_) => unawaited(_run()),
              ),
            ),
            FilledButton.icon(
              onPressed: () => unawaited(_run()),
              icon: const GlyphIcon(AppGlyphs.radar, fill: 1),
              label: Text(l.tailscaleDiagRun),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteResultSection(
    BuildContext context,
    TailscaleRouteResult result,
  ) {
    final l = context.appLocalizations;
    final account = result.account;
    final peer = result.peer;
    return SliverToBoxAdapter(
      child: generateSection(
        title: l.tailscaleDiagnostics,
        last: _pingTargetIp == null && _portTargets.isEmpty,
        items: [
          DetailRow(
            title: l.tailscaleDiagOwningAccount,
            value: account != null
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      TailscaleAccountDot(colorIndex: account.colorIndex),
                      Flexible(
                        child: Text(
                          account.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  )
                : Text(
                    result.kind == TailscaleRouteMatchKind.ambiguousConflict
                        ? _conflictingAccountNames.join(', ')
                        : l.tailscaleDiagUnmatched,
                    style: context.listValueStyle.copyWith(
                      color:
                          result.kind ==
                              TailscaleRouteMatchKind.ambiguousConflict
                          ? context.colorScheme.warning
                          : context.colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
          DetailRow.text(
            title: l.tailscaleDiagMatchReason,
            value: _matchReasonLabel(context, result.kind),
          ),
          if (result.matchedRule case final rule? when rule.isNotEmpty)
            DetailRow.stacked(title: l.rules, value: rule, copyable: true),
          if (peer != null) ...[
            DetailRow(
              title: l.meshDevices,
              value: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Flexible(
                    child: Text(
                      l.tailscaleDiagPeerVisible,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  RecordLabel(
                    label: peer.online ? l.connected : l.disconnected,
                    tone: peer.online ? RecordTone.success : RecordTone.neutral,
                  ),
                ],
              ),
            ),
            for (final addr in peer.addrs)
              DetailRow.text(title: l.address, value: addr, copyable: true),
            if (peer.os.isNotEmpty)
              DetailRow.text(title: l.system, value: peer.os),
            if (peer.exitOption)
              DetailRow.text(title: l.exitNode, value: l.tailnetExitOption),
          ] else if (account != null)
            DetailRow.text(
              title: l.meshDevices,
              value: l.tailscaleDiagPeerNotFound,
            ),
        ],
      ),
    );
  }

  Widget _buildPathProbeSection(BuildContext context, String pingTargetIp) {
    final l = context.appLocalizations;
    final pingResult = _pingResult;
    final pingError = _pingError;
    return SliverToBoxAdapter(
      child: generateSection(
        title: l.tailscaleDiagPathProbe,
        last: _portTargets.isEmpty,
        items: [
          ListItem(
            leading: const GlyphIcon(AppGlyphs.radar),
            title: Text(pingTargetIp),
            subtitle: _pingRunning
                ? null
                : pingResult != null
                ? Text(
                    _pingPathText(context, pingResult),
                    style: context.listSubtitleStyle.toTabular,
                  )
                : pingError != null
                ? Text(
                    pingError,
                    style: context.listSubtitleStyle.copyWith(
                      color: context.colorScheme.error,
                    ),
                  )
                : null,
            trailing: _pingRunning
                ? const ActivityIndicator(size: 18)
                : pingResult != null
                ? RecordLabel(
                    label: pingResult.path == MeshPath.direct
                        ? l.direct
                        : pingResult.via,
                    tone: pingResult.path == MeshPath.direct
                        ? RecordTone.success
                        : RecordTone.warning,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildPortProbeSection(BuildContext context) {
    final l = context.appLocalizations;
    return generateSliverSection<_PortProbeTarget>(
      title: l.tailscaleDiagPortProbe,
      last: true,
      items: _portTargets,
      itemBuilder: (target) {
        final open = _portStates[target.port];
        return ListItem(
          key: ValueKey('probe:${target.port}'),
          leading: const GlyphIcon(AppGlyphs.connections),
          title: Text(
            '127.0.0.1:${target.port}',
            style: context.listTitleStyle.toTabular,
          ),
          subtitle: Text(target.label),
          trailing: open == null && _portsRunning
              ? const ActivityIndicator(size: 18)
              : RecordLabel(
                  label: open == true
                      ? l.tailscaleDiagPortListening
                      : l.tailscaleDiagPortClosed,
                  tone: open == true ? RecordTone.success : RecordTone.warning,
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(tailscalesSettingProvider);
    for (final account in accounts) {
      ref.watch(
        tailnetStatusForProvider(account.id).select((value) => value.current),
      );
    }
    final result = _result;
    final pingTargetIp = _pingTargetIp;
    return ArrivalCacheExtentBuilder(
      builder: (cache) => CustomScrollView(
        scrollCacheExtent: cache,
        slivers: [
          SliverSections(
            bottom: context.listInsets.margin,
            slivers: [
              _buildInputRow(context),
              if (result != null) ...[
                _buildRouteResultSection(context, result),
                if (pingTargetIp != null)
                  _buildPathProbeSection(context, pingTargetIp),
                if (_portTargets.isNotEmpty) _buildPortProbeSection(context),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
