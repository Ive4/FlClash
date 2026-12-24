[CmdletBinding()]
param(
    [ValidateSet('', 'dev', 'pre', 'stable')]
    [string]$Env = '',

    [string[]]$Targets = @('exe', 'zip'),

    [ValidateSet('', 'amd64', 'arm64')]
    [string]$Arch = '',

    [string]$Tag = '',

    [string]$Out = 'dist',

    [string]$InnoSetupPath = '',

    [string]$MinGwBin = '',

    [string]$LlvmBin = '',

    [switch]$SkipSubmodules,

    [switch]$SkipPubGet,

    [switch]$ClearProxy,

    [switch]$DryRun,

    [switch]$VerboseBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$CaBundleUrl = 'https://curl.se/ca/cacert-2026-09-25.pem'
$CaBundleSha256 = 'a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505'
$DefaultInnoDir = 'C:\Program Files (x86)\Inno Setup 6'
$DefaultLlvmBin = 'C:\Program Files\LLVM\bin'
$DefaultNasmDir = 'C:\Program Files\NASM'

function Add-PathEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Entry,
        [switch]$Append
    )
    $trimmed = $Entry.TrimEnd('\', '/')
    if (-not $trimmed) { return }
    $parts = @()
    if ($env:PATH) {
        $parts = $env:PATH.Split(';') | Where-Object { $_ -and $_.TrimEnd('\', '/') -ine $trimmed }
    }
    if ($Append) {
        $env:PATH = (@($parts) + $trimmed) -join ';'
    } else {
        $env:PATH = (@($trimmed) + @($parts)) -join ';'
    }
}

function Get-PathIndex {
    param([Parameter(Mandatory = $true)][string]$Needle)
    if (-not $env:PATH) { return -1 }
    $target = $Needle.TrimEnd('\', '/')
    $parts = $env:PATH.Split(';')
    for ($i = 0; $i -lt $parts.Count; $i++) {
        if ($parts[$i].TrimEnd('\', '/') -ieq $target) { return $i }
    }
    return -1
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

$normalizedTargets = New-Object System.Collections.Generic.List[string]
foreach ($item in $Targets) {
    foreach ($part in ($item -split ',')) {
        $value = $part.Trim().ToLowerInvariant()
        if (-not $value) { continue }
        if ($value -ne 'exe' -and $value -ne 'zip') {
            throw "Unsupported Windows target '$value'. Allowed: exe, zip."
        }
        if (-not $normalizedTargets.Contains($value)) {
            $normalizedTargets.Add($value)
        }
    }
}
if ($normalizedTargets.Count -eq 0) {
    throw 'At least one target (exe or zip) is required.'
}

$resolvedArch = $Arch
if (-not $resolvedArch) {
    $procArch = if ($env:PROCESSOR_ARCHITECTURE) { $env:PROCESSOR_ARCHITECTURE.ToUpperInvariant() } else { 'AMD64' }
    $resolvedArch = if ($procArch -eq 'ARM64') { 'arm64' } else { 'amd64' }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$savedEnv = @{
    PATH              = $env:PATH
    INNO_SETUP_PATH   = $env:INNO_SETUP_PATH
    LIBCLANG_PATH     = $env:LIBCLANG_PATH
    CARGO_INCREMENTAL = $env:CARGO_INCREMENTAL
    all_proxy         = $env:all_proxy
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
    $effectiveLlvm = ''
    if ($LlvmBin) {
        $effectiveLlvm = $LlvmBin
    } elseif (-not $env:LIBCLANG_PATH -and (Test-Path -LiteralPath $DefaultLlvmBin)) {
        $effectiveLlvm = $DefaultLlvmBin
    }
    if ($effectiveLlvm) {
        if (Test-Path -LiteralPath $effectiveLlvm) {
            $env:LIBCLANG_PATH = $effectiveLlvm
            Add-PathEntry -Entry $effectiveLlvm
        } else {
            Add-Issue "LLVM bin directory not found: $effectiveLlvm"
        }
    }

    if ($MinGwBin) {
        if (Test-Path -LiteralPath $MinGwBin) {
            # On arm64, llvm-mingw must follow LLVM's bin so bindgen picks LLVM headers.
            if ($resolvedArch -eq 'arm64') {
                Add-PathEntry -Entry $MinGwBin -Append
            } else {
                Add-PathEntry -Entry $MinGwBin
            }
        } else {
            Add-Issue "MinGW bin directory not found: $MinGwBin"
        }
    }

    if ($resolvedArch -eq 'amd64' -and -not (Find-CommandPath 'nasm.exe')) {
        if (Test-Path -LiteralPath (Join-Path $DefaultNasmDir 'nasm.exe')) {
            Add-PathEntry -Entry $DefaultNasmDir
        }
    }

    if ($InnoSetupPath) {
        $env:INNO_SETUP_PATH = $InnoSetupPath
    }

    $env:CARGO_INCREMENTAL = '0'
    if ($ClearProxy) {
        Remove-Item -Path Env:all_proxy -ErrorAction SilentlyContinue
        Remove-Item -Path Env:ALL_PROXY -ErrorAction SilentlyContinue
    }

    $concordManifest = Join-Path $repoRoot 'concord\Cargo.toml'
    $prismManifest = Join-Path $repoRoot 'plugins\prism_ui\pubspec.yaml'
    if (-not (Test-Path -LiteralPath $concordManifest) -or -not (Test-Path -LiteralPath $prismManifest)) {
        if ($SkipSubmodules) {
            Add-Issue 'Required submodules (concord, plugins/prism_ui) are missing.'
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

    foreach ($tool in @('flutter', 'dart', 'cargo', 'rustup', 'go')) {
        if (-not (Find-CommandPath $tool)) {
            Add-Issue "Required tool not found on PATH: $tool"
        }
    }

    $rustToolchainFile = Join-Path $repoRoot 'concord\rust-toolchain.toml'
    if ((Test-Path -LiteralPath $rustToolchainFile) -and (Find-CommandPath 'rustup')) {
        $rustContent = Get-Content -LiteralPath $rustToolchainFile -Raw
        $channelMatch = [regex]::Match($rustContent, '(?m)^\s*channel\s*=\s*"([^"]+)"')
        if ($channelMatch.Success) {
            $rustChannel = $channelMatch.Groups[1].Value
            $rustTarget = if ($resolvedArch -eq 'arm64') { 'aarch64-pc-windows-msvc' } else { 'x86_64-pc-windows-msvc' }
            $installedToolchains = @(& rustup toolchain list 2>$null)
            if ($LASTEXITCODE -ne 0 -or -not ($installedToolchains | Where-Object { $_ -like "$rustChannel*" })) {
                Add-Issue "Pinned Rust toolchain '$rustChannel' is not installed. Run: rustup toolchain install $rustChannel"
            } else {
                $installedTargets = @(& rustup target list --installed --toolchain $rustChannel 2>$null)
                if ($LASTEXITCODE -ne 0 -or -not ($installedTargets -contains $rustTarget)) {
                    Add-Issue "Rust target '$rustTarget' is missing for toolchain '$rustChannel'. Run: rustup target add $rustTarget --toolchain $rustChannel"
                }
            }
        }
    }

    $goModFile = Join-Path $repoRoot 'concord\crates\tsnet\go\go.mod'
    if ((Test-Path -LiteralPath $goModFile) -and (Find-CommandPath 'go')) {
        $goModContent = Get-Content -LiteralPath $goModFile -Raw
        $goMatch = [regex]::Match($goModContent, '(?m)^\s*toolchain\s+(go\S+)')
        if ($goMatch.Success) {
            $expectedGo = $goMatch.Groups[1].Value
            $actualGo = ((& go env GOVERSION 2>$null) | Out-String).Trim()
            if ($LASTEXITCODE -ne 0 -or $actualGo -ne $expectedGo) {
                Add-Issue "Go version mismatch: concord/crates/tsnet/go/go.mod requires '$expectedGo', found '$actualGo'."
            }
        }
    }

    $cgoCompiler = if ($resolvedArch -eq 'arm64') { 'aarch64-w64-mingw32-clang.exe' } else { 'gcc.exe' }
    $cgoCompilerPath = Find-CommandPath $cgoCompiler
    if (-not $cgoCompilerPath) {
        Add-Issue "cgo C compiler not found on PATH: $cgoCompiler (pass -MinGwBin <dir> if installed outside PATH)."
    } elseif ($resolvedArch -eq 'arm64' -and $env:LIBCLANG_PATH) {
        $llvmIdx = Get-PathIndex $env:LIBCLANG_PATH
        $mingwIdx = Get-PathIndex (Split-Path -Parent $cgoCompilerPath)
        if ($llvmIdx -ge 0 -and $mingwIdx -ge 0 -and $mingwIdx -lt $llvmIdx) {
            Write-Warning "llvm-mingw appears before '$env:LIBCLANG_PATH' on PATH; bindgen may pick the wrong headers."
        }
    }

    if ($resolvedArch -eq 'amd64' -and -not (Find-CommandPath 'nasm.exe')) {
        Add-Issue 'NASM (nasm.exe) not found on PATH; required for BoringSSL x86_64 assembly.'
    }

    if ($normalizedTargets.Contains('exe')) {
        $innoCandidates = @()
        if ($env:INNO_SETUP_PATH) {
            $innoCandidates += (Join-Path $env:INNO_SETUP_PATH 'ISCC.exe')
        }
        $innoCandidates += (Join-Path $DefaultInnoDir 'ISCC.exe')
        $isccFound = $null
        foreach ($candidate in $innoCandidates) {
            if (Test-Path -LiteralPath $candidate) {
                $isccFound = $candidate
                break
            }
        }
        if (-not $isccFound) {
            $isccFound = Find-CommandPath 'iscc'
        }
        if (-not $isccFound) {
            Add-Issue 'Inno Setup compiler (ISCC.exe) not found. Set -InnoSetupPath, INNO_SETUP_PATH, or install Inno Setup 6.'
        }
    }

    $longPaths = ((& git config --get core.longpaths 2>$null) | Out-String).Trim()
    if ($longPaths -ne 'true') {
        Write-Warning "git core.longpaths is not enabled ('$longPaths'). Recommended: git config --global core.longpaths true"
    }

    $caBundlePath = Join-Path $repoRoot 'concord\assets\ca-certificates.crt'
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

    if ($issues.Count -gt 0) {
        Write-Host 'Windows packaging preflight failed:' -ForegroundColor Red
        foreach ($issue in $issues) {
            Write-Host "  - $issue" -ForegroundColor Red
        }
        exit 1
    }

    if (-not $SkipPubGet -and -not $DryRun) {
        Write-Host '==> Running flutter pub get'
        & flutter pub get
        if ($LASTEXITCODE -ne 0) {
            throw "flutter pub get failed with exit code $LASTEXITCODE."
        }
    }

    # Invoke with `dart`, not `dart run`, to avoid running build hooks for the host first.
    $effectiveEnv = $Env
    if (-not $effectiveEnv) {
        $tagHint = $Tag
        if (-not $tagHint) {
            $headTags = @(& git tag --points-at HEAD --list 'v*' --sort=-v:refname 2>$null)
            if ($LASTEXITCODE -eq 0 -and $headTags.Count -gt 0 -and $headTags[0]) {
                $firstTag = "$($headTags[0])".Trim()
                if ($firstTag) {
                    $tagHint = $firstTag
                }
            }
        }
        $effectiveEnv = if ($tagHint -and $tagHint -match '-pre\.') { 'pre' } else { 'stable' }
    }

    $packageArgs = @(
        'tool/package.dart',
        'windows',
        '--env', $effectiveEnv,
        '--targets', ($normalizedTargets -join ','),
        '--out', $Out
    )
    if ($Arch) {
        $packageArgs += @('--arch', $resolvedArch)
    }
    if ($Tag) {
        $packageArgs += @('--tag', $Tag)
    }
    if ($DryRun) {
        $packageArgs += '--dry-run'
    }
    if ($VerboseBuild) {
        $packageArgs += '-v'
    }

    Write-Host ("==> dart " + ($packageArgs -join ' '))
    & dart @packageArgs
    if ($LASTEXITCODE -ne 0) {
        throw "dart tool/package.dart failed with exit code $LASTEXITCODE."
    }

    if (-not $DryRun) {
        $resolvedOut = if ([System.IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path $repoRoot $Out }
        Write-Host "==> Windows artifacts in $resolvedOut"
        if (Test-Path -LiteralPath $resolvedOut) {
            Get-ChildItem -LiteralPath $resolvedOut -File | Sort-Object Name | ForEach-Object {
                Write-Host ("  {0} ({1:N0} bytes)" -f $_.Name, $_.Length)
            }
        }
    }
} finally {
    Pop-Location
    foreach ($key in $savedEnv.Keys) {
        Restore-EnvVar -Name $key -Value $savedEnv[$key]
    }
}
