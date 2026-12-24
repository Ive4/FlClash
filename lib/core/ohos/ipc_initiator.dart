import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const _nonceLength = 16;
const _proofLength = 32;
const _label = 'concord-ipc/1';
const _initiatorRole = 1;
const _responderRole = 2;
const maxOhosIpcFrameBytes = 64 * 1024 * 1024;
final _hexTokenPattern = RegExp(r'^[0-9a-f]{32}$');

final class OhosIpcAuthException implements Exception {
  final String message;

  const OhosIpcAuthException(this.message);

  @override
  String toString() => 'OhosIpcAuthException: $message';
}

bool isValidOhosIpcToken(String token) => _hexTokenPattern.hasMatch(token);

String generateOhosIpcToken([Random? random]) {
  final source = random ?? Random.secure();
  return List.generate(
    _nonceLength,
    (_) => source.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

Uint8List encodeOhosIpcFrame(List<int> payload) {
  if (payload.isEmpty || payload.length > maxOhosIpcFrameBytes) {
    throw OhosIpcAuthException('invalid frame length ${payload.length}');
  }
  final out = Uint8List(4 + payload.length);
  ByteData.sublistView(out).setUint32(0, payload.length, Endian.little);
  out.setRange(4, out.length, payload);
  return out;
}

final class OhosFrameDecoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  int? _expectedLength;

  List<Uint8List> add(List<int> chunk) {
    if (chunk.isEmpty) {
      return const [];
    }
    _buffer.add(chunk);
    final frames = <Uint8List>[];
    final bytes = _buffer.takeBytes();
    var offset = 0;

    while (true) {
      final remaining = bytes.length - offset;
      final expected = _expectedLength;
      if (expected == null) {
        if (remaining < 4) {
          break;
        }
        final length = ByteData.sublistView(
          bytes,
          offset,
          offset + 4,
        ).getUint32(0, Endian.little);
        if (length == 0 || length > maxOhosIpcFrameBytes) {
          throw OhosIpcAuthException('invalid incoming frame length $length');
        }
        _expectedLength = length;
        offset += 4;
        continue;
      }
      if (remaining < expected) {
        break;
      }
      frames.add(Uint8List.fromList(bytes.sublist(offset, offset + expected)));
      offset += expected;
      _expectedLength = null;
    }

    if (offset < bytes.length) {
      _buffer.add(bytes.sublist(offset));
    }
    return frames;
  }

  void reset() {
    _buffer.clear();
    _expectedLength = null;
  }
}

final class OhosIpcInitiator {
  final List<int> _key;
  final Random _random;
  Uint8List? _initiatorNonce;
  bool _complete = false;

  OhosIpcInitiator(String token, {Random? random})
    : _key = _validateKey(token),
      _random = random ?? Random.secure();

  static List<int> _validateKey(String token) {
    if (!isValidOhosIpcToken(token)) {
      throw const OhosIpcAuthException(
        'session token must be 32 lowercase hex digits',
      );
    }
    return utf8.encode(token);
  }

  bool get isComplete => _complete;

  Uint8List start() {
    if (_initiatorNonce != null || _complete) {
      throw const OhosIpcAuthException('handshake already started');
    }
    final nonce = Uint8List.fromList(
      List<int>.generate(_nonceLength, (_) => _random.nextInt(256)),
    );
    _initiatorNonce = nonce;
    return nonce;
  }

  Uint8List finish(List<int> responderChallenge) {
    if (_complete) {
      throw const OhosIpcAuthException('handshake already complete');
    }
    final initiator = _initiatorNonce;
    if (initiator == null) {
      throw const OhosIpcAuthException('handshake has not started');
    }
    if (responderChallenge.length != _nonceLength + _proofLength) {
      throw const OhosIpcAuthException(
        'the peer sent a malformed handshake challenge',
      );
    }
    final responderNonce = responderChallenge.sublist(0, _nonceLength);
    final claimedProof = responderChallenge.sublist(_nonceLength);
    final expectedProof = _proof(_responderRole, initiator, responderNonce);
    if (!_constantTimeEquals(expectedProof, claimedProof)) {
      throw const OhosIpcAuthException('the peer failed token verification');
    }
    _complete = true;
    return Uint8List.fromList(
      _proof(_initiatorRole, initiator, responderNonce),
    );
  }

  List<int> _proof(int role, List<int> initiator, List<int> responder) {
    final data = BytesBuilder(copy: false)
      ..add(utf8.encode(_label))
      ..addByte(role)
      ..add(initiator)
      ..add(responder);
    return Hmac(sha256, _key).convert(data.takeBytes()).bytes;
  }
}

bool _constantTimeEquals(List<int> expected, List<int> actual) {
  var difference = expected.length ^ actual.length;
  for (var index = 0; index < expected.length; index++) {
    final other = index < actual.length ? actual[index] : 0;
    difference |= expected[index] ^ other;
  }
  return difference == 0;
}
