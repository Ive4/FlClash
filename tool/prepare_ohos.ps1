[CmdletBinding()]
param(
    [string]$OhosNdkHome = '',
    [switch]$SkipNativeRust
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$OhosTarget = 'aarch64-unknown-linux-ohos'
$OhosTargetEnv = 'aarch64_unknown_linux_ohos'
$OhosTargetUpper = 'AARCH64_UNKNOWN_LINUX_OHOS'
$SqliteVersion = '3540100'
$SqliteUrl = "https://www.sqlite.org/2026/sqlite-amalgamation-$SqliteVersion.zip"
$SqliteSha3_256 = '92281c86e2957f9b9305890f9ac04204caa7b677cc868dc326d942689df28e30'

$runningOnWindows = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT') -or (-not $PSVersionTable.Platform)
$pathSep = if ($runningOnWindows) { ';' } else { ':' }
$exeExt = if ($runningOnWindows) { '.exe' } else { '' }
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Write-Utf8NoBom {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Resolve-PubCache {
    if ($env:PUB_CACHE -and (Test-Path -LiteralPath $env:PUB_CACHE)) {
        return $env:PUB_CACHE
    }
    if ($runningOnWindows -and $env:LOCALAPPDATA) {
        $winCache = Join-Path $env:LOCALAPPDATA 'Pub\Cache'
        if (Test-Path -LiteralPath $winCache) { return $winCache }
    }
    if ($env:HOME) {
        $posixCache = Join-Path $env:HOME '.pub-cache'
        if (Test-Path -LiteralPath $posixCache) { return $posixCache }
    }
    throw 'Could not locate Pub cache directory (set PUB_CACHE).'
}

function Resolve-LockVersion {
    param([string]$LockText, [string]$PackageName)
    $pattern = "(?m)^  $([regex]::Escape($PackageName)):\r?\n(?:    [^\r\n]*\r?\n)*?    version: `"([^`"]+)`""
    $match = [regex]::Match($LockText, $pattern)
    if (-not $match.Success) {
        throw "Package '$PackageName' not found in pubspec.lock."
    }
    return $match.Groups[1].Value
}

function Resolve-OhosNdk {
    param([string]$Explicit)
    foreach ($root in @($Explicit, $env:OHOS_NDK_HOME, $env:OHOS_BASE_SDK_HOME, $env:DEVECO_SDK_HOME)) {
        if (-not $root -or -not (Test-Path -LiteralPath $root)) { continue }
        foreach ($probe in @($root, (Join-Path $root 'native'), (Join-Path $root 'default/openharmony/native'))) {
            $clang = Join-Path $probe "llvm/bin/clang$exeExt"
            if ((Test-Path -LiteralPath $clang) -and (Test-Path -LiteralPath (Join-Path $probe 'sysroot'))) {
                return (Resolve-Path -LiteralPath $probe).Path
            }
        }
    }
    throw 'OHOS Native NDK not found. Pass -OhosNdkHome or set OHOS_NDK_HOME.'
}

function Copy-CleanTree {
    param([string]$Source, [string]$Dest, [string[]]$ExcludeNames = @('.git', 'target'))
    if (Test-Path -LiteralPath $Dest) {
        Remove-Item -LiteralPath $Dest -Recurse -Force
    }
    New-Item -ItemType Directory -Path $Dest -Force | Out-Null
    Get-ChildItem -LiteralPath $Source -Force | ForEach-Object {
        if ($ExcludeNames -contains $_.Name) { return }
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Dest $_.Name) -Recurse -Force
    }
}

function Patch-TargetPlatformSwitches {
    param([string]$Root)
    $files = Get-ChildItem -LiteralPath $Root -Recurse -File -Filter '*.dart'
    $patchedCount = 0
    foreach ($file in $files) {
        $text = [System.IO.File]::ReadAllText($file.FullName, $utf8NoBom)
        if ($text -notmatch 'TargetPlatform\.android' -or $text -match 'TargetPlatform\.ohos') {
            continue
        }
        $updated = [regex]::Replace($text, 'case\s+TargetPlatform\.android\s*:', "case TargetPlatform.android:`n      case TargetPlatform.ohos:")
        $updated = [regex]::Replace($updated, '(?<!(?:==|!=)\s*)TargetPlatform\.android\s*\|\|', 'TargetPlatform.android || TargetPlatform.ohos ||')
        $updated = [regex]::Replace($updated, 'TargetPlatform\.android\s*=>', 'TargetPlatform.android || TargetPlatform.ohos =>')
        if ($updated -ne $text) {
            Write-Utf8NoBom -Path $file.FullName -Content $updated
            $patchedCount++
        }
    }
    return $patchedCount
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$lockText = Get-Content -LiteralPath (Join-Path $repoRoot 'pubspec.lock') -Raw
$pubCache = Resolve-PubCache
$hostedDir = Join-Path $pubCache 'hosted/pub.dev'
$stageRoot = Join-Path $repoRoot '.dart_tool/ohos-packages'
$cacheRoot = Join-Path $repoRoot '.dart_tool/ohos_build_cache'
New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null

foreach ($pkg in @('material_ui', 'cupertino_ui')) {
    $ver = Resolve-LockVersion -LockText $lockText -PackageName $pkg
    $src = Join-Path $hostedDir "$pkg-$ver"
    if (-not (Test-Path -LiteralPath $src)) {
        throw "Cached package not found: $src"
    }
    $dst = Join-Path $stageRoot $pkg
    Copy-CleanTree -Source $src -Dest $dst
    $n = Patch-TargetPlatformSwitches -Root (Join-Path $dst 'lib')
    Write-Host "  staged $pkg ($ver): patched $n file(s)"
}

$prismDst = Join-Path $stageRoot 'prism_ui'
Copy-CleanTree -Source (Join-Path $repoRoot 'plugins/prism_ui') -Dest $prismDst
$prismPatched = Patch-TargetPlatformSwitches -Root (Join-Path $prismDst 'lib')
Write-Host "  staged prism_ui: patched $prismPatched file(s)"

$ndkPath = Resolve-OhosNdk -Explicit $OhosNdkHome
$llvmBin = Join-Path $ndkPath 'llvm/bin'
$clang = Join-Path $llvmBin "clang$exeExt"
$clangxx = Join-Path $llvmBin "clang++$exeExt"
$ar = Join-Path $llvmBin "llvm-ar$exeExt"
$ranlib = Join-Path $llvmBin "llvm-ranlib$exeExt"
$sysrootFwd = (Join-Path $ndkPath 'sysroot').Replace('\', '/')

$sqliteVer = Resolve-LockVersion -LockText $lockText -PackageName 'sqlite3'
$sqliteSrc = Join-Path $hostedDir "sqlite3-$sqliteVer"
if (-not (Test-Path -LiteralPath $sqliteSrc)) {
    throw "Cached sqlite3 package not found: $sqliteSrc"
}
$sqliteDst = Join-Path $stageRoot 'sqlite3'
Copy-CleanTree -Source $sqliteSrc -Dest $sqliteDst

$amalgCache = Join-Path $cacheRoot 'sqlite-amalgamation'
New-Item -ItemType Directory -Path $amalgCache -Force | Out-Null
$zipPath = Join-Path $amalgCache "sqlite-amalgamation-$SqliteVersion.zip"
$extractDir = Join-Path $amalgCache "sqlite-amalgamation-$SqliteVersion"
if (-not (Test-Path -LiteralPath $zipPath)) {
    Write-Host "  downloading SQLite amalgamation $SqliteVersion..."
    Invoke-WebRequest -Uri $SqliteUrl -OutFile $zipPath -UseBasicParsing
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($python) {
        $actual = (& $python.Source -c "import hashlib,sys; print(hashlib.sha3_256(open(sys.argv[1],'rb').read()).hexdigest())" $zipPath).Trim().ToLowerInvariant()
        if ($actual -ne $SqliteSha3_256) {
            Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
            throw "SQLite amalgamation SHA3-256 mismatch: expected $SqliteSha3_256, got $actual"
        }
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $extractDir 'sqlite3.c'))) {
    Expand-Archive -LiteralPath $zipPath -DestinationPath $amalgCache -Force
}
$sqliteSrcDir = Join-Path $sqliteDst 'src'
New-Item -ItemType Directory -Path $sqliteSrcDir -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $extractDir 'sqlite3.c') -Destination (Join-Path $sqliteSrcDir 'sqlite3.c') -Force
Copy-Item -LiteralPath (Join-Path $extractDir 'sqlite3.h') -Destination (Join-Path $sqliteSrcDir 'sqlite3.h') -Force

$sqliteBuildDir = Join-Path $sqliteDst 'build'
New-Item -ItemType Directory -Path $sqliteBuildDir -Force | Out-Null
$sqliteSo = Join-Path $sqliteBuildDir 'libsqlite3.so'
$sqliteArgs = @(
    '--target=aarch64-linux-ohos',
    "--sysroot=$sysrootFwd",
    '-shared',
    '-fPIC',
    '-O2',
    '-ffunction-sections',
    '-fdata-sections',
    '-Wl,--gc-sections',
    '-Wl,-Bsymbolic',
    '-Wl,-soname,libsqlite3.so',
    '-DSQLITE_ENABLE_DBSTAT_VTAB',
    '-DSQLITE_ENABLE_FTS5',
    '-DSQLITE_ENABLE_RTREE',
    '-DSQLITE_ENABLE_MATH_FUNCTIONS',
    '-DSQLITE_DQS=0',
    '-DSQLITE_DEFAULT_MEMSTATUS=0',
    '-DSQLITE_TEMP_STORE=2',
    '-DSQLITE_MAX_EXPR_DEPTH=0',
    '-DSQLITE_STRICT_SUBTYPE=1',
    '-DSQLITE_OMIT_AUTHORIZATION',
    '-DSQLITE_OMIT_DECLTYPE',
    '-DSQLITE_OMIT_DEPRECATED',
    '-DSQLITE_OMIT_PROGRESS_CALLBACK',
    '-DSQLITE_OMIT_SHARED_CACHE',
    '-DSQLITE_OMIT_TCL_VARIABLE',
    '-DSQLITE_USE_ALLOCA',
    '-DSQLITE_ENABLE_SESSION',
    '-DSQLITE_ENABLE_PREUPDATE_HOOK',
    '-DSQLITE_UNTESTABLE',
    '-DSQLITE_HAVE_ISNAN',
    '-DSQLITE_HAVE_LOCALTIME_R',
    '-D_GNU_SOURCE',
    '-I', $sqliteSrcDir,
    (Join-Path $sqliteSrcDir 'sqlite3.c'),
    '-lm',
    '-o', $sqliteSo
)
Write-Host "  compiling libsqlite3.so ($SqliteVersion) for aarch64-linux-ohos..."
& $clang @sqliteArgs
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $sqliteSo)) {
    throw "Failed to compile libsqlite3.so for OHOS (exit $LASTEXITCODE)."
}

$sqliteHookPath = Join-Path $sqliteDst 'hook/build.dart'
$minimalSqliteHook = @'
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) {
      return;
    }
    final libUri = input.packageRoot.resolve('build/libsqlite3.so');
    output.dependencies.add(libUri);
    output.assets.code.add(
      CodeAsset(
        package: 'sqlite3',
        name: 'src/ffi/libsqlite3.g.dart',
        linkMode: DynamicLoadingBundled(),
        file: libUri,
      ),
    );
  });
}
'@
Write-Utf8NoBom -Path $sqliteHookPath -Content "$minimalSqliteHook`n"
Write-Host "  staged sqlite3 ($sqliteVer) with prebuilt libsqlite3.so ($SqliteVersion)"

