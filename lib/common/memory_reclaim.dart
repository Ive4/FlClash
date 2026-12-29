import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const macOSMemoryReclaimChannel = MethodChannel('$packageName/memory_reclaim');

abstract interface class DesktopMemoryReclaimer {
  FutureOr<void> shrinkWindowSurface();

  FutureOr<void> restoreWindowSurface();

  FutureOr<void> releaseUnusedMemory();
}

typedef _GetCurrentProcessIdNative = Uint32 Function();
typedef _GetCurrentProcessId = int Function();
typedef _GetCurrentProcessNative = Pointer<Void> Function();
typedef _GetCurrentProcess = Pointer<Void> Function();
typedef _FindWindowExWNative =
    IntPtr Function(IntPtr, IntPtr, Pointer<Uint16>, Pointer<Uint16>);
typedef _FindWindowExW =
    int Function(int, int, Pointer<Uint16>, Pointer<Uint16>);
typedef _GetWindowThreadProcessIdNative =
    Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _GetWindowThreadProcessId = int Function(int, Pointer<Uint32>);
typedef _IsWindowNative = Int32 Function(IntPtr);
typedef _IsWindow = int Function(int);
typedef _MoveWindowNative =
    Int32 Function(IntPtr, Int32, Int32, Int32, Int32, Int32);
typedef _MoveWindow = int Function(int, int, int, int, int, int);
typedef _SetWindowPosNative =
    Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _SetWindowPos = int Function(int, int, int, int, int, int, int);
typedef _HeapSetInformationNative =
    Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, IntPtr);
typedef _HeapSetInformation =
    int Function(Pointer<Void>, int, Pointer<Void>, int);
typedef _SetProcessWorkingSetSizeNative =
    Int32 Function(Pointer<Void>, IntPtr, IntPtr);
typedef _SetProcessWorkingSetSize = int Function(Pointer<Void>, int, int);
typedef _MallocZonePressureReliefNative =
    IntPtr Function(Pointer<Void>, IntPtr);
typedef _MallocZonePressureRelief = int Function(Pointer<Void>, int);
typedef _MallocTrimNative = Int32 Function(IntPtr);
typedef _MallocTrim = int Function(int);
typedef _MachTaskSelfNative = Uint32 Function();
typedef _MachTaskSelf = int Function();
typedef _TaskInfoNative =
    Int32 Function(Uint32, Uint32, Pointer<Void>, Pointer<Uint32>);
typedef _TaskInfo = int Function(int, int, Pointer<Void>, Pointer<Uint32>);

final class _TaskVmInfoRev1 extends Struct {
  @Uint64()
  external int virtualSize;
  @Int32()
  external int regionCount;
  @Int32()
  external int pageSize;
  @Uint64()
  external int residentSize;
  @Uint64()
  external int residentSizePeak;
  @Uint64()
  external int device;
  @Uint64()
  external int devicePeak;
  @Uint64()
  external int internal;
  @Uint64()
  external int internalPeak;
  @Uint64()
  external int external_;
  @Uint64()
  external int externalPeak;
  @Uint64()
  external int reusable;
  @Uint64()
  external int reusablePeak;
  @Uint64()
  external int purgeableVolatilePmap;
  @Uint64()
  external int purgeableVolatileResident;
  @Uint64()
  external int purgeableVolatileVirtual;
  @Uint64()
  external int compressed;
  @Uint64()
  external int compressedPeak;
  @Uint64()
  external int compressedLifetime;
  @Uint64()
  external int physFootprint;
}

const _taskVmInfoFlavor = 22;
final _taskVmInfoRev1Count = sizeOf<_TaskVmInfoRev1>() ~/ sizeOf<Uint32>();

final _libSystem = Platform.isMacOS || Platform.isIOS
    ? DynamicLibrary.open('/usr/lib/libSystem.B.dylib')
    : null;
final _machTaskSelf = _libSystem
    ?.lookupFunction<_MachTaskSelfNative, _MachTaskSelf>('mach_task_self');
final _taskInfo = _libSystem?.lookupFunction<_TaskInfoNative, _TaskInfo>(
  'task_info',
);

