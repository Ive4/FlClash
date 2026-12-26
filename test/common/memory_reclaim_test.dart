import 'package:fl_clash/common/memory_reclaim.dart';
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

      expect(calls, ['releaseSurface', 'restoreSurface', 'reclaimMemory']);
    },
  );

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
