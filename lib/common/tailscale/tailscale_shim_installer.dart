import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:path/path.dart' as p;

import '../app_localizations.dart';
import '../exception.dart';
import '../file.dart';
import '../linux_elevation.dart';
import '../system.dart';

const tailscaleShimMarker = 'flclash-tailscale-shim';
const tailscaleShimVersion = '1.104.7';
const tailscaleShimDirName = 'tailscale-shim';
const tailscaleShimEndpointFileName = 'endpoint';
const _maxMarkerScanBytes = 32768;

enum TailscaleShimStatus { notInstalled, installed, shadowedByOfficial }

@immutable
final class TailscaleShimCheck {
  const TailscaleShimCheck({
    required this.status,
    this.installedPaths = const [],
    this.conflictingPath,
  });

  const TailscaleShimCheck.notInstalled({this.conflictingPath})
    : status = TailscaleShimStatus.notInstalled,
      installedPaths = const [];

  final TailscaleShimStatus status;
  final List<String> installedPaths;
  final String? conflictingPath;

  bool get isInstalled => installedPaths.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is TailscaleShimCheck &&
      other.status == status &&
      other.conflictingPath == conflictingPath &&
      _listEqual(other.installedPaths, installedPaths);

  @override
  int get hashCode =>
      Object.hash(status, conflictingPath, Object.hashAll(installedPaths));
}