int currentAppMemoryBytes() {
  final machTaskSelf = _machTaskSelf;
  final taskInfo = _taskInfo;
  if (machTaskSelf != null && taskInfo != null) {
    final info = calloc<_TaskVmInfoRev1>();
    final count = calloc<Uint32>();
    try {
      count.value = _taskVmInfoRev1Count;
      final kr = taskInfo(
        machTaskSelf(),
        _taskVmInfoFlavor,
        info.cast<Void>(),
        count,
      );
      final footprint = info.ref.physFootprint;
      if (kr == 0 && count.value >= _taskVmInfoRev1Count && footprint > 0) {
        return footprint;
      }
    } catch (_) {
    } finally {
      calloc.free(info);
      calloc.free(count);
    }
  }
  return ProcessInfo.currentRss;
}

const _heapOptimizeResources = 3;
const _heapOptimizeResourcesVersion = 1;
const _swpRestoreFlags = 0x0037;

class PlatformDesktopMemoryReclaimer implements DesktopMemoryReclaimer {
  PlatformDesktopMemoryReclaimer({
    bool? isMacOS,
    bool? isWindows,
    bool? isLinux,
    MethodChannel? macOSChannel,
  }) : _isMacOS = isMacOS ?? Platform.isMacOS,
       _isWindows = isWindows ?? Platform.isWindows,
       _isLinux = isLinux ?? Platform.isLinux,
       _macOSChannel = macOSChannel ?? macOSMemoryReclaimChannel;

  final bool _isMacOS;
  final bool _isWindows;
  final bool _isLinux;
  final MethodChannel _macOSChannel;
  int _topHwnd = 0;
  int _viewHwnd = 0;

