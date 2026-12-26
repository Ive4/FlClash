import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/core/ohos/ipc_initiator.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

import 'transport.dart';
import 'vpn_bridge.dart';

class IosCore extends CoreBackend {
  static IosCore? _instance;

  final IosVpnBridge _bridge;
  final IosSocketFrameChannel _channel;
  final CoreClient _client;
  @override
  final CoreApi api;

  final StreamController<String> _crashController =
      StreamController<String>.broadcast();
  late final StreamSubscription<ChannelEvent> _eventsSubscription;
  final Random _random = Random.secure();

  bool _connected = false;
  bool _switching = false;
  bool _vpnRunning = false;
  VpnOptions? _runningVpnOptions;
  Future<CoreLifecycleResult>? _closeOperation;
  Future<void> _lastOperation = Future<void>.value();
  int _lifecycleRevision = 0;

  bool get _closed => _closeOperation != null;

  bool get vpnRunning => _vpnRunning;

  VpnOptions? get runningVpnOptions => _runningVpnOptions;

  Stream<IosVpnStatus> get statusChanges => _bridge.statusChanges;

  factory IosCore() => _instance ??= IosCore._create();

  factory IosCore._create() {
    final bridge = IosVpnBridge();
    final channel = IosSocketFrameChannel(
      bridge: bridge,
      tempDirResolver: () => appPath.tempPath,
    );
    final client = CoreClient(channel, debug: kDebugMode);
    return IosCore.scoped(
      bridge: bridge,
      channel: channel,
      client: client,
      api: RpcCoreApi(client),
    );
  }

  IosCore.scoped({
    required IosVpnBridge bridge,
    required IosSocketFrameChannel channel,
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
    if (event is ChannelDisconnected && _connected && !_closed && !_switching) {
      _connected = false;
      commonPrint.log(
        'iOS core session lost (generation ${event.generation}): ${event.error}',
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
      ? Future.error(StateError('iOS core lifecycle is closed'))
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
    final status = await _bridge.getVpnStatus();
    final endpoint = status.extensionEndpoint;
    if (endpoint != null) {
      await _channel.connectEndpoint(endpoint);
      await _client.ready();
      if (_closed) {
        _channel.disconnect();
        return _superseded(revision);
      }
      _vpnRunning = true;
      _connected = true;
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.applied,
      );
    }
    await _channel.connectLocal();
    await _client.ready();
    if (_closed) {
      _channel.disconnect();
      return _superseded(revision);
    }
    _vpnRunning = false;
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

  Future<void> startVpn(
    VpnOptions options, {
    List<String> excludedRoutes = const [],
    String? hostCredential,
    String? controllerSecret,
  }) async {
    final effective = options.effective;
    if (!effective.enable) {
      await api.startEngine();
      _vpnRunning = false;
      _runningVpnOptions = null;
      return;
    }
    _switching = true;
    try {
      await _safeStopEngine();
      await _safeReleaseMemory();
      final sharedDir = await _resolveSharedSocketDir();
      final socketPath = '$sharedDir/c.sock';
      final token = generateOhosIpcToken(_random);
      final endpoint = await _bridge.startVpn(
        options: effective,
        socketPath: socketPath,
        token: token,
        excludedRoutes: excludedRoutes,
        hostCredential: hostCredential,
        controllerSecret: controllerSecret,
      );
      await _channel.connectEndpoint(endpoint);
      await _client.ready();
      _connected = true;
      _vpnRunning = true;
      _runningVpnOptions = effective;
      await logDiagnostic('vpn started mtu=${resolveIosVpnMtu(effective.mtu)}');
    } catch (error) {
      _vpnRunning = false;
      _runningVpnOptions = null;
      await logDiagnostic('iOS startVpn failed, rolling back: $error');
      await _safeStopBridgeVpn();
      await _reconnectLocal();
      rethrow;
    } finally {
      _switching = false;
    }
  }

  Future<void> stopVpn() async {
    if (!_vpnRunning) {
      await _safeStopEngine();
      return;
    }
    _switching = true;
    try {
      await _safeStopBridgeVpn();
      _vpnRunning = false;
      _runningVpnOptions = null;
      await _reconnectLocal();
      await logDiagnostic('vpn stopped');
    } finally {
      _switching = false;
    }
  }

  Future<void> syncExternalStatus(IosVpnStatus status) async {
    if (_closed || _switching) {
      return;
    }
    _switching = true;
    try {
      final endpoint = status.extensionEndpoint;
      if (status.running && endpoint != null) {
        if (_channel.activeEndpoint?.socketPath != endpoint.socketPath ||
            _channel.activeEndpoint?.token != endpoint.token ||
            !_connected) {
          await _channel.connectEndpoint(endpoint);
          await _client.ready();
          _connected = true;
        }
        _vpnRunning = true;
        return;
      }
      if (!status.running && _vpnRunning) {
        _vpnRunning = false;
        _runningVpnOptions = null;
        await _reconnectLocal();
      }
    } finally {
      _switching = false;
    }
  }

  Future<String> _resolveSharedSocketDir() async {
    final shared = await _bridge.getSharedContainerPath();
    if (shared != null && shared.isNotEmpty) {
      return shared;
    }
    return appPath.tempPath;
  }

  Future<void> _reconnectLocal() async {
    if (_closed) {
      return;
    }
    try {
      await _channel.connectLocal();
      await _client.ready();
      _connected = true;
    } catch (error) {
      _connected = false;
      commonPrint.log(
        'iOS local core reconnect failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _safeStopBridgeVpn() async {
    try {
      await _bridge.stopVpn();
    } catch (error) {
      commonPrint.log(
        'iOS bridge stopVpn failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _safeStopEngine() async {
    try {
      await api.stopEngine();
    } catch (error) {
      commonPrint.log(
        'iOS stopEngine failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _safeReleaseMemory() async {
    try {
      await api.releaseMemory();
    } catch (error) {
      commonPrint.log(
        'iOS releaseMemory failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<IosVpnStatus> getVpnStatus() => _bridge.getVpnStatus();

  Future<bool> isVpnRunning() async {
    final status = await _bridge.getVpnStatus();
    _vpnRunning = status.running;
    if (!status.running) {
      _runningVpnOptions = null;
    }
    return status.running;
  }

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
      return await _enqueue(_stop);
    } finally {
      await _eventsSubscription.cancel();
      await _client.close();
      await _channel.close();
      await _bridge.dispose();
      await _crashController.close();
    }
  }
}

IosCore? get iosCore => system.isIOS ? IosCore() : null;
