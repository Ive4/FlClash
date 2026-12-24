import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/core/ohos/ipc_initiator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const token = '0123456789abcdef0123456789abcdef';

  group('token and framing helpers', () {
    test('validates and generates 32 lowercase hex tokens', () {
      expect(isValidOhosIpcToken(token), isTrue);
      expect(isValidOhosIpcToken(token.toUpperCase()), isFalse);
      expect(isValidOhosIpcToken('short'), isFalse);
      expect(isValidOhosIpcToken('${token}0'), isFalse);
      expect(isValidOhosIpcToken(generateOhosIpcToken(Random(42))), isTrue);
    });

    test('encodes length-prefixed frames and rejects out-of-range sizes', () {
      final frame = encodeOhosIpcFrame([1, 2, 3]);
      expect(frame.length, 7);
      expect(
        ByteData.sublistView(frame).getUint32(0, Endian.little),
        3,
      );
      expect(frame.sublist(4), [1, 2, 3]);
      expect(
        () => encodeOhosIpcFrame(const []),
        throwsA(isA<OhosIpcAuthException>()),
      );
      expect(
        () => encodeOhosIpcFrame(Uint8List(maxOhosIpcFrameBytes + 1)),
        throwsA(isA<OhosIpcAuthException>()),
      );
    });

    test('decodes split chunks, multiple frames, and resets cleanly', () {
      final decoder = OhosFrameDecoder();
      final combined = Uint8List.fromList([
        ...encodeOhosIpcFrame([10, 20]),
        ...encodeOhosIpcFrame([30, 40, 50]),
      ]);
      expect(decoder.add(combined.sublist(0, 2)), isEmpty);
      expect(decoder.add(combined.sublist(2, 5)), isEmpty);
      final first = decoder.add(combined.sublist(5, 8));
      expect(first, [
        Uint8List.fromList([10, 20]),
      ]);
      final second = decoder.add(combined.sublist(8));
      expect(second, [
        Uint8List.fromList([30, 40, 50]),
      ]);
      expect(decoder.add(const []), isEmpty);

      expect(decoder.add(combined.sublist(0, 3)), isEmpty);
      decoder.reset();
      expect(decoder.add(encodeOhosIpcFrame([99])), [
        Uint8List.fromList([99]),
      ]);
    });

    test('rejects zero and oversized incoming frames', () {
      final zero = Uint8List(4);
      expect(
        () => OhosFrameDecoder().add(zero),
        throwsA(isA<OhosIpcAuthException>()),
      );
      final huge = Uint8List(4);
      ByteData.sublistView(
        huge,
      ).setUint32(0, maxOhosIpcFrameBytes + 1, Endian.little);
      expect(
        () => OhosFrameDecoder().add(huge),
        throwsA(isA<OhosIpcAuthException>()),
      );
    });
  });

  group('OhosIpcInitiator', () {
    test('completes mutual handshake with IpcHandshake responder', () {
      final initiator = OhosIpcInitiator(token, random: Random(1));
      final responder = IpcHandshake(token, random: Random(2));

      final hello = initiator.start();
      final challenge = responder.receive(hello)!;
      final proof = initiator.finish(challenge);
      expect(responder.receive(proof), isNull);
      expect(initiator.isComplete, isTrue);
      expect(responder.isComplete, isTrue);
    });

    test('rejects invalid token, wrong proof, and bad call order', () {
      expect(
        () => OhosIpcInitiator('BAD'),
        throwsA(isA<OhosIpcAuthException>()),
      );

      final early = OhosIpcInitiator(token, random: Random(3));
      expect(
        () => early.finish(Uint8List(48)),
        throwsA(isA<OhosIpcAuthException>()),
      );

      final initiator = OhosIpcInitiator(token, random: Random(4));
      final wrongResponder = IpcHandshake(
        'fedcba9876543210fedcba9876543210',
        random: Random(5),
      );
      final hello = initiator.start();
      expect(initiator.start, throwsA(isA<OhosIpcAuthException>()));

      final badChallenge = wrongResponder.receive(hello)!;
      expect(
        () => initiator.finish(badChallenge),
        throwsA(isA<OhosIpcAuthException>()),
      );
      expect(
        () => initiator.finish(Uint8List(10)),
        throwsA(isA<OhosIpcAuthException>()),
      );

      final goodResponder = IpcHandshake(token, random: Random(6));
      final replayInitiator = OhosIpcInitiator(token, random: Random(7));
      final challenge = goodResponder.receive(replayInitiator.start())!;
      replayInitiator.finish(challenge);
      expect(
        () => replayInitiator.finish(challenge),
        throwsA(isA<OhosIpcAuthException>()),
      );
    });
  });
}
