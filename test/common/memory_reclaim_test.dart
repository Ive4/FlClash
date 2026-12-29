import 'dart:io';

import 'package:fl_clash/common/memory_reclaim.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'macOS reclaimer invokes releaseSurface, restoreSurface, and reclaimMemory',
    () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(macOSMemoryReclaimChannel, (
        call,
      ) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(macOSMemoryReclaimChannel, null),
      );

      final reclaimer = PlatformDesktopMemoryReclaimer(
        isMacOS: true,
        isWindows: false,
        isLinux: false,
      );
      await reclaimer.shrinkWindowSurface();
      await reclaimer.restoreWindowSurface();
      await reclaimer.releaseUnusedMemory();

      expect(calls, [
        'shrinkSurface',
        'releaseSurface',
        'restoreSurface',
        'reclaimMemory',
      ]);
    },
  );

  testWidgets(
    'shrinkSurface returning true pumps a forced frame while hidden before releaseSurface',
    (tester) async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(macOSMemoryReclaimChannel, (
        call,
      ) async {
        calls.add(call.method);
        return call.method == 'shrinkSurface' ? true : null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(macOSMemoryReclaimChannel, null),
      );
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

      final reclaimer = PlatformDesktopMemoryReclaimer(
        isMacOS: true,
        isWindows: false,
        isLinux: false,
      );
      final releasing = Future<void>.value(reclaimer.shrinkWindowSurface());
      await tester.pump();
      expect(calls, ['shrinkSurface']);
      expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);

      await tester.pump(const Duration(milliseconds: 16));
      await releasing;
      expect(calls, ['shrinkSurface', 'releaseSurface']);
    },
  );

  test('currentAppMemoryBytes reports a positive footprint', () {
    final bytes = currentAppMemoryBytes();
    expect(bytes, greaterThan(1024 * 1024));
    if (Platform.isMacOS) {
      expect(bytes, lessThanOrEqualTo(ProcessInfo.currentRss * 2));
    }
  });

  test('macOS reclaimer tolerates MissingPluginException', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      macOSMemoryReclaimChannel,
      (_) async => throw MissingPluginException('missing'),
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(macOSMemoryReclaimChannel, null),
    );

    final reclaimer = PlatformDesktopMemoryReclaimer(
      isMacOS: true,
      isWindows: false,
      isLinux: false,
    );
    await expectLater(
      Future<void>.value(reclaimer.shrinkWindowSurface()),
      completes,
    );
    await expectLater(
      Future<void>.value(reclaimer.restoreWindowSurface()),
      completes,
    );
    await expectLater(
      Future<void>.value(reclaimer.releaseUnusedMemory()),
      completes,
    );
  });
}
