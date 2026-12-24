import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:flutter/foundation.dart';

class RunningProcessInfo {
  const RunningProcessInfo({
    required this.name,
    required this.path,
    this.suggestedMatchDir,
  });

  final String name;
  final String path;
  final String? suggestedMatchDir;
}

Future<List<RunningProcessInfo>> listRunningProcesses() {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    return Future.value(const []);
  }
  return compute(_listRunningProcessesSync, null);
}

List<RunningProcessInfo> _listRunningProcessesSync(void _) {
  final rawPaths = Platform.isWindows
      ? _listWindowsPaths()
      : Platform.isMacOS
      ? _listMacosPaths()
      : _listLinuxPaths();
  final seen = <String>{};
  final items = <RunningProcessInfo>[];
  for (final raw in rawPaths) {
    final cleaned = _cleanPath(raw);
    if (cleaned.isEmpty) continue;
    final key = Platform.isWindows ? cleaned.toLowerCase() : cleaned;
    if (!seen.add(key)) continue;
    final name = imageNameOf(cleaned);
    if (name.isEmpty) continue;
    items.add(
      RunningProcessInfo(
        name: name,
        path: cleaned,
        suggestedMatchDir: detectSuggestedMatchDir(cleaned),
      ),
    );
  }
  items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return items;
}

String _cleanPath(String raw) {
  var path = raw.trim();
  if (path.startsWith(r'\\?\UNC\')) {
    path = r'\\' + path.substring(8);
  } else if (path.startsWith(r'\\?\')) {
    path = path.substring(4);
  }
  if (path.endsWith(' (deleted)')) {
    path = path.substring(0, path.length - ' (deleted)'.length);
  }
  return path;
}

const _th32csSnapProcess = 0x00000002;
const _processQueryLimitedInformation = 0x1000;
const _maxPathChars = 32768;

final class _ProcessEntry32W extends Struct {
  @Uint32()
  external int dwSize;
  @Uint32()
  external int cntUsage;
  @Uint32()
  external int th32ProcessID;
  @IntPtr()
  external int th32DefaultHeapID;
  @Uint32()
  external int th32ModuleID;
  @Uint32()
  external int cntThreads;
  @Uint32()
  external int th32ParentProcessID;
  @Int32()
  external int pcPriClassBase;
  @Uint32()
  external int dwFlags;
  @Array(260)
  external Array<Uint16> szExeFile;
}

List<String> _listWindowsPaths() {
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final createSnapshot = kernel32
      .lookupFunction<
        Pointer<Void> Function(Uint32, Uint32),
        Pointer<Void> Function(int, int)
      >('CreateToolhelp32Snapshot');
  final process32First = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<_ProcessEntry32W>),
        int Function(Pointer<Void>, Pointer<_ProcessEntry32W>)
      >('Process32FirstW');
  final process32Next = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<_ProcessEntry32W>),
        int Function(Pointer<Void>, Pointer<_ProcessEntry32W>)
      >('Process32NextW');
  final openProcess = kernel32
      .lookupFunction<
        Pointer<Void> Function(Uint32, Int32, Uint32),
        Pointer<Void> Function(int, int, int)
      >('OpenProcess');
  final queryFullImage = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Pointer<Utf16>, Pointer<Uint32>),
        int Function(Pointer<Void>, int, Pointer<Utf16>, Pointer<Uint32>)
      >('QueryFullProcessImageNameW');
  final closeHandle = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('CloseHandle');

  final snapshot = createSnapshot(_th32csSnapProcess, 0);
  if (snapshot.address == -1 || snapshot == nullptr) {
    return const [];
  }
  final entry = calloc<_ProcessEntry32W>();
  final buffer = calloc<Uint16>(_maxPathChars).cast<Utf16>();
  final sizePtr = calloc<Uint32>();
  final results = <String>[];
  try {
    entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
    var hasEntry = process32First(snapshot, entry) != 0;
    while (hasEntry) {
      final pid = entry.ref.th32ProcessID;
      if (pid > 4) {
        final handle = openProcess(_processQueryLimitedInformation, 0, pid);
        if (handle != nullptr) {
          try {
            sizePtr.value = _maxPathChars;
            if (queryFullImage(handle, 0, buffer, sizePtr) != 0 &&
                sizePtr.value > 0) {
              results.add(buffer.toDartString(length: sizePtr.value));
            }
          } finally {
            closeHandle(handle);
          }
        }
      }
      hasEntry = process32Next(snapshot, entry) != 0;
    }
  } finally {
    calloc.free(sizePtr);
    calloc.free(buffer);
    calloc.free(entry);
    closeHandle(snapshot);
  }
  return results;
}

List<String> _listLinuxPaths() {
  final procDir = Directory('/proc');
  if (!procDir.existsSync()) return const [];
  final results = <String>[];
  try {
    for (final entity in procDir.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = imageNameOf(entity.path);
      if (!RegExp(r'^\d+$').hasMatch(name)) continue;
      try {
        final target = Link('${entity.path}/exe').resolveSymbolicLinksSync();
        if (target.isNotEmpty) results.add(target);
      } on FileSystemException {
        continue;
      }
    }
  } on FileSystemException {
    return const [];
  }
  return results;
}

List<String> _listMacosPaths() {
  final libproc = DynamicLibrary.open('/usr/lib/libproc.dylib');
  final listAllPids = libproc
      .lookupFunction<
        Int32 Function(Pointer<Int32>, Int32),
        int Function(Pointer<Int32>, int)
      >('proc_listallpids');
  final pidPath = libproc
      .lookupFunction<
        Int32 Function(Int32, Pointer<Uint8>, Uint32),
        int Function(int, Pointer<Uint8>, int)
      >('proc_pidpath');
  const maxPids = 4096;
  const pathBufSize = 4096;
  final pids = calloc<Int32>(maxPids);
  final pathBuf = calloc<Uint8>(pathBufSize);
  final results = <String>[];
  try {
    final byteCount = listAllPids(pids, maxPids * sizeOf<Int32>());
    if (byteCount <= 0) return const [];
    final count = byteCount ~/ sizeOf<Int32>();
    for (var i = 0; i < count; i++) {
      final pid = pids[i];
      if (pid <= 0) continue;
      final len = pidPath(pid, pathBuf, pathBufSize);
      if (len > 0) {
        results.add(pathBuf.cast<Utf8>().toDartString(length: len));
      }
    }
  } finally {
    calloc.free(pathBuf);
    calloc.free(pids);
  }
  return results;
}
