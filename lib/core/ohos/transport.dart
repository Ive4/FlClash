import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/core/api/frame_channel.dart';

import 'ipc_initiator.dart';
import 'vpn_bridge.dart';

typedef OhosSocketConnector = Future<Socket> Function(String socketPath);
typedef OhosTempDirResolver = Future<String> Function();

final class OhosSocketFrameChannel implements FrameChannel {
  final OhosVpnBridge _bridge;
  final OhosSocketConnector _connector;
  final OhosTempDirResolver _tempDirResolver;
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
  int _generation = 0;
  int? _connectedGeneration;
  bool _closed = false;
  Future<int>? _connecting;

  OhosSocketFrameChannel({
    required OhosVpnBridge bridge,
    OhosSocketConnector? connector,
    OhosTempDirResolver? tempDirResolver,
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

  String _shortId() => List.generate(
    4,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<int> connectCore() {
    if (_closed) {
      return Future.error(StateError('OHOS frame channel is closed'));
    }
    if (_connectedGeneration case final active?) {
      return Future.value(active);
    }
    return _connecting ??= _connectCore().whenComplete(() {
      _connecting = null;
    });
  }

  Future<int> _connectCore() async {
    final tempDir = await _tempDirResolver();
    final id = _shortId();
    final socketPath = '$tempDir/c-$id.sock';
    final ctlPath = '$tempDir/c-$id.ctl';
    final token = generateOhosIpcToken(_random);
    final info = await _bridge.startCore(
      socketPath: socketPath,
      token: token,
      ctlPath: ctlPath,
    );
    final socket = await _pollConnect(info.socketPath, _connectTimeout);
    try {
      return await _attachHandshake(socket, info.token);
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
      'Timed out connecting to OHOS core socket at $path: $lastError',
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
      throw StateError('OHOS frame channel closed during handshake');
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

  @override
  Future<int> waitUntilConnected(Duration timeout) async {
    if (_connectedGeneration case final active?) {
      return active;
    }
    if (_closed) {
      throw StateError('OHOS frame channel is closed');
    }
    final connected = _events.stream
        .where((event) => event is ChannelConnected)
        .cast<ChannelConnected>()
        .first
        .timeout(timeout);
    if (_connecting != null) {
      return (await connected).generation;
    }
    return connectCore().timeout(timeout);
  }

  @override
  void send(List<int> frame) {
    final socket = _socket;
    if (socket == null || _connectedGeneration == null) {
      throw StateError('OHOS frame channel is not connected');
    }
    socket.add(encodeOhosIpcFrame(frame));
  }

  void disconnect([Object? error]) {
    final active = _connectedGeneration;
    if (active != null) {
      _onDisconnected(active, error);
      return;
    }
    _socket?.destroy();
    _socket = null;
    _decoder.reset();
  }

  @override
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    disconnect();
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    await _frames.close();
    await _events.close();
  }
}
