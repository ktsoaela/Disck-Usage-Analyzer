# scripts/build_installer.ps1
# Build the native Rust release binary and package it as a Windows NSIS Setup .exe.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build_installer.ps1

param(
    [switch]$SkipCargoBuild
)

$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path "$PSScriptRoot\.."

# Read version from Cargo.toml
$CargoToml = Get-Content (Join-Path $RepoRoot "Cargo.toml") -Raw
if ($CargoToml -match '(?m)^version\s*=\s*"([^"]+)"') {
    $Version = $Matches[1]
} else {
    $Version = "0.1.0"
}

Push-Location $RepoRoot
try {
    if (-not $SkipCargoBuild) {
        Write-Host "Building disk-usage-analyzer.exe (release)..."
        cargo build --release --bin disk-usage-analyzer
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }

    $BinPath = Join-Path $RepoRoot "target\release\disk-usage-analyzer.exe"
    if (-not (Test-Path $BinPath)) {
        Write-Error "Expected binary not found at $BinPath"
    }

    # Locate makensis.exe (PATH, standard NSIS install, or electron-builder NSIS cache)
    $Makensis = (Get-Command makensis -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    if (-not $Makensis) {
        $Candidates = @(
            "C:\Program Files (x86)\NSIS\makensis.exe",
            "C:\Program Files\NSIS\makensis.exe"
        )
        foreach ($c in $Candidates) {
            if (Test-Path $c) { $Makensis = $c; break }
        }
    }
    if (-not $Makensis) {
        $Cached = Get-ChildItem "$env:LOCALAPPDATA\electron-builder\Cache\nsis" -Recurse -Filter "makensis.exe" -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\Bin\\' } |
            Select-Object -First 1 -ExpandProperty FullName
        if ($Cached) { $Makensis = $Cached }
    }
    if (-not $Makensis) {
        Write-Error "makensis.exe not found. Install NSIS (https://nsis.sourceforge.io/) or add makensis to PATH."
    }

    $ReleaseDir = Join-Path $RepoRoot "release"
    New-Item -ItemType Directory -Force -Path $ReleaseDir | Out-Null

    $NsiArgs = @("/DAPP_VERSION=$Version")
    $IconPath = Join-Path $RepoRoot "web\electron\icon.ico"
    if (Test-Path $IconPath) {
        $NsiArgs += "/DAPP_ICON=$IconPath"
    }
    $NsiArgs += (Join-Path $RepoRoot "installer\DiskUsageAnalyzer.nsi")

    Write-Host "Compiling NSIS installer with: $Makensis"
    & $Makensis @NsiArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $OutExe = Join-Path $ReleaseDir "DiskUsageAnalyzer-Setup-$Version.exe"
    if (-not (Test-Path $OutExe)) {
        Write-Error "Expected installer not found at $OutExe"
    }
    $SizeMb = [math]::Round((Get-Item $OutExe).Length / 1MB, 2)
    Write-Host ""
    Write-Host "Done. Windows Installer: $OutExe ($SizeMb MB)"
} finally {
    Pop-Location
}
