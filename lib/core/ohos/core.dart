import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'transport.dart';
import 'vpn_bridge.dart';

class OhosCore extends CoreBackend {
  static OhosCore? _instance;

  final OhosVpnBridge _bridge;
  final OhosSocketFrameChannel _channel;
  final CoreClient _client;
  @override
  final CoreApi api;

  final StreamController<String> _crashController =
      StreamController<String>.broadcast();
  late final StreamSubscription<ChannelEvent> _eventsSubscription;

  bool _connected = false;
  bool _vpnRunning = false;
  VpnOptions? _runningVpnOptions;
  Future<CoreLifecycleResult>? _closeOperation;
  Future<void> _lastOperation = Future<void>.value();
  int _lifecycleRevision = 0;

  bool get _closed => _closeOperation != null;

  bool get vpnRunning => _vpnRunning;

  VpnOptions? get runningVpnOptions => _runningVpnOptions;

  factory OhosCore() => _instance ??= OhosCore._create();

  factory OhosCore._create() {
    final bridge = OhosVpnBridge();
    final channel = OhosSocketFrameChannel(
      bridge: bridge,
      tempDirResolver: () => appPath.tempPath,
    );
    final client = CoreClient(channel, debug: kDebugMode);
    return OhosCore.scoped(
      bridge: bridge,
      channel: channel,
      client: client,
      api: RpcCoreApi(client),
    );
  }

  OhosCore.scoped({
    required OhosVpnBridge bridge,
    required OhosSocketFrameChannel channel,
    required CoreClient client,
    CoreApi? api,
  }) : _bridge = bridge,
       _channel = channel,
       _client = client,
       api = api ?? RpcCoreApi(client) {
    _eventsSubscription = _channel.events.listen(_onChannelEvent);
  }

  @override
  Stream<String> get crashes => _crashController.stream;

  void _onChannelEvent(ChannelEvent event) {
    if (event is ChannelDisconnected && _connected && !_closed) {
      _connected = false;
      commonPrint.log(
        'OHOS core session lost (generation ${event.generation}): ${event.error}',
        logLevel: LogLevel.warning,
      );
      _crashController.add(
        coreSessionLostMessage(event.error, currentAppLocalizations),
      );
    }
  }

  Future<CoreLifecycleResult> _enqueue(
    Future<CoreLifecycleResult> Function(int revision) transition,
  ) {
    final revision = ++_lifecycleRevision;
    final result = _lastOperation.then((_) => transition(revision));
    _lastOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<CoreLifecycleResult> _requestRun(
    Future<CoreLifecycleResult> Function(int revision) transition,
  ) => _closed
      ? Future.error(StateError('OHOS core lifecycle is closed'))
      : _enqueue(transition);

  @override
  int get lifecycleRevision => _lifecycleRevision;

  @override
  Future<CoreLifecycleResult> start() => _requestRun(_start);

  Future<CoreLifecycleResult> _start(int revision) async {
    if (_connected) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    if (_closed) {
      return _superseded(revision);
    }
    await _channel.connectCore();
    await _client.ready();
    if (_closed) {
      _channel.disconnect();
      return _superseded(revision);
    }
    _connected = true;
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> restart() => _requestRun((revision) async {
    await _stop(revision);
    return _start(revision);
  });

  Future<CoreLifecycleResult> _stop(int revision) async {
    if (!_connected && _channel.generation == null) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    _connected = false;
    _channel.disconnect();
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  Future<void> startVpn(VpnOptions options) async {
    final effective = options.effective;
    await api.startEngine();
    if (!effective.enable) {
      _vpnRunning = false;
      _runningVpnOptions = null;
      return;
    }
    final handle = await _bridge.startVpn(effective);
    try {
      await _client.call<void>(
        'tun.start',
        params: buildOhosTunStartArgs(effective, handle),
        decode: (_) {},
      );
      _vpnRunning = true;
      _runningVpnOptions = effective;
      await logDiagnostic('vpn started mtu=${resolveOhosVpnMtu(effective.mtu)}');
    } catch (error) {
      _vpnRunning = false;
      _runningVpnOptions = null;
      await logDiagnostic('tun.start failed, rolling back vpn: $error');
      await _safeStopBridgeVpn();
      await _safeStopEngine();
      rethrow;
    }
  }

  Future<void> stopVpn() async {
    if (_vpnRunning) {
      try {
        await _client.call<void>('tun.stop', params: const {}, decode: (_) {});
      } catch (error) {
        await logDiagnostic('tun.stop skipped: $error');
      }
      await _safeStopBridgeVpn();
    }
    await _safeStopEngine();
    _vpnRunning = false;
    _runningVpnOptions = null;
    await logDiagnostic('vpn stopped');
  }

  Future<void> _safeStopBridgeVpn() async {
    try {
      await _bridge.stopVpn();
    } catch (error) {
      commonPrint.log(
        'OHOS bridge stopVpn failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _safeStopEngine() async {
    try {
      await api.stopEngine();
    } catch (error) {
      commonPrint.log(
        'OHOS stopEngine failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<bool> isVpnRunning() async {
    final running = await _bridge.isRunning();
    _vpnRunning = running;
    if (!running) {
      _runningVpnOptions = null;
    }
    return running;
  }

  Future<bool> canRecover() => _bridge.canRecover();

  Future<void> updateTransfer() => _bridge.updateTransfer();

  Future<void> logDiagnostic(String message) async {
    try {
      await _bridge.logDiagnostic(message);
    } catch (_) {}
  }

  Future<String> exportDiagnostics() async {
    try {
      return await _bridge.exportDiagnostics();
    } catch (error) {
      return 'diagnostics unavailable: $error';
    }
  }

  CoreLifecycleResult _superseded(int revision) => CoreLifecycleResult(
    revision: revision,
    outcome: CoreLifecycleOutcome.superseded,
  );

  @override
  Future<CoreLifecycleResult> close() => _closeOperation ??= _close();

  Future<CoreLifecycleResult> _close() async {
    try {
      final result = await _enqueue(_stop);
      await _bridge.stopCore();
      return result;
    } finally {
      await _eventsSubscription.cancel();
      await _client.close();
      await _channel.close();
      await _crashController.close();
    }
  }
}

OhosCore? get ohosCore => system.isOhos ? OhosCore() : null;
