[CmdletBinding()]
param(
    [ValidateSet('release', 'profile', 'debug')]
    [string]$BuildMode = 'release',

    [ValidateSet('hap', 'app')]
    [string]$Target = 'hap',

    [ValidateSet('', 'dev', 'pre', 'stable')]
    [string]$Env = '',

    [string]$Tag = '',

    [string]$Out = 'dist',

    [string]$OhosNdkHome = '',

    [string]$FlutterOhosBin = '',

    [string]$OverridesFile = '',

    [switch]$CoreOnly,

    [switch]$SkipCore,

    [switch]$DisableNativeHook,

    [switch]$SkipSubmodules,

    [switch]$SkipPubGet,

    [switch]$NoCodesign,

    [switch]$ClearProxy,

    [switch]$DryRun,

    [switch]$VerboseBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($CoreOnly -and $SkipCore) {
    throw 'Cannot combine -CoreOnly and -SkipCore.'
}

$CaBundleUrl = 'https://curl.se/ca/cacert-2026-09-25.pem'
$CaBundleSha256 = 'a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505'
$OhosTarget = 'aarch64-unknown-linux-ohos'
$OhosTargetEnv = 'aarch64_unknown_linux_ohos'
$OhosTargetUpper = 'AARCH64_UNKNOWN_LINUX_OHOS'

$runningOnWindows = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT') -or (-not $PSVersionTable.Platform)
$pathSep = if ($runningOnWindows) { ';' } else { ':' }
$exeExt = if ($runningOnWindows) { '.exe' } else { '' }
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Write-Utf8NoBomFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Add-PathEntry {
    param([Parameter(Mandatory = $true)][string]$Entry)
    $trimmed = $Entry.TrimEnd('\', '/')
    if (-not $trimmed) { return }
    $parts = @()
    if ($env:PATH) {
        $parts = $env:PATH.Split($pathSep) | Where-Object { $_ -and $_.TrimEnd('\', '/') -ine $trimmed }
    }
    $env:PATH = (@($trimmed) + @($parts)) -join $pathSep
}

function Restore-EnvVar {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        $Value
    )
    if ($null -eq $Value) {
        Remove-Item -Path ("Env:" + $Name) -ErrorAction SilentlyContinue
    } else {
        Set-Item -Path ("Env:" + $Name) -Value $Value
    }
}

function Find-CommandPath {
    param([Parameter(Mandatory = $true)][string]$Name)
    $cmd = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Test-ValidOhosNdk {
    param([string]$Candidate)
    if (-not $Candidate -or -not (Test-Path -LiteralPath $Candidate)) { return $false }
    $clang = Join-Path $Candidate (Join-Path 'llvm' (Join-Path 'bin' "clang$exeExt"))
    $sysroot = Join-Path $Candidate 'sysroot'
    return (Test-Path -LiteralPath $clang) -and (Test-Path -LiteralPath $sysroot)
}

function Resolve-OhosNdk {
    param([string]$Explicit)
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($item in @($Explicit, $env:OHOS_NDK_HOME, $env:OHOS_BASE_SDK_HOME, $env:DEVECO_SDK_HOME)) {
        if ($item) { $roots.Add($item) }
    }
    if (-not $runningOnWindows -and $env:HOME) {
        $roots.Add((Join-Path $env:HOME 'Library/OpenHarmony/Sdk'))
        $roots.Add('/Applications/DevEco-Studio.app/Contents/sdk')
    }

    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $probes = @(
            $root,
            (Join-Path $root 'native'),
            (Join-Path $root 'default/openharmony/native'),
            (Join-Path $root 'default/hms/native')
        )
        foreach ($probe in $probes) {
            if (Test-ValidOhosNdk $probe) {
                return (Resolve-Path -LiteralPath $probe).Path
            }
        }
        $apiDirs = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+$' } |
            Sort-Object { [int]$_.Name } -Descending
        foreach ($apiDir in $apiDirs) {
            $probe = Join-Path $apiDir.FullName 'openharmony/native'
            if (Test-ValidOhosNdk $probe) {
                return (Resolve-Path -LiteralPath $probe).Path
            }
        }
    }
    return $null
}

function Resolve-BuildVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string]$RequestedTag
    )
    $pubspecText = Get-Content -LiteralPath (Join-Path $Root 'pubspec.yaml') -Raw
    $verMatch = [regex]::Match($pubspecText, '(?m)^version:\s*(\S+)')
    if (-not $verMatch.Success) {
        throw 'Could not parse version from pubspec.yaml.'
    }
    $pubspecVersion = $verMatch.Groups[1].Value
    $verParts = $pubspecVersion -split '\+', 2
    $buildName = $verParts[0]
    $buildNumber = if ($verParts.Count -gt 1) { $verParts[1] } else { '1' }

    $resolvedTag = $RequestedTag
    if (-not $resolvedTag) {
        $tags = @(& git tag --points-at HEAD --list 'v*' --sort=-v:refname 2>$null)
        if ($LASTEXITCODE -eq 0 -and $tags.Count -gt 0 -and $tags[0].Trim()) {
            $resolvedTag = $tags[0].Trim()
        }
    }

    if (-not $resolvedTag) {
        $releaseVersionPath = Join-Path (Join-Path (Join-Path $Root 'lib') 'common') 'release_version.dart'
        if (Test-Path -LiteralPath $releaseVersionPath) {
            $rvText = Get-Content -LiteralPath $releaseVersionPath -Raw
            $revMatch = [regex]::Match($rvText, '(?m)^\s*const(?:\s+int\??)?\s+forkReleaseRevision\s*=\s*([1-9]\d*)\s*;')
            if ($revMatch.Success) {
                $resolvedTag = "v$buildName-$($revMatch.Groups[1].Value)"
            }
        }
    }

    if ($resolvedTag) {
        if ($resolvedTag -notmatch '^v\d+\.\d+\.\d+(-(pre\.)?\d+(\+\d+)?)?$') {
            throw "Tag '$resolvedTag' is not vX.Y.Z, vX.Y.Z-N[+M], or vX.Y.Z-pre.N[+M]."
        }
        $releaseVersion = $resolvedTag.Substring(1).Replace('+', '.')
    } else {
        $commit = ((& git rev-parse HEAD 2>$null) | Out-String).Trim()
        $epochText = ((& git show -s --format=%ct HEAD 2>$null) | Out-String).Trim()
        if (-not $commit -or $commit.Length -lt 7 -or -not $epochText) {
            throw 'Failed to read HEAD commit metadata from git.'
        }
        $utcDate = [DateTimeOffset]::FromUnixTimeSeconds([int64]$epochText).UtcDateTime
        $day = $utcDate.ToString('yyyyMMdd')
        $releaseVersion = "$buildName-nightly.$day.$($commit.Substring(0, 7))"
    }

    return @{
        BuildName      = $buildName
        BuildNumber    = $buildNumber
        ReleaseVersion = $releaseVersion
        Tag            = $resolvedTag
    }
}

