import 'dart:async';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/tailscale/tailscale_cli_shim.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

class TailscaleShimManager extends ConsumerStatefulWidget {
  const TailscaleShimManager({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<TailscaleShimManager> createState() =>
      _TailscaleShimManagerState();
}

class _TailscaleShimManagerState extends ConsumerState<TailscaleShimManager> {
  TailscaleCliServer? _server;
  Future<void> _chain = Future.value();
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(isDeveloperBuildProvider, (_, _) => _scheduleSync());
    ref.listenManual(
      tailscalesSettingProvider.select((list) => list.isNotEmpty),
      (_, _) => _scheduleSync(),
    );
    ref.listenManual(
      tailscaleShimStateProvider.select((s) => s.value?.isInstalled ?? false),
      (_, _) => _scheduleSync(),
    );
    _scheduleSync();
  }

  void _scheduleSync() {
    if (_disposed || !mounted) return;
    final shouldRun =
        !ref.read(isDeveloperBuildProvider) &&
        (ref.read(tailscalesSettingProvider).isNotEmpty ||
            (ref.read(tailscaleShimStateProvider).value?.isInstalled ?? false));
    _chain = _chain
        .then((_) async {
          if (_disposed || !mounted) return;
          if (!shouldRun) {
            await _stopServer();
            return;
          }
          if (_server != null) return;
          final endpointDir = p.join(
            await appPath.homeDirPath,
            tailscaleShimDirName,
          );
          if (_disposed || !mounted) return;
          final server = await TailscaleCliServer.start(
            endpointDir: endpointDir,
            onCommand: _handleCommand,
          );
          if (_disposed || !mounted) {
            await server.close();
            return;
          }
          _server = server;
        })
        .catchError((Object _) {});
  }

  Future<void> _stopServer() async {
    final active = _server;
    _server = null;
    if (active != null) {
      await active.close();
    }
  }

  Future<TailscaleCliResult> _handleCommand(
    List<String> args, {
    String? requestedAccount,
  }) async {
    if (_disposed || !mounted) {
      return const TailscaleCliResult(
        exitCode: 1,
        stderr: 'Tailscale is stopped.\n',
      );
    }
    final accounts = ref.read(tailscalesSettingProvider);
    final tunEnabled = ref.read(patchClashConfigProvider).tun.enable;
    final statuses = await _loadStatuses(accounts);
    return evaluateTailscaleCli(
      args,
      snapshot: TailscaleCliSnapshot(
        accounts: accounts,
        statuses: statuses,
        tunEnabled: tunEnabled,
      ),
      requestedAccount: requestedAccount,
      pingPeer: (accountId, ip, {required timeout}) => ref
          .read(coreHandlerProvider)
          .api
          .pingPeer(
            ip,
            timeout: timeout,
            id: tailnetRpcId(accounts, accountId),
          ),
    );
  }

  Future<Map<String, MeshStatus?>> _loadStatuses(
    List<Tailscale> accounts,
  ) async {
    final statuses = <String, MeshStatus?>{};
    final connected =
        ref.read(isStartProvider) &&
        ref.read(coreStatusProvider) == CoreStatus.connected;
    if (!connected) return statuses;
    final api = ref.read(coreHandlerProvider).api;
    final enabled = [
      for (final account in accounts)
        if (account.enable) account,
    ];
    await Future.wait([
      for (final account in enabled)
        api
            .tailnetStatus(id: tailnetRpcId(accounts, account.id))
            .then<void>(
              (status) => statuses[account.id] = status,
              onError: (Object _) {
                if (!_disposed && mounted) {
                  statuses[account.id] = ref
                      .read(tailnetStatusForProvider(account.id))
                      .current;
                }
              },
            ),
    ]);
    return statuses;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stopServer());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
