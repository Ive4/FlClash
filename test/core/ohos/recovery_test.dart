import 'package:fl_clash/core/ohos/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('backs off across failures, coalesces schedule, and exhausts', () async {
    final logs = <String>[];
    final seen = <int>[];
    final recovery = OhosCoreRecovery(
      delays: const [
        Duration(milliseconds: 10),
        Duration(milliseconds: 10),
        Duration(milliseconds: 10),
      ],
      log: logs.add,
      attempt: (attempt) async {
        seen.add(attempt);
        if (attempt == 2) {
          throw StateError('boom');
        }
        return false;
      },
    );

    recovery.schedule();
    recovery.schedule();
    expect(recovery.isScheduled, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(seen, [1, 2, 3]);
    expect(recovery.attempts, 3);
    expect(recovery.isExhausted, isTrue);
    expect(recovery.isScheduled, isFalse);
    expect(logs.any((l) => l.contains('exhausted')), isTrue);
    recovery.dispose();
  });

  test('resets attempt count after recovery succeeds', () async {
    final recovery = OhosCoreRecovery(
      delays: const [
        Duration(milliseconds: 10),
        Duration(milliseconds: 10),
      ],
      attempt: (attempt) async => attempt == 2,
    );

    recovery.schedule();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(recovery.attempts, 0);
    expect(recovery.isScheduled, isFalse);
    recovery.dispose();
  });

  test('cancel and dispose prevent pending attempts from running', () async {
    var ran = 0;
    final recovery = OhosCoreRecovery(
      delays: const [Duration(milliseconds: 30)],
      attempt: (_) async {
        ran++;
        return true;
      },
    );

    recovery.schedule();
    recovery.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ran, 0);

    recovery.schedule();
    recovery.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ran, 0);
  });
}