function Disable-BuildHooks {
    param([Parameter(Mandatory = $true)][string]$Text)
    $updated = $Text
    foreach ($pkg in @('setup', 'native')) {
        $pattern = "(?m)(^hooks:\r?\n(?:^[ \t]+[^\r\n]*\r?\n)*?^[ \t]+user_defines:\r?\n(?:^[ \t]+[^\r\n]*\r?\n)*?^[ \t]+${pkg}:\r?\n^[ \t]+build_assets:[ \t]*)true\b"
        $next = [regex]::Replace($updated, $pattern, '${1}false', 1)
        if ($next -eq $updated) {
            $alreadyFalse = [regex]::IsMatch($updated, "(?m)^hooks:\r?\n(?:^[ \t]+[^\r\n]*\r?\n)*?^[ \t]+user_defines:\r?\n(?:^[ \t]+[^\r\n]*\r?\n)*?^[ \t]+${pkg}:\r?\n^[ \t]+build_assets:[ \t]*false\b")
            if (-not $alreadyFalse) {
                throw "Could not locate hooks.user_defines.$pkg.build_assets in pubspec.yaml."
            }
        }
        $updated = $next
    }
    return $updated
}

function Restore-FileSnapshot {
    param([Parameter(Mandatory = $true)][hashtable]$Snapshot)
    if ($Snapshot.Existed) {
        [System.IO.File]::WriteAllBytes($Snapshot.Path, $Snapshot.Bytes)
    } elseif (Test-Path -LiteralPath $Snapshot.Path) {
        Remove-Item -LiteralPath $Snapshot.Path -Force -ErrorAction SilentlyContinue
    }
}

