import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/core/api/frame_channel.dart';

import '../ohos/ipc_initiator.dart';
import 'vpn_bridge.dart';

typedef IosSocketConnector = Future<Socket> Function(String socketPath);
typedef IosTempDirResolver = Future<String> Function();

final class IosSocketFrameChannel implements FrameChannel {
  final IosVpnBridge _bridge;
  final IosSocketConnector _connector;
  final IosTempDirResolver _tempDirResolver;
  final Duration _pollInterval;
  final Duration _connectTimeout;
  final StreamController<Uint8List> _frames =
      StreamController<Uint8List>.broadcast();
  final StreamController<ChannelEvent> _events =
      StreamController<ChannelEvent>.broadcast();
  final Random _random = Random.secure();

  Socket? _socket;
  StreamSubscription<Uint8List>? _socketSubscription;
  OhosFrameDecoder _decoder = OhosFrameDecoder();
  IosCoreEndpoint? _activeEndpoint;
  int _generation = 0;
  int? _connectedGeneration;
  bool _closed = false;
  Future<int>? _connecting;

  IosSocketFrameChannel({
    required IosVpnBridge bridge,
    IosSocketConnector? connector,
    IosTempDirResolver? tempDirResolver,
    Duration pollInterval = const Duration(milliseconds: 50),
    Duration connectTimeout = const Duration(seconds: 15),
  }) : _bridge = bridge,
       _connector = connector ?? _connectUnixSocket,
       _tempDirResolver = tempDirResolver ?? _defaultTempDir,
       _pollInterval = pollInterval,
       _connectTimeout = connectTimeout;

  static Future<Socket> _connectUnixSocket(String path) => Socket.connect(
    InternetAddress(path, type: InternetAddressType.unix),
    0,
  );

  static Future<String> _defaultTempDir() async => Directory.systemTemp.path;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<ChannelEvent> get events => _events.stream;

  @override
  int? get generation => _connectedGeneration;

  IosCoreEndpoint? get activeEndpoint => _activeEndpoint;

  Future<int> connectLocal() {
    if (_closed) {
      return Future.error(StateError('iOS frame channel is closed'));
    }
    if (_connectedGeneration case final active?) {
      if (_activeEndpoint case final endpoint? when !endpoint.isExtension) {
        return Future.value(active);
      }
    }
    return _connecting ??= _connectLocal().whenComplete(() {
      _connecting = null;
    });
  }

  Future<int> _connectLocal() async {
    final tempDir = await _tempDirResolver();
    final socketPath = '$tempDir/c.sock';
    final token = generateOhosIpcToken(_random);
    final endpoint = await _bridge.startLocalCore(
      socketPath: socketPath,
      token: token,
    );
    return _connectEndpointInternal(endpoint, suppressDisconnect: true);
  }

  Future<int> connectEndpoint(
    IosCoreEndpoint endpoint, {
    bool suppressDisconnect = true,
  }) {
    if (_closed) {
      return Future.error(StateError('iOS frame channel is closed'));
    }
    return _connectEndpointInternal(
      endpoint,
      suppressDisconnect: suppressDisconnect,
    );
  }