bool _listEqual(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

abstract interface class TailscaleShimInstaller {
  Future<TailscaleShimCheck> check();

  Future<TailscaleShimCheck> install({required String appSupportDir});

  Future<TailscaleShimCheck> uninstall({required String appSupportDir});
}

TailscaleShimInstaller? tailscaleShimInstallerForPlatform() {
  if (system.isMacOS) {
    return MacOSTailscaleShimInstaller();
  }
  if (system.isLinux) {
    return LinuxTailscaleShimInstaller(
      home: Platform.environment['HOME'] ?? '',
      searchPath: Platform.environment['PATH'] ?? '',
    );
  }
  if (system.isWindows) {
    return WindowsTailscaleShimInstaller(
      programFiles: Platform.environment['ProgramFiles'] ?? '',
    );
  }
  return null;
}

enum _TargetState { absent, shim, unmanaged }

_TargetState _inspectTarget(String path) {
  final linkType = FileSystemEntity.typeSync(path, followLinks: false);
  if (linkType == FileSystemEntityType.notFound) {
    return _TargetState.absent;
  }
  final file = File(path);
  final FileStat stat;
  try {
    stat = file.statSync();
  } on FileSystemException {
    return _TargetState.unmanaged;
  }
  if (stat.type == FileSystemEntityType.notFound) {
    return linkType == FileSystemEntityType.link
        ? _TargetState.unmanaged
        : _TargetState.absent;
  }
  if (stat.type != FileSystemEntityType.file ||
      stat.size > _maxMarkerScanBytes) {
    return _TargetState.unmanaged;
  }
  try {
    return file.readAsStringSync().contains(tailscaleShimMarker)
        ? _TargetState.shim
        : _TargetState.unmanaged;
  } on FileSystemException {
    return _TargetState.unmanaged;
  } on FormatException {
    return _TargetState.unmanaged;
  }
}

TailscaleShimCheck _evaluateCandidates(List<String> orderedCandidates) {
  final installed = <String>[];
  String? firstConflict;
  String? shadowingConflict;
  for (final path in orderedCandidates) {
    switch (_inspectTarget(path)) {
      case _TargetState.shim:
        installed.add(path);
      case _TargetState.unmanaged:
        firstConflict ??= path;
        if (installed.isEmpty) {
          shadowingConflict ??= path;
        }
      case _TargetState.absent:
        break;
    }
  }
  if (installed.isEmpty) {
    return TailscaleShimCheck.notInstalled(conflictingPath: firstConflict);
  }
  if (shadowingConflict != null) {
    return TailscaleShimCheck(
      status: TailscaleShimStatus.shadowedByOfficial,
      installedPaths: List.unmodifiable(installed),
      conflictingPath: shadowingConflict,
    );
  }
  return TailscaleShimCheck(
    status: TailscaleShimStatus.installed,
    installedPaths: List.unmodifiable(installed),
  );
}

String _shQuote(String value) => "'${value.replaceAll("'", r"'\''")}'";

String _appleScriptStringQuote(String value) =>
    value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

List<String> macShimEndpointPaths(String appSupportDir) {
  final primary = p.join(
    appSupportDir,
    tailscaleShimDirName,
    tailscaleShimEndpointFileName,
  );
  final paths = <String>[primary];
  final base = p.basename(appSupportDir);
  final parent = p.dirname(appSupportDir);
  final sibling = switch (base) {
    'com.follow.clash' => 'com.follow.clash.debug',
    'com.follow.clash.debug' => 'com.follow.clash',
    _ => null,
  };
  if (sibling != null) {
    paths.add(
      p.join(
        parent,
        sibling,
        tailscaleShimDirName,
        tailscaleShimEndpointFileName,
      ),
    );
  }
  return paths;
}

String buildPosixTailscaleShimScript({required List<String> endpointPaths}) {
  final candidateLines = [
    for (final path in endpointPaths)
      '  try_endpoint ${_shQuote(path)} || true',
  ].join('\n');
  return '''#!/bin/sh
# $tailscaleShimMarker v1
set -eu

CURL_BIN="/usr/bin/curl"
if [ ! -x "\$CURL_BIN" ]; then
  CURL_BIN="\$(command -v curl 2>/dev/null || true)"
fi

req_file="\$(mktemp "\${TMPDIR:-/tmp}/flclash-ts-req.XXXXXX")"
out_file="\$(mktemp "\${TMPDIR:-/tmp}/flclash-ts-out.XXXXXX")"
trap 'rm -f "\$req_file" "\$out_file"' EXIT HUP INT TERM

if [ "\$#" -eq 0 ]; then
  : > "\$req_file"
else
  printf '%s\\n' "\$@" > "\$req_file"
fi

try_endpoint() {
  ep_file="\$1"
  [ -n "\$ep_file" ] || return 1
  [ -r "\$ep_file" ] || return 1
  [ -n "\$CURL_BIN" ] || return 1
  ep_url=""
  ep_token=""
  {
    IFS= read -r ep_url || true
    IFS= read -r ep_token || true
  } < "\$ep_file"
  case "\$ep_url" in
    http://127.0.0.1:*) ;;
    *) return 1 ;;
  esac
  [ -n "\$ep_token" ] || return 1
  http_code="\$("\$CURL_BIN" -s --noproxy '*' --connect-timeout 0.3 -m 1.8 -o "\$out_file" -w '%{http_code}' -X POST -H "Authorization: Bearer \$ep_token" -H "X-FlClash-Tailnet: \${FLCLASH_TAILNET:-}" --data-binary "@\$req_file" "\$ep_url" 2>/dev/null || true)"
  if [ "\$http_code" = "200" ]; then
    cat "\$out_file"
    exit 0
  fi
  if [ "\$http_code" = "422" ]; then
    cat "\$out_file" >&2
    exit 1
  fi
  return 1
}

if [ -n "\${FLCLASH_SHIM_ENDPOINT:-}" ]; then
  try_endpoint "\$FLCLASH_SHIM_ENDPOINT" || true
fi
$candidateLines

want_json=0
want_version=0
subcmd=""
skip_next=0
for arg in "\$@"; do
  if [ "\$skip_next" -eq 1 ]; then
    skip_next=0
    continue
  fi
  case "\$arg" in
    --json) want_json=1 ;;
    --version|-V) want_version=1 ;;
    --socket|--account|--tailnet) skip_next=1 ;;
    --socket=*|--account=*|--tailnet=*) ;;
    -*) ;;
    *)
      if [ -z "\$subcmd" ]; then
        subcmd="\$arg"
      fi
      ;;
  esac
done

if [ "\$want_version" -eq 1 ] || [ "\$subcmd" = "version" ]; then
  if [ "\$want_json" -eq 1 ]; then
    printf '%s\\n' '{"majorMinorPatch":"$tailscaleShimVersion","short":"$tailscaleShimVersion","gitCommit":"flclash-shim"}'
  else
    printf '%s\\n' '$tailscaleShimVersion'
    printf '%s\\n' '  tailscale commit: flclash-shim'
  fi
  exit 0
fi

if [ "\$subcmd" = "status" ] && [ "\$want_json" -eq 1 ]; then
  printf '%s\\n' '{"Version":"$tailscaleShimVersion","TUN":false,"BackendState":"Stopped","AuthURL":"","TailscaleIPs":null,"Self":null,"MagicDNSSuffix":"","CertDomains":[],"Peer":{},"User":{},"CurrentTailnet":null}'
  exit 0
fi

printf '%s\\n' 'Tailscale is stopped.' >&2
exit 1
''';
}

String buildWindowsTailscaleShimScript({required String endpointPath}) {
  return '''@echo off
:: $tailscaleShimMarker v1
setlocal enabledelayedexpansion
set "EP_FILE=%FLCLASH_SHIM_ENDPOINT%"
if "%EP_FILE%"=="" set "EP_FILE=$endpointPath"
if not exist "%EP_FILE%" goto :stopped
set "EP_URL="
set "EP_TOKEN="
for /f "usebackq delims=" %%L in ("%EP_FILE%") do (
  if not defined EP_URL (set "EP_URL=%%L") else if not defined EP_TOKEN (set "EP_TOKEN=%%L")
)
echo %EP_URL% | findstr /b "http://127.0.0.1:" >nul || goto :stopped
if not defined EP_TOKEN goto :stopped
set "REQ_FILE=%TEMP%\\flclash-ts-req-%RANDOM%%RANDOM%.txt"
set "OUT_FILE=%TEMP%\\flclash-ts-out-%RANDOM%%RANDOM%.txt"
type nul > "%REQ_FILE%"
for %%A in (%*) do (
  echo %%~A>> "%REQ_FILE%"
)
set "HTTP_CODE="
for /f "usebackq delims=" %%C in (`curl.exe -s --noproxy "*" --connect-timeout 0.3 -m 1.8 -o "%OUT_FILE%" -w "%%{http_code}" -X POST -H "Authorization: Bearer %EP_TOKEN%" -H "X-FlClash-Tailnet: %FLCLASH_TAILNET%" --data-binary "@%REQ_FILE%" "%EP_URL%" 2^>nul`) do set "HTTP_CODE=%%C"
del /q "%REQ_FILE%" 2>nul
if "%HTTP_CODE%"=="200" (
  type "%OUT_FILE%"
  del /q "%OUT_FILE%" 2>nul
  exit /b 0
)
if "%HTTP_CODE%"=="422" (
  type "%OUT_FILE%" 1>&2
  del /q "%OUT_FILE%" 2>nul
  exit /b 1
)
del /q "%OUT_FILE%" 2>nul
:stopped
set "WANT_JSON=0"
set "WANT_VER=0"
set "SUBCMD="
for %%A in (%*) do (
  if /i "%%~A"=="--json" set "WANT_JSON=1"
  if /i "%%~A"=="--version" set "WANT_VER=1"
  if "%%~A"=="-V" set "WANT_VER=1"
  if not defined SUBCMD (
    echo %%~A | findstr /b "-" >nul || set "SUBCMD=%%~A"
  )
)
if "%WANT_VER%"=="1" (
  if "%WANT_JSON%"=="1" (
    echo {"majorMinorPatch":"$tailscaleShimVersion","short":"$tailscaleShimVersion","gitCommit":"flclash-shim"}
  ) else (
    echo $tailscaleShimVersion
    echo   tailscale commit: flclash-shim
  )
  exit /b 0
)
if /i "%SUBCMD%"=="version" (
  if "%WANT_JSON%"=="1" (
    echo {"majorMinorPatch":"$tailscaleShimVersion","short":"$tailscaleShimVersion","gitCommit":"flclash-shim"}
  ) else (
    echo $tailscaleShimVersion
    echo   tailscale commit: flclash-shim
  )
  exit /b 0
)
if /i "%SUBCMD%"=="status" if "%WANT_JSON%"=="1" (
  echo {"Version":"$tailscaleShimVersion","TUN":false,"BackendState":"Stopped","AuthURL":"","TailscaleIPs":null,"Self":null,"MagicDNSSuffix":"","CertDomains":[],"Peer":{},"User":{},"CurrentTailnet":null}
  exit /b 0
)
echo Tailscale is stopped. 1>&2
exit /b 1
''';
}

Future<bool> _tryDirectPosixWrite(
  String target,
  String content,
  ProcessRunner run,
) async {
  final parent = Directory(p.dirname(target));
  if (!parent.existsSync()) return false;
  final file = File(target);
  try {
    await file.writeAsStringAtomically(content);
    final chmod = await run('/bin/chmod', ['0755', target]);
    if (chmod.exitCode != 0) {
      await file.safeDelete();
      return false;
    }
    return true;
  } on FileSystemException {
    return false;
  } on ProcessException {
    return false;
  }
}

Future<void> _writeTempScript(
  String content,
  Future<void> Function(String) use,
) async {
  final dir = await Directory.systemTemp.createTemp('flclash-ts-shim-');
  final file = File(p.join(dir.path, 'tailscale'));
  try {
    await file.writeAsString(content, flush: true);
    await use(file.path);
  } finally {
    await dir.safeDelete(recursive: true);
  }
}

class MacOSTailscaleShimInstaller implements TailscaleShimInstaller {
  MacOSTailscaleShimInstaller({
    this.cliCandidates = const [
      '/usr/local/bin/tailscale',
      '/opt/homebrew/bin/tailscale',
    ],
    this.officialAppExecutable =
        '/Applications/Tailscale.app/Contents/MacOS/Tailscale',
    this.run = Process.run,
  });

  final List<String> cliCandidates;
  final String officialAppExecutable;
  final ProcessRunner run;

  @override
  Future<TailscaleShimCheck> check() async =>
      _evaluateCandidates([officialAppExecutable, ...cliCandidates]);

  @override
  Future<TailscaleShimCheck> install({required String appSupportDir}) async {
    if (_inspectTarget(officialAppExecutable) == _TargetState.unmanaged) {
      throw MessageException(
        currentAppLocalizations.tailscaleCliShimConflict(officialAppExecutable),
      );
    }
    if (cliCandidates.isNotEmpty &&
        _inspectTarget(cliCandidates.first) == _TargetState.unmanaged) {
      throw MessageException(
        currentAppLocalizations.tailscaleCliShimConflict(cliCandidates.first),
      );
    }
    final script = buildPosixTailscaleShimScript(
      endpointPaths: macShimEndpointPaths(appSupportDir),
    );
    var wroteAny = false;
    for (final target in cliCandidates) {
      if (_inspectTarget(target) == _TargetState.unmanaged) continue;
      if (await _tryDirectPosixWrite(target, script, run)) {
        wroteAny = true;
      }
    }
    if (!wroteAny && cliCandidates.isNotEmpty) {
      final target = cliCandidates.first;
      await _writeTempScript(script, (tempPath) async {
        final command =
            'mkdir -p ${_shQuote(p.dirname(target))} && '
            '/usr/bin/install -m 0755 ${_shQuote(tempPath)} ${_shQuote(target)}';
        final result = await run('/usr/bin/osascript', [
          '-e',
          'do shell script "${_appleScriptStringQuote(command)}" with administrator privileges',
        ]);
        if (result.exitCode != 0) {
          final reason = '${result.stderr}'.trim();
          throw MessageException(
            reason.isNotEmpty ? reason : 'osascript exited ${result.exitCode}',
          );
        }
      });
    }
    return check();
  }

  @override
  Future<TailscaleShimCheck> uninstall({required String appSupportDir}) async {
    for (final target in cliCandidates) {
      if (_inspectTarget(target) != _TargetState.shim) continue;
      try {
        await File(target).delete();
      } on FileSystemException {
        final command = 'rm -f ${_shQuote(target)}';
        final result = await run('/usr/bin/osascript', [
          '-e',
          'do shell script "${_appleScriptStringQuote(command)}" with administrator privileges',
        ]);
        if (result.exitCode != 0) {
          final reason = '${result.stderr}'.trim();
          throw MessageException(
            reason.isNotEmpty ? reason : 'osascript exited ${result.exitCode}',
          );
        }
      }
    }
    return check();
  }
}

class LinuxTailscaleShimInstaller implements TailscaleShimInstaller {
  LinuxTailscaleShimInstaller({
    required this.home,
    required this.searchPath,
    List<String>? cliCandidates,
    this.run = Process.run,
    Future<bool> Function(List<String> command)? elevate,
  }) : cliCandidates =
           cliCandidates ??
           [
             '/usr/local/bin/tailscale',
             if (home.isNotEmpty) p.join(home, '.local', 'bin', 'tailscale'),
           ],
       _elevate = elevate ?? linuxElevation.elevate;

  final String home;
  final String searchPath;
  final List<String> cliCandidates;
  final ProcessRunner run;
  final Future<bool> Function(List<String> command) _elevate;

  @override
  Future<TailscaleShimCheck> check() async =>
      _evaluateCandidates(cliCandidates);

  @override
  Future<TailscaleShimCheck> install({required String appSupportDir}) async {
    if (cliCandidates.isNotEmpty &&
        _inspectTarget(cliCandidates.first) == _TargetState.unmanaged) {
      throw MessageException(
        currentAppLocalizations.tailscaleCliShimConflict(cliCandidates.first),
      );
    }
    final endpoint = p.join(
      appSupportDir,
      tailscaleShimDirName,
      tailscaleShimEndpointFileName,
    );
    final script = buildPosixTailscaleShimScript(endpointPaths: [endpoint]);
    if (cliCandidates.isNotEmpty &&
        await _tryDirectPosixWrite(cliCandidates.first, script, run)) {
      return check();
    }
    final localBin = home.isEmpty ? null : p.join(home, '.local', 'bin');
    final pathEntries = searchPath.split(':');
    if (localBin != null && pathEntries.contains(localBin)) {
      final localTarget = p.join(localBin, 'tailscale');
      if (_inspectTarget(localTarget) != _TargetState.unmanaged) {
        await Directory(localBin).create(recursive: true);
        if (await _tryDirectPosixWrite(localTarget, script, run)) {
          return check();
        }
      }
    }
    if (cliCandidates.isNotEmpty) {
      final target = cliCandidates.first;
      await _writeTempScript(script, (tempPath) async {
        final ok = await _elevate(['install', '-Dm0755', tempPath, target]);
        if (!ok) {
          throw MessageException('Failed to install $target');
        }
      });
    }
    return check();
  }

  @override
  Future<TailscaleShimCheck> uninstall({required String appSupportDir}) async {
    for (final target in cliCandidates) {
      if (_inspectTarget(target) != _TargetState.shim) continue;
      try {
        await File(target).delete();
      } on FileSystemException {
        final ok = await _elevate(['rm', '-f', target]);
        if (!ok) {
          throw MessageException('Failed to remove $target');
        }
      }
    }
    return check();
  }
}

class WindowsTailscaleShimInstaller implements TailscaleShimInstaller {
  WindowsTailscaleShimInstaller({
    required this.programFiles,
    this.appSupportDir,
    this.cliCandidates,
    this.run = Process.run,
  });

  final String programFiles;
  final String? appSupportDir;
  final List<String>? cliCandidates;
  final ProcessRunner run;

  List<String> get _officialCandidates => [
    if (programFiles.isNotEmpty)
      p.join(programFiles, 'Tailscale', 'tailscale.exe'),
  ];

  List<String> _targets(String? dir) =>
      cliCandidates ??
      [if (dir != null && dir.isNotEmpty) p.join(dir, 'bin', 'tailscale.cmd')];

  @override
  Future<TailscaleShimCheck> check() async =>
      _evaluateCandidates([..._officialCandidates, ..._targets(appSupportDir)]);

  @override
  Future<TailscaleShimCheck> install({required String appSupportDir}) async {
    for (final official in _officialCandidates) {
      if (_inspectTarget(official) == _TargetState.unmanaged) {
        throw MessageException(
          currentAppLocalizations.tailscaleCliShimConflict(official),
        );
      }
    }
    final target = _targets(appSupportDir).first;
    if (_inspectTarget(target) == _TargetState.unmanaged) {
      throw MessageException(
        currentAppLocalizations.tailscaleCliShimConflict(target),
      );
    }
    final endpoint = p.join(
      appSupportDir,
      tailscaleShimDirName,
      tailscaleShimEndpointFileName,
    );
    final binDir = p.dirname(target);
    await Directory(binDir).create(recursive: true);
    await File(target).writeAsStringAtomically(
      buildWindowsTailscaleShimScript(endpointPath: endpoint),
    );
    await _updateUserPath(binDir, add: true);
    return _evaluateCandidates([
      ..._officialCandidates,
      ..._targets(appSupportDir),
    ]);
  }

  @override
  Future<TailscaleShimCheck> uninstall({required String appSupportDir}) async {
    for (final target in _targets(appSupportDir)) {
      if (_inspectTarget(target) != _TargetState.shim) continue;
      await File(target).safeDelete();
      await _updateUserPath(p.dirname(target), add: false);
    }
    return _evaluateCandidates([
      ..._officialCandidates,
      ..._targets(appSupportDir),
    ]);
  }

  Future<void> _updateUserPath(String binDir, {required bool add}) async {
    final escaped = binDir.replaceAll("'", "''");
    final script = add
        ? "\$p=[Environment]::GetEnvironmentVariable('Path','User');if(\$null -eq \$p){\$p=''};\$parts=\$p -split ';' | Where-Object{\$_ -ne ''};if(\$parts -notcontains '$escaped'){\$next=(\$parts + '$escaped') -join ';';[Environment]::SetEnvironmentVariable('Path',\$next,'User')}"
        : "\$p=[Environment]::GetEnvironmentVariable('Path','User');if(\$null -eq \$p){exit 0};\$parts=\$p -split ';' | Where-Object{\$_ -ne '' -and \$_ -ne '$escaped'};[Environment]::SetEnvironmentVariable('Path',(\$parts -join ';'),'User')";
    await run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      script,
    ]);
  }
}