function New-FileSnapshot {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (Test-Path -LiteralPath $Path) {
        return @{
            Path    = $Path
            Existed = $true
            Bytes   = [System.IO.File]::ReadAllBytes($Path)
        }
    }
    return @{
        Path    = $Path
        Existed = $false
        Bytes   = $null
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = if ([System.IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path $repoRoot $Out }

$trackedEnvVars = @(
    'PATH',
    'LIBCLANG_PATH',
    'CARGO_INCREMENTAL',
    'all_proxy',
    'ALL_PROXY',
    'CONCORD_PRODUCT_NAME',
    'CONCORD_TSNET_REQUIRED',
    'GO',
    'OHOS_NDK_HOME',
    'BORING_BSSL_RUST_CPPLIB',
    'AWS_LC_SYS_NO_JITTER_ENTROPY',
    "CC_$OhosTargetEnv",
    "CXX_$OhosTargetEnv",
    "AR_$OhosTargetEnv",
    "RANLIB_$OhosTargetEnv",
    "CARGO_TARGET_${OhosTargetUpper}_LINKER",
    "BINDGEN_EXTRA_CLANG_ARGS_$OhosTargetEnv",
    "CFLAGS_$OhosTargetEnv",
    "CXXFLAGS_$OhosTargetEnv",
    "CMAKE_TOOLCHAIN_FILE_$OhosTargetEnv",
    "CMAKE_GENERATOR_$OhosTargetEnv"
)
$savedEnv = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
foreach ($name in $trackedEnvVars) {
    $item = Get-Item -Path ("Env:" + $name) -ErrorAction SilentlyContinue
    $savedEnv[$name] = if ($null -eq $item) { $null } else { $item.Value }
}

$issues = New-Object System.Collections.Generic.List[string]
function Add-Issue {
    param([Parameter(Mandatory = $true)][string]$Message)
    if ($DryRun) {
        Write-Warning "[dry-run] $Message"
    } else {
        $issues.Add($Message)
    }
}

Push-Location -LiteralPath $repoRoot
try {
    $version = Resolve-BuildVersion -Root $repoRoot -RequestedTag $Tag
    Write-Host ("HarmonyOS build version: {0} (build-name={1}, build-number={2})" -f $version.ReleaseVersion, $version.BuildName, $version.BuildNumber)

    $env:CARGO_INCREMENTAL = '0'
    if ($ClearProxy) {
        Remove-Item -Path Env:all_proxy -ErrorAction SilentlyContinue
        Remove-Item -Path Env:ALL_PROXY -ErrorAction SilentlyContinue
    }

    if (-not $SkipCore) {
        Write-Host '==> Stage 1: Concord HarmonyOS Core (concord-ohos -> libconcord.so)'
        $concordManifest = Join-Path $repoRoot 'concord/Cargo.toml'
        if (-not (Test-Path -LiteralPath $concordManifest)) {
            if ($SkipSubmodules) {
                Add-Issue 'concord submodule is missing.'
            } elseif ($DryRun) {
                Write-Host '# [dry-run] git submodule update --init --recursive'
            } else {
                Write-Host '==> Initializing submodules'
                & git submodule update --init --recursive
                if ($LASTEXITCODE -ne 0) {
                    throw "git submodule update failed with exit code $LASTEXITCODE."
                }
            }
        }

        foreach ($tool in @('cargo', 'rustup', 'go')) {
            if (-not (Find-CommandPath $tool)) {
                Add-Issue "Required tool not found on PATH: $tool"
            }
        }

        $goModFile = Join-Path $repoRoot 'concord/crates/tsnet/go/go.mod'
        if ((Test-Path -LiteralPath $goModFile) -and (Find-CommandPath 'go')) {
            $goModContent = Get-Content -LiteralPath $goModFile -Raw
            $goMatch = [regex]::Match($goModContent, '(?m)^toolchain\s+(go\S+)')
            if ($goMatch.Success) {
                $expectedGo = $goMatch.Groups[1].Value
                $prevGoToolchain = $env:GOTOOLCHAIN
                $env:GOTOOLCHAIN = 'local'
                try {
                    $actualGo = ((& go env GOVERSION 2>$null) | Out-String).Trim()
                } finally {
                    Restore-EnvVar -Name 'GOTOOLCHAIN' -Value $prevGoToolchain
                }
                if ($LASTEXITCODE -ne 0 -or $actualGo -ne $expectedGo) {
                    Add-Issue "Go version mismatch: concord/crates/tsnet/go/go.mod requires '$expectedGo', found '$actualGo'."
                }
            }
        }

        $rustToolchainFile = Join-Path $repoRoot 'concord/rust-toolchain.toml'
        if ((Test-Path -LiteralPath $rustToolchainFile) -and (Find-CommandPath 'rustup')) {
            $rustContent = Get-Content -LiteralPath $rustToolchainFile -Raw
            $channelMatch = [regex]::Match($rustContent, '(?m)^\s*channel\s*=\s*"([^"]+)"')
            if ($channelMatch.Success) {
                $rustChannel = $channelMatch.Groups[1].Value
                $installedToolchains = @(& rustup toolchain list 2>$null)
                if ($LASTEXITCODE -ne 0 -or -not ($installedToolchains | Where-Object { $_ -like "$rustChannel*" })) {
                    Add-Issue "Pinned Rust toolchain '$rustChannel' is not installed. Run: rustup toolchain install $rustChannel"
                } else {
                    $installedTargets = @(& rustup target list --installed --toolchain $rustChannel 2>$null)
                    if ($LASTEXITCODE -ne 0 -or -not ($installedTargets -contains $OhosTarget)) {
                        Add-Issue "Rust target '$OhosTarget' is missing for toolchain '$rustChannel'. Run: rustup target add $OhosTarget --toolchain $rustChannel"
                    }
                }
            }
        }

        $caBundlePath = Join-Path $repoRoot 'concord/assets/ca-certificates.crt'
        if (-not (Test-Path -LiteralPath $caBundlePath)) {
            if ($DryRun) {
                Write-Host "# [dry-run] fetch CA bundle from $CaBundleUrl -> concord/assets/ca-certificates.crt"
            } elseif (Test-Path -LiteralPath (Split-Path -Parent $caBundlePath)) {
                Write-Host '==> Fetching pinned CA certificate bundle'
                $caTemp = "$caBundlePath.tmp"
                try {
                    Invoke-WebRequest -Uri $CaBundleUrl -OutFile $caTemp -UseBasicParsing
                    $actualHash = (Get-FileHash -Algorithm SHA256 -Path $caTemp).Hash.ToLowerInvariant()
                    if ($actualHash -ne $CaBundleSha256) {
                        throw "CA bundle SHA-256 mismatch: expected $CaBundleSha256, got $actualHash."
                    }
                    Move-Item -LiteralPath $caTemp -Destination $caBundlePath -Force
                } catch {
                    if (Test-Path -LiteralPath $caTemp) {
                        Remove-Item -LiteralPath $caTemp -Force -ErrorAction SilentlyContinue
                    }
                    throw
                }
            } else {
                Add-Issue 'concord/assets directory is missing; initialize submodules first.'
            }
        }

        $ndkPath = Resolve-OhosNdk -Explicit $OhosNdkHome
        if (-not $ndkPath) {
            Add-Issue 'OHOS Native NDK not found. Pass -OhosNdkHome or set OHOS_NDK_HOME / OHOS_BASE_SDK_HOME / DEVECO_SDK_HOME.'
        } else {
            Write-Host "  OHOS NDK: $ndkPath"
        }

        if ($issues.Count -gt 0) {
            Write-Host 'HarmonyOS core preflight failed:' -ForegroundColor Red
            foreach ($issue in $issues) {
                Write-Host "  - $issue" -ForegroundColor Red
            }
            exit 1
        }

        $productName = 'FlClash'
        $buildConfigPath = Join-Path $repoRoot 'build_config.yaml'
        if (Test-Path -LiteralPath $buildConfigPath) {
            $bcText = Get-Content -LiteralPath $buildConfigPath -Raw
            $pm = [regex]::Match($bcText, '(?m)^\s*product_name:\s*(.+?)\s*$')
            if ($pm.Success) {
                $productName = $pm.Groups[1].Value.Trim("'", '"')
            }
        }

        if ($ndkPath) {
            $llvmBinDir = Join-Path $ndkPath 'llvm/bin'
            $llvmLibDir = Join-Path $ndkPath 'llvm/lib'
            $clangPath = Join-Path $llvmBinDir "clang$exeExt"
            $clangxxPath = Join-Path $llvmBinDir "clang++$exeExt"
            $arPath = Join-Path $llvmBinDir "llvm-ar$exeExt"
            $ranlibPath = Join-Path $llvmBinDir "llvm-ranlib$exeExt"
            $sysrootFwd = (Join-Path $ndkPath 'sysroot').Replace('\', '/')
            $cmakeBinDir = Join-Path $ndkPath 'build-tools/cmake/bin'
            $ohosToolchainCmake = Join-Path $ndkPath 'build/cmake/ohos.toolchain.cmake'

            $cacheDir = Join-Path $repoRoot '.dart_tool/ohos_build_cache'
            $wrapperDir = Join-Path $cacheDir 'wrappers'
            $wrapperExt = if ($runningOnWindows) { '.cmd' } else { '.sh' }
            $ccWrapper = Join-Path $wrapperDir "$OhosTarget-clang$wrapperExt"
            $cxxWrapper = Join-Path $wrapperDir "$OhosTarget-clang++$wrapperExt"
            $cmakeWrapper = Join-Path $cacheDir 'arm64-v8a.toolchain.cmake'

            $existingCflags = $savedEnv["CFLAGS_$OhosTargetEnv"]
            $existingCxxflags = $savedEnv["CXXFLAGS_$OhosTargetEnv"]
            $cflags = if ($existingCflags) { "$existingCflags -DNDEBUG" } else { '-DNDEBUG' }
            $cxxflags = if ($existingCxxflags) { "$existingCxxflags -DNDEBUG" } else { '-DNDEBUG' }

            if ($DryRun) {
                Write-Host "  [dry-run] CONCORD_PRODUCT_NAME=$productName"
                Write-Host '  [dry-run] CONCORD_TSNET_REQUIRED=1'
                Write-Host "  [dry-run] OHOS_NDK_HOME=$ndkPath"
                Write-Host '  [dry-run] BORING_BSSL_RUST_CPPLIB=c++_static'
                Write-Host '  [dry-run] AWS_LC_SYS_NO_JITTER_ENTROPY=1'
                Write-Host "  [dry-run] CC_$OhosTargetEnv=$ccWrapper"
                Write-Host "  [dry-run] CXX_$OhosTargetEnv=$cxxWrapper"
                Write-Host "  [dry-run] AR_$OhosTargetEnv=$arPath"
                Write-Host "  [dry-run] RANLIB_$OhosTargetEnv=$ranlibPath"
                Write-Host "  [dry-run] CARGO_TARGET_${OhosTargetUpper}_LINKER=$ccWrapper"
                Write-Host "  [dry-run] BINDGEN_EXTRA_CLANG_ARGS_$OhosTargetEnv=--sysroot=`"$sysrootFwd`" --target=aarch64-linux-ohos"
                Write-Host "  [dry-run] CFLAGS_$OhosTargetEnv=$cflags"
                Write-Host "  [dry-run] CXXFLAGS_$OhosTargetEnv=$cxxflags"
                if (Test-Path -LiteralPath $ohosToolchainCmake) {
                    Write-Host "  [dry-run] CMAKE_TOOLCHAIN_FILE_$OhosTargetEnv=$cmakeWrapper"
                }
                Write-Host "  [dry-run] (cd concord) cargo build --release --locked --target $OhosTarget -p concord-ohos --message-format=json-render-diagnostics"
                Write-Host "  [dry-run] stage concord/target/$OhosTarget/release/libconcord_ohos.so -> $(Join-Path $outDir 'ohos/arm64-v8a/libconcord.so')"
                Write-Host "  [dry-run] stage concord-tsnet libconcord_tsnet.so -> $(Join-Path $outDir 'ohos/arm64-v8a/libconcord_tsnet.so')"
            } else {
                if ($runningOnWindows) {
                    Write-Utf8NoBomFile -Path $ccWrapper -Content "@echo off`r`n`"$clangPath`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" %*`r`n"
                    Write-Utf8NoBomFile -Path $cxxWrapper -Content "@echo off`r`n`"$clangxxPath`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" %*`r`n"
                } else {
                    Write-Utf8NoBomFile -Path $ccWrapper -Content "#!/usr/bin/env sh`nexec `"$clangPath`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" `"`$@`"`n"
                    Write-Utf8NoBomFile -Path $cxxWrapper -Content "#!/usr/bin/env sh`nexec `"$clangxxPath`" --target=aarch64-linux-ohos --sysroot=`"$sysrootFwd`" `"`$@`"`n"
                    & chmod +x $ccWrapper $cxxWrapper
                    if ($LASTEXITCODE -ne 0) {
                        throw 'Failed to mark OHOS clang wrapper scripts executable.'
                    }
                }

                if (Test-Path -LiteralPath $ohosToolchainCmake) {
                    $ohosCmakeFwd = $ohosToolchainCmake.Replace('\', '/')
                    $cmakeContent = @(
                        'set(OHOS_ARCH "arm64-v8a")',
                        'set(OHOS_STL "c++_static")',
                        'set(BUILD_TESTING OFF CACHE BOOL "" FORCE)',
                        "include(`"$ohosCmakeFwd`")"
                    ) -join "`n"
                    Write-Utf8NoBomFile -Path $cmakeWrapper -Content "$cmakeContent`n"
                    Set-Item -Path "Env:CMAKE_TOOLCHAIN_FILE_$OhosTargetEnv" -Value $cmakeWrapper
                }

                Add-PathEntry -Entry $llvmBinDir
                if (Test-Path -LiteralPath $cmakeBinDir) {
                    Add-PathEntry -Entry $cmakeBinDir
                }
                if (Find-CommandPath "ninja$exeExt") {
                    Set-Item -Path "Env:CMAKE_GENERATOR_$OhosTargetEnv" -Value 'Ninja'
                }

                if (-not $env:LIBCLANG_PATH) {
                    $libclangName = if ($runningOnWindows) { 'libclang.dll' } else { 'libclang.so' }
                    $libclangCandidates = @($llvmBinDir, $llvmLibDir)
                    if ($runningOnWindows) {
                        $libclangCandidates += 'C:\Program Files\LLVM\bin'
                    }
                    foreach ($dir in $libclangCandidates) {
                        if ((Test-Path -LiteralPath (Join-Path $dir $libclangName)) -or (Test-Path -LiteralPath (Join-Path $dir 'libclang.dylib'))) {
                            $env:LIBCLANG_PATH = $dir
                            break
                        }
                    }
                }

                $env:CONCORD_PRODUCT_NAME = $productName
                $env:CONCORD_TSNET_REQUIRED = '1'
                $env:OHOS_NDK_HOME = $ndkPath
                $env:BORING_BSSL_RUST_CPPLIB = 'c++_static'
                $env:AWS_LC_SYS_NO_JITTER_ENTROPY = '1'
                Set-Item -Path "Env:CC_$OhosTargetEnv" -Value $ccWrapper
                Set-Item -Path "Env:CXX_$OhosTargetEnv" -Value $cxxWrapper
                Set-Item -Path "Env:AR_$OhosTargetEnv" -Value $arPath
                Set-Item -Path "Env:RANLIB_$OhosTargetEnv" -Value $ranlibPath
                Set-Item -Path "Env:CARGO_TARGET_${OhosTargetUpper}_LINKER" -Value $ccWrapper
                Set-Item -Path "Env:BINDGEN_EXTRA_CLANG_ARGS_$OhosTargetEnv" -Value "--sysroot=`"$sysrootFwd`" --target=aarch64-linux-ohos"
                Set-Item -Path "Env:CFLAGS_$OhosTargetEnv" -Value $cflags
                Set-Item -Path "Env:CXXFLAGS_$OhosTargetEnv" -Value $cxxflags

                $builtTsnetSo = $null
                Push-Location -LiteralPath (Join-Path $repoRoot 'concord')
                try {
                    $cargoLines = & cargo build --release --locked --target $OhosTarget -p concord-ohos --message-format=json-render-diagnostics
                    if ($LASTEXITCODE -ne 0) {
                        throw "cargo build concord-ohos failed with exit code $LASTEXITCODE."
                    }
                    foreach ($line in $cargoLines) {
                        if (-not $line -or -not $line.StartsWith('{')) { continue }
                        try {
                            $msg = $line | ConvertFrom-Json
                        } catch {
                            continue
                        }
                        if ($msg.reason -eq 'build-script-executed' -and $msg.package_id -like '*#concord-tsnet@*') {
                            foreach ($pair in $msg.env) {
                                if ($pair.Count -ge 2 -and $pair[0] -eq 'CONCORD_TSNET_LIBRARY' -and $pair[1]) {
                                    $builtTsnetSo = Join-Path $msg.out_dir $pair[1]
                                }
                            }
                        }
                    }
                } finally {
                    Pop-Location
                }

                $builtSo = Join-Path $repoRoot "concord/target/$OhosTarget/release/libconcord_ohos.so"
                if (-not (Test-Path -LiteralPath $builtSo)) {
                    throw "Expected HarmonyOS core library not found: $builtSo"
                }
                if (-not $builtTsnetSo -or -not (Test-Path -LiteralPath $builtTsnetSo)) {
                    throw "Expected HarmonyOS Tailscale library not found from concord-tsnet build output: $builtTsnetSo"
                }
                $stageDir = Join-Path $outDir 'ohos/arm64-v8a'
                New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
                $stagedSo = Join-Path $stageDir 'libconcord.so'
                Copy-Item -LiteralPath $builtSo -Destination $stagedSo -Force
                $soHash = (Get-FileHash -Algorithm SHA256 -Path $stagedSo).Hash.ToLowerInvariant()
                Write-Utf8NoBomFile -Path (Join-Path $stageDir 'libconcord.so.sha256') -Content "$soHash  libconcord.so`n"
                Write-Host "  staged: $stagedSo ($soHash)"

                $stagedTsnetSo = Join-Path $stageDir 'libconcord_tsnet.so'
                Copy-Item -LiteralPath $builtTsnetSo -Destination $stagedTsnetSo -Force
                $tsnetHash = (Get-FileHash -Algorithm SHA256 -Path $stagedTsnetSo).Hash.ToLowerInvariant()
                Write-Utf8NoBomFile -Path (Join-Path $stageDir 'libconcord_tsnet.so.sha256') -Content "$tsnetHash  libconcord_tsnet.so`n"
                Write-Host "  staged: $stagedTsnetSo ($tsnetHash)"

                $ohosEntryDir = Join-Path $repoRoot 'ohos/entry'
                if (Test-Path -LiteralPath $ohosEntryDir) {
                    $entryLibs = Join-Path $ohosEntryDir 'libs/arm64-v8a'
                    New-Item -ItemType Directory -Path $entryLibs -Force | Out-Null
                    Copy-Item -LiteralPath $stagedSo -Destination (Join-Path $entryLibs 'libconcord.so') -Force
                    Write-Host "  copied: $(Join-Path $entryLibs 'libconcord.so')"
                    Copy-Item -LiteralPath $stagedTsnetSo -Destination (Join-Path $entryLibs 'libconcord_tsnet.so') -Force
                    Write-Host "  copied: $(Join-Path $entryLibs 'libconcord_tsnet.so')"
                }
            }
        } elseif ($DryRun) {
            Write-Host "  [dry-run] (cd concord) cargo build --release --locked --target $OhosTarget -p concord-ohos"
        }
    }

    if ($CoreOnly) {
        Write-Host '==> Done (-CoreOnly).'
        exit 0
    }

    Write-Host "==> Stage 2: Flutter for HarmonyOS ($Target, $BuildMode)"
    $ohosDir = Join-Path $repoRoot 'ohos'
    if (-not (Test-Path -LiteralPath $ohosDir)) {
        $msg = 'ohos/ host scaffold is not present yet (M4 in FORK_ROADMAP.md is still planned). Run .\tool\build_ohos.ps1 -CoreOnly to build libconcord.so now.'
        if ($DryRun) {
            Write-Host "[NOTE] $msg"
        } else {
            Write-Host $msg -ForegroundColor Yellow
            exit 1
        }
    }

    $flutterBin = $FlutterOhosBin
    if (-not $flutterBin) { $flutterBin = $env:FLUTTER_OHOS_BIN }
    if (-not $flutterBin) { $flutterBin = Find-CommandPath 'flutter' }
    if (-not $flutterBin) {
        if ($DryRun) {
            Write-Warning '[dry-run] Flutter for HarmonyOS binary not found (pass -FlutterOhosBin or set FLUTTER_OHOS_BIN).'
            $flutterBin = 'flutter'
        } else {
            throw 'Flutter for HarmonyOS binary not found. Pass -FlutterOhosBin or set FLUTTER_OHOS_BIN.'
        }
    } elseif (-not $DryRun -or (Test-Path -LiteralPath $flutterBin) -or (Find-CommandPath $flutterBin)) {
        $flutterVerText = ((& $flutterBin --version 2>$null) | Out-String)
        if ($flutterVerText -and ($flutterVerText -notmatch 'ohos|3\.50')) {
            Write-Warning 'Flutter version output does not mention ohos/3.50; expected CPF-Flutter/flutter_flutter 3.50.0+ohos-0.0.1-pre.'
        }
    }

    $ndkPath = Resolve-OhosNdk -Explicit $OhosNdkHome
    if (-not $ndkPath -and -not $DryRun) {
        throw 'OHOS Native NDK not found. Pass -OhosNdkHome or set OHOS_NDK_HOME / OHOS_BASE_SDK_HOME / DEVECO_SDK_HOME.'
    }

    $stagedSo = Join-Path $outDir 'ohos/arm64-v8a/libconcord.so'
    $stagedTsnetSo = Join-Path $outDir 'ohos/arm64-v8a/libconcord_tsnet.so'
    $entryLibs = Join-Path $repoRoot 'ohos/entry/libs/arm64-v8a'
    if (-not $DryRun) {
        if (-not (Test-Path -LiteralPath $stagedSo)) {
            throw "Expected staged HarmonyOS core library not found: $stagedSo (run without -SkipCore first)."
        }
        if (-not (Test-Path -LiteralPath $stagedTsnetSo)) {
            throw "Expected staged HarmonyOS Tailscale library not found: $stagedTsnetSo (run without -SkipCore first)."
        }
        New-Item -ItemType Directory -Path $entryLibs -Force | Out-Null
        Copy-Item -LiteralPath $stagedSo -Destination (Join-Path $entryLibs 'libconcord.so') -Force
        Write-Host "  copied: $(Join-Path $entryLibs 'libconcord.so')"
        Copy-Item -LiteralPath $stagedTsnetSo -Destination (Join-Path $entryLibs 'libconcord_tsnet.so') -Force
        Write-Host "  copied: $(Join-Path $entryLibs 'libconcord_tsnet.so')"

        $buildProfilePath = Join-Path $ohosDir 'build-profile.json5'
        $buildProfileTemplate = Join-Path $ohosDir 'build-profile.template.json5'
        if (-not (Test-Path -LiteralPath $buildProfilePath) -and (Test-Path -LiteralPath $buildProfileTemplate)) {
            Copy-Item -LiteralPath $buildProfileTemplate -Destination $buildProfilePath -Force
            Write-Warning 'ohos/build-profile.json5 was missing; copied from template with empty signingConfigs.'
        }
    }

    if (-not $OverridesFile) {
        $generatedOverrides = Join-Path $repoRoot '.dart_tool/ohos_build_cache/pubspec_overrides.ohos.yaml'
        if ($DryRun) {
            Write-Host "  [dry-run] run tool/prepare_ohos.ps1 and use $generatedOverrides"
        } else {
            Write-Host '==> Preparing HarmonyOS package overrides and libnative.so'
            & (Join-Path $PSScriptRoot 'prepare_ohos.ps1') -OhosNdkHome $ndkPath
            $OverridesFile = $generatedOverrides
        }
    }

    if ($OverridesFile -and -not (Test-Path -LiteralPath $OverridesFile)) {
        throw "Overrides file not found: $OverridesFile"
    }

    $effectiveEnv = if ($Env) { $Env } elseif ($version.Tag -and $version.Tag -match '-pre\.') { 'pre' } else { 'stable' }
    $envDefines = [ordered]@{ APP_ENV = $effectiveEnv }
    if ($version.Tag) {
        $envDefines.RELEASE_TAG = $version.Tag
    }
    $envJson = $envDefines | ConvertTo-Json -Compress

    $hasSigningConfig = $false
    $buildProfilePath = Join-Path $ohosDir 'build-profile.json5'
    if (Test-Path -LiteralPath $buildProfilePath) {
        $bpText = Get-Content -LiteralPath $buildProfilePath -Raw
        if ($bpText -match '"signingConfigs"\s*:\s*\[(?!\s*\])') {
            $hasSigningConfig = $true
        }
    }
    if (-not $hasSigningConfig) {
        $signConfigPath = Join-Path $ohosDir '.sign/sign-config.json5'
        if (Test-Path -LiteralPath $signConfigPath) {
            $scText = Get-Content -LiteralPath $signConfigPath -Raw
            if ($scText -match '"signingConfigs"\s*:\s*\[(?!\s*\])') {
                $hasSigningConfig = $true
            }
        }
    }

    $buildArgs = @(
        'build',
        $Target,
        "--$BuildMode",
        '--target-platform', 'ohos-arm64',
        '--dart-define-from-file=env.json',
        '--build-name', $version.BuildName,
        '--build-number', $version.BuildNumber
    )
    if ($Target -eq 'hap' -and ($NoCodesign -or -not $hasSigningConfig)) {
        $buildArgs += '--no-codesign'
        if (-not $NoCodesign) {
            Write-Warning 'No HarmonyOS signingConfigs found; building with --no-codesign.'
        }
    }
    if ($VerboseBuild) {
        $buildArgs += '--verbose'
    }

    if ($DryRun) {
        Write-Host "  [dry-run] snapshot/restore pubspec.yaml, pubspec.lock, pubspec_overrides.yaml, env.json, .dart_tool/package_config.json"
        if ($OverridesFile) {
            Write-Host "  [dry-run] inject $OverridesFile -> pubspec_overrides.yaml"
        }
        Write-Host '  [dry-run] transiently set hooks.user_defines.{setup,native}.build_assets: false in pubspec.yaml'
        Write-Host "  [dry-run] write env.json: $envJson"
        if (-not $SkipPubGet) {
            Write-Host "  [dry-run] $flutterBin pub get"
        }
        Write-Host "  [dry-run] $flutterBin $($buildArgs -join ' ')"
        Write-Host "  [dry-run] collect .$Target -> $(Join-Path $outDir "FlClash-$($version.ReleaseVersion)-ohos-arm64.$Target") and FlClash-$($version.ReleaseVersion)-ohos-SHA256SUMS"
        exit 0
    }

    $pubspecPath = Join-Path $repoRoot 'pubspec.yaml'
    $pubspecLockPath = Join-Path $repoRoot 'pubspec.lock'
    $overridesPath = Join-Path $repoRoot 'pubspec_overrides.yaml'
    $envJsonPath = Join-Path $repoRoot 'env.json'
    $packageConfigPath = Join-Path $repoRoot '.dart_tool/package_config.json'
    $l10nPath = Join-Path $repoRoot 'lib/l10n/l10n.dart'

    $snapshots = @(
        (New-FileSnapshot $pubspecPath),
        (New-FileSnapshot $pubspecLockPath),
        (New-FileSnapshot $overridesPath),
        (New-FileSnapshot $envJsonPath),
        (New-FileSnapshot $packageConfigPath),
        (New-FileSnapshot $l10nPath)
    )

    try {
        if ($OverridesFile) {
            Copy-Item -LiteralPath $OverridesFile -Destination $overridesPath -Force
        }
        $pubspecText = [System.IO.File]::ReadAllText($pubspecPath, $utf8NoBom)
        $patchedText = Disable-BuildHooks -Text $pubspecText
        Write-Utf8NoBomFile -Path $pubspecPath -Content $patchedText
        Write-Utf8NoBomFile -Path $envJsonPath -Content "$envJson`n"

        if (-not $SkipPubGet) {
            Write-Host "==> Running $flutterBin pub get"
            & $flutterBin pub get
            if ($LASTEXITCODE -ne 0) {
                throw "flutter pub get failed with exit code $LASTEXITCODE."
            }
        }

        Write-Host "==> $flutterBin $($buildArgs -join ' ')"
        & $flutterBin @buildArgs
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build $Target failed with exit code $LASTEXITCODE."
        }

        $artifactSearchDir = if ($Target -eq 'hap') {
            Join-Path $repoRoot 'ohos/entry/build/default/outputs/default'
        } else {
            Join-Path $repoRoot 'ohos/build/outputs/default'
        }
        if (-not (Test-Path -LiteralPath $artifactSearchDir)) {
            throw "Build output directory not found: $artifactSearchDir"
        }
        $candidates = @(Get-ChildItem -LiteralPath $artifactSearchDir -File -Filter "*.$Target")
        if ($candidates.Count -eq 0) {
            throw "No .$Target artifact found in $artifactSearchDir"
        }
        $signed = @($candidates | Where-Object { $_.Name -match 'signed' -and $_.Name -notmatch 'unsigned' })
        $picked = if ($signed.Count -gt 0) {
            $signed | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        } else {
            $candidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        }

        $suffix = if ($picked.Name -match 'unsigned') { '-unsigned' } else { '' }
        $destName = "FlClash-$($version.ReleaseVersion)-ohos-arm64$suffix.$Target"
        New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        $destPath = Join-Path $outDir $destName
        Copy-Item -LiteralPath $picked.FullName -Destination $destPath -Force
        $artifactHash = (Get-FileHash -Algorithm SHA256 -Path $destPath).Hash.ToLowerInvariant()
        $sumsPath = Join-Path $outDir "FlClash-$($version.ReleaseVersion)-ohos-SHA256SUMS"
        Write-Utf8NoBomFile -Path $sumsPath -Content "$artifactHash  $destName`n"
        Write-Host "==> HarmonyOS artifact: $destPath"
        Write-Host "    sha256: $artifactHash"
    } finally {
        foreach ($snap in $snapshots) {
            Restore-FileSnapshot -Snapshot $snap
        }
    }
} finally {
    Pop-Location
    foreach ($name in $savedEnv.Keys) {
        Restore-EnvVar -Name $name -Value $savedEnv[$name]
    }
}