if (-not $SkipNativeRust) {
    $nativeDst = Join-Path $stageRoot 'native_rust'
    Copy-CleanTree -Source (Join-Path $repoRoot 'plugins/native/rust') -Dest $nativeDst
    $cargoToml = Join-Path $nativeDst 'Cargo.toml'
    $cargoText = [System.IO.File]::ReadAllText($cargoToml, $utf8NoBom)
    $cargoText = [regex]::Replace($cargoText, '(?<![a-z_])target_os\s*=\s*"android"', 'any(target_os = "android", target_env = "ohos")')
    $cargoText = [regex]::Replace($cargoText, '(?<![a-z_])target_os\s*=\s*"linux"', 'all(target_os = "linux", not(target_env = "ohos"))')
    Write-Utf8NoBom -Path $cargoToml -Content $cargoText
    Get-ChildItem -LiteralPath (Join-Path $nativeDst 'src') -Recurse -File -Filter '*.rs' | ForEach-Object {
        $rsText = [System.IO.File]::ReadAllText($_.FullName, $utf8NoBom)
        $rsUpdated = [regex]::Replace($rsText, '(?<![a-z_])target_os\s*=\s*"android"', 'any(target_os = "android", target_env = "ohos")')
        $rsUpdated = [regex]::Replace($rsUpdated, '(?<![a-z_])target_os\s*=\s*"linux"', 'all(target_os = "linux", not(target_env = "ohos"))')
        if ($rsUpdated -ne $rsText) {
            Write-Utf8NoBom -Path $_.FullName -Content $rsUpdated
        }
    }

    $wrapperDir = Join-Path $cacheRoot 'wrappers'
    $wrapperExt = if ($runningOnWindows) { '.cmd' } else { '.sh' }
    $ccWrapper = Join-Path $wrapperDir "$OhosTarget-clang$wrapperExt"
    $cxxWrapper = Join-Path $wrapperDir "$OhosTarget-clang++$wrapperExt"
    if ($runningOnWindows) {
        Write-Utf8NoBom -Path $ccWrapper -Content "@echo off`r`n`"$clang`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" %*`r`n"
        Write-Utf8NoBom -Path $cxxWrapper -Content "@echo off`r`n`"$clangxx`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" %*`r`n"
    } else {
        Write-Utf8NoBom -Path $ccWrapper -Content "#!/usr/bin/env sh`nexec `"$clang`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" `"`$@`"`n"
        Write-Utf8NoBom -Path $cxxWrapper -Content "#!/usr/bin/env sh`nexec `"$clangxx`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" `"`$@`"`n"
        & chmod +x $ccWrapper $cxxWrapper
    }

    $prevPath = $env:PATH
    $env:PATH = "$llvmBin$pathSep$prevPath"
    Set-Item -Path "Env:CC_$OhosTargetEnv" -Value $ccWrapper
    Set-Item -Path "Env:CXX_$OhosTargetEnv" -Value $cxxWrapper
    Set-Item -Path "Env:AR_$OhosTargetEnv" -Value $ar
    Set-Item -Path "Env:RANLIB_$OhosTargetEnv" -Value $ranlib
    Set-Item -Path "Env:CARGO_TARGET_${OhosTargetUpper}_LINKER" -Value $ccWrapper
    Push-Location -LiteralPath $nativeDst
    try {
        & cargo build --release --target $OhosTarget
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build native_rust failed with exit code $LASTEXITCODE."
        }
    } finally {
        Pop-Location
        $env:PATH = $prevPath
    }
    $nativeSo = Join-Path $nativeDst "target/$OhosTarget/release/libnative.so"
    if (-not (Test-Path -LiteralPath $nativeSo)) {
        throw "Expected native library not found: $nativeSo"
    }
    $entryLibs = Join-Path $repoRoot 'ohos/entry/libs/arm64-v8a'
    New-Item -ItemType Directory -Path $entryLibs -Force | Out-Null
    Copy-Item -LiteralPath $nativeSo -Destination (Join-Path $entryLibs 'libnative.so') -Force
    Write-Host "  staged libnative.so -> ohos/entry/libs/arm64-v8a/libnative.so"
}

$overridesPath = Join-Path $cacheRoot 'pubspec_overrides.ohos.yaml'
$overridesContent = @'
dependency_overrides:
  material_ui:
    path: .dart_tool/ohos-packages/material_ui
  cupertino_ui:
    path: .dart_tool/ohos-packages/cupertino_ui
  prism_ui:
    path: .dart_tool/ohos-packages/prism_ui
  sqlite3:
    path: .dart_tool/ohos-packages/sqlite3
'@
Write-Utf8NoBom -Path $overridesPath -Content "$overridesContent`n"
Write-Host "  wrote $overridesPath"