  @override
  FutureOr<void> shrinkWindowSurface() {
    if (_isMacOS) {
      return _releaseMacOSSurface();
    }
    if (!_isWindows) {
      return null;
    }
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final (_, viewHwnd) = _resolveWindowsHandles(user32);
      if (viewHwnd == 0) {
        return null;
      }
      final moveWindow = user32.lookupFunction<_MoveWindowNative, _MoveWindow>(
        'MoveWindow',
      );
      moveWindow(viewHwnd, 0, 0, 0, 0, 0);
    } catch (_) {}
  }

  @override
  FutureOr<void> restoreWindowSurface() {
    if (_isMacOS) {
      return _restoreMacOSSurface();
    }
    if (!_isWindows) {
      return null;
    }
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final (topHwnd, _) = _resolveWindowsHandles(user32);
      if (topHwnd == 0) {
        return null;
      }
      final setWindowPos = user32
          .lookupFunction<_SetWindowPosNative, _SetWindowPos>('SetWindowPos');
      setWindowPos(topHwnd, 0, 0, 0, 0, 0, _swpRestoreFlags);
    } catch (_) {}
  }

  @override
  FutureOr<void> releaseUnusedMemory() {
    if (_isWindows) {
      _releaseWindowsMemory();
      return null;
    }
    if (_isMacOS) {
      return _releaseMacOSMemory();
    }
    if (_isLinux) {
      _releaseLinuxMemory();
    }
  }

  (int, int) _resolveWindowsHandles(DynamicLibrary user32) {
    final isWindow = user32.lookupFunction<_IsWindowNative, _IsWindow>(
      'IsWindow',
    );
    if (_topHwnd != 0 &&
        _viewHwnd != 0 &&
        isWindow(_topHwnd) != 0 &&
        isWindow(_viewHwnd) != 0) {
      return (_topHwnd, _viewHwnd);
    }
    _topHwnd = 0;
    _viewHwnd = 0;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final getCurrentProcessId = kernel32
        .lookupFunction<_GetCurrentProcessIdNative, _GetCurrentProcessId>(
          'GetCurrentProcessId',
        );
    final findWindowExW = user32
        .lookupFunction<_FindWindowExWNative, _FindWindowExW>('FindWindowExW');
    final getWindowThreadProcessId = user32
        .lookupFunction<
          _GetWindowThreadProcessIdNative,
          _GetWindowThreadProcessId
        >('GetWindowThreadProcessId');
    final pid = getCurrentProcessId();
    final pidPtr = calloc<Uint32>();
    final viewClass = 'FLUTTERVIEW'.toNativeUtf16().cast<Uint16>();
    try {
      var prev = 0;
      while (true) {
        final hwnd = findWindowExW(0, prev, nullptr, nullptr);
        if (hwnd == 0) {
          break;
        }
        prev = hwnd;
        pidPtr.value = 0;
        getWindowThreadProcessId(hwnd, pidPtr);
        if (pidPtr.value != pid) {
          continue;
        }
        final child = findWindowExW(hwnd, 0, viewClass, nullptr);
        if (child != 0) {
          _topHwnd = hwnd;
          _viewHwnd = child;
          break;
        }
      }
    } finally {
      calloc.free(viewClass);
      calloc.free(pidPtr);
    }
    return (_topHwnd, _viewHwnd);
  }

  void _releaseWindowsMemory() {
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final heapSetInformation = kernel32
          .lookupFunction<_HeapSetInformationNative, _HeapSetInformation>(
            'HeapSetInformation',
          );
      final infoPtr = calloc<Uint32>(2);
      try {
        infoPtr[0] = _heapOptimizeResourcesVersion;
        infoPtr[1] = 0;
        heapSetInformation(
          nullptr,
          _heapOptimizeResources,
          infoPtr.cast<Void>(),
          sizeOf<Uint32>() * 2,
        );
      } finally {
        calloc.free(infoPtr);
      }
    } catch (_) {}
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getCurrentProcess = kernel32
          .lookupFunction<_GetCurrentProcessNative, _GetCurrentProcess>(
            'GetCurrentProcess',
          );
      final setProcessWorkingSetSize = kernel32
          .lookupFunction<
            _SetProcessWorkingSetSizeNative,
            _SetProcessWorkingSetSize
          >('SetProcessWorkingSetSize');
      setProcessWorkingSetSize(getCurrentProcess(), -1, -1);
    } catch (_) {}
  }

  Future<void> _releaseMacOSSurface() async {
    try {
      final shrunk = await _macOSChannel.invokeMethod<bool>('shrinkSurface');
      if (shrunk == true) {
        await _pumpForcedFrame();
      }
      await _macOSChannel.invokeMethod<void>('releaseSurface');
    } catch (_) {}
  }

  Future<void> _pumpForcedFrame() async {
    final frameDone = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!frameDone.isCompleted) {
        frameDone.complete();
      }
    });
    SchedulerBinding.instance.scheduleForcedFrame();
    await frameDone.future.timeout(
      const Duration(milliseconds: 80),
      onTimeout: () {},
    );
  }

  Future<void> _restoreMacOSSurface() async {
    try {
      await _macOSChannel.invokeMethod<void>('restoreSurface');
    } catch (_) {}
  }

  Future<void> _releaseMacOSMemory() async {
    try {
      await _macOSChannel.invokeMethod<void>('reclaimMemory');
      return;
    } catch (_) {}
    _mallocZonePressureRelief();
  }

  void _mallocZonePressureRelief() {
    try {
      final libSystem = DynamicLibrary.open('/usr/lib/libSystem.B.dylib');
      final relief = libSystem
          .lookupFunction<
            _MallocZonePressureReliefNative,
            _MallocZonePressureRelief
          >('malloc_zone_pressure_relief');
      relief(nullptr, 0);
    } catch (_) {}
  }

  void _releaseLinuxMemory() {
    _MallocTrim? trim;
    try {
      trim = DynamicLibrary.process()
          .lookupFunction<_MallocTrimNative, _MallocTrim>('malloc_trim');
    } catch (_) {
      try {
        trim = DynamicLibrary.open(
          'libc.so.6',
        ).lookupFunction<_MallocTrimNative, _MallocTrim>('malloc_trim');
      } catch (_) {}
    }
    if (trim == null) {
      return;
    }
    try {
      trim(0);
    } catch (_) {}
  }
}

DesktopMemoryReclaimer desktopMemoryReclaimer =
    PlatformDesktopMemoryReclaimer();