  Future<int> _connectEndpointInternal(
    IosCoreEndpoint endpoint, {
    required bool suppressDisconnect,
  }) async {
    _detach(emitDisconnect: !suppressDisconnect);
    final socket = await _pollConnect(endpoint.socketPath, _connectTimeout);
    try {
      final generation = await _attachHandshake(socket, endpoint.token);
      _activeEndpoint = endpoint;
      return generation;
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  Future<Socket> _pollConnect(String path, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    Object? lastError;
    while (!_closed) {
      try {
        return await _connector(path);
      } catch (error) {
        lastError = error;
      }
      if (DateTime.now().isAfter(deadline)) {
        break;
      }
      await Future<void>.delayed(_pollInterval);
    }
    throw TimeoutException(
      'Timed out connecting to iOS core socket at $path: $lastError',
      timeout,
    );
  }

  Future<int> _attachHandshake(Socket socket, String token) async {
    final initiator = OhosIpcInitiator(token, random: _random);
    final decoder = OhosFrameDecoder();
    final challenge = Completer<Uint8List>();
    final trailing = <Uint8List>[];
    final generation = ++_generation;
    var handshakeDone = false;
    final sub = socket.listen(
      (chunk) {
        if (handshakeDone) {
          _onChunk(generation, chunk);
          return;
        }
        try {
          for (final frame in decoder.add(chunk)) {
            if (!challenge.isCompleted) {
              challenge.complete(frame);
            } else {
              trailing.add(frame);
            }
          }
        } catch (error, stackTrace) {
          if (!challenge.isCompleted) {
            challenge.completeError(error, stackTrace);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!handshakeDone) {
          if (!challenge.isCompleted) {
            challenge.completeError(error, stackTrace);
          }
        } else {
          _onDisconnected(generation, error);
        }
      },
      onDone: () {
        if (!handshakeDone) {
          if (!challenge.isCompleted) {
            challenge.completeError(
              const OhosIpcAuthException('peer closed before handshake'),
            );
          }
        } else {
          _onDisconnected(generation, null);
        }
      },
    );
    _socketSubscription = sub;

    try {
      socket.add(encodeOhosIpcFrame(initiator.start()));
      await socket.flush();
      final peerChallenge = await challenge.future.timeout(_connectTimeout);
      final response = initiator.finish(peerChallenge);
      socket.add(encodeOhosIpcFrame(response));
      await socket.flush();
    } catch (_) {
      if (identical(_socketSubscription, sub)) {
        _socketSubscription = null;
      }
      await sub.cancel();
      socket.destroy();
      rethrow;
    }

    if (_closed) {
      if (identical(_socketSubscription, sub)) {
        _socketSubscription = null;
      }
      await sub.cancel();
      socket.destroy();
      throw StateError('iOS frame channel closed during handshake');
    }

    handshakeDone = true;
    _socket = socket;
    _decoder = decoder;
    _connectedGeneration = generation;
    _events.add(ChannelConnected(generation));
    for (final frame in trailing) {
      _frames.add(frame);
    }
    return generation;
  }

  void _onChunk(int generation, Uint8List chunk) {
    if (_connectedGeneration != generation || _closed) {
      return;
    }
    try {
      for (final frame in _decoder.add(chunk)) {
        _frames.add(frame);
      }
    } catch (error) {
      _onDisconnected(generation, error);
    }
  }

  void _onDisconnected(int generation, Object? error) {
    if (_connectedGeneration != generation) {
      return;
    }
    _connectedGeneration = null;
    _activeEndpoint = null;
    final sub = _socketSubscription;
    _socketSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final socket = _socket;
    _socket = null;
    socket?.destroy();
    _decoder.reset();
    if (!_events.isClosed) {
      _events.add(ChannelDisconnected(generation, error: error));
    }
  }

  void _detach({required bool emitDisconnect, Object? error}) {
    final active = _connectedGeneration;
    if (emitDisconnect && active != null) {
      _onDisconnected(active, error);
      return;
    }
    _connectedGeneration = null;
    _activeEndpoint = null;
    final sub = _socketSubscription;
    _socketSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _socket?.destroy();
    _socket = null;
    _decoder.reset();
  }

  @override
  Future<int> waitUntilConnected(Duration timeout) async {
    if (_connectedGeneration case final active?) {
      return active;
    }
    if (_closed) {
      throw StateError('iOS frame channel is closed');
    }
    final connected = _events.stream
        .where((event) => event is ChannelConnected)
        .cast<ChannelConnected>()
        .first
        .timeout(timeout);
    if (_connecting != null) {
      return (await connected).generation;
    }
    return connectLocal().timeout(timeout);
  }

  @override
  void send(List<int> frame) {
    final socket = _socket;
    if (socket == null || _connectedGeneration == null) {
      throw StateError('iOS frame channel is not connected');
    }
    socket.add(encodeOhosIpcFrame(frame));
  }

  void disconnect([Object? error]) {
    _detach(emitDisconnect: true, error: error);
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    _detach(emitDisconnect: true);
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    await _frames.close();
    await _events.close();
  }
}
