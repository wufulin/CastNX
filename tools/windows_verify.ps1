<#
.SYNOPSIS
    One-command CastNX Phase W0/W1 verification script for Windows 11 x64 (RTX 4060).
.DESCRIPTION
    1. Enforces Decision D-008 (rejects Windows on Arm cleanly).
    2. Runs repository hygiene & engine patch queue gates (`ci_check.py`, `engine.py check`).
    3. Captures host GPU / Vulkan 1.3 / toolchain profile into `w0-results/host-profile.json`.
    4. Runs the full cross-platform Rust unit test suite (`castnx-core` + `castnx-core-cli`).
    5. Builds the native Tauri 2 Windows launcher binary (`windows\target\debug\castnx-win.exe`).
#>
$ErrorActionPreference = "Stop"

Write-Host "=== CastNX Windows 11 x64 (Phase W0/W1) Verification ===" -ForegroundColor Cyan

$arch = $env:PROCESSOR_ARCHITECTURE
if ($arch -eq "ARM64") {
    Write-Error "Detected Windows on Arm ($arch). Per CastNX Decision D-008, only Windows 11 x64 (AMD64) is supported."
    exit 2
}
Write-Host "[OK] Host architecture: $arch" -ForegroundColor Green

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    Write-Host "`n[1/5] Running repository hygiene & token parity gate..." -ForegroundColor Yellow
    python -B tools\ci_check.py

    Write-Host "`n[2/5] Checking droidplay-core patch queue..." -ForegroundColor Yellow
    python -B tools\engine.py check

    Write-Host "`n[3/5] Capturing RTX 4060 / Vulkan 1.3 host profile..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path "w0-results" | Out-Null
    python -B tools\w0_benchmark.py profile --out "w0-results\host-profile.json"

    Write-Host "`n[4/5] Running Rust cross-platform core tests..." -ForegroundColor Yellow
    cargo test --manifest-path windows\Cargo.toml -p castnx-core -p castnx-core-cli

    Write-Host "`n[5/5] Building CastNX Tauri 2 Windows launcher (castnx-win.exe)..." -ForegroundColor Yellow
    cargo build --manifest-path windows\Cargo.toml -p castnx-win

    $exe = Join-Path $repoRoot "windows\target\debug\castnx-win.exe"
    Write-Host "`n=== ALL WINDOWS W1 VERIFICATION GATES PASSED ===" -ForegroundColor Green
    Write-Host "Launch desktop UI:  $exe"
    Write-Host "Run W0 benchmarks:  See docs\06-windows-w1-design.md Section 5"
} finally {
    Pop-Location
}
