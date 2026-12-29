#requires -Version 7.0
# Local quality gate for hybrid-browser (Windows / PowerShell 7+).
# Usage: pwsh scripts/check.ps1            (fmt + clippy + workspace tests)
#        pwsh scripts/check.ps1 -Quick     (fmt + clippy + workspace check, no tests)
param(
    [switch]$Quick
)

$ErrorActionPreference = "Stop"

function Invoke-Step {
    param([string]$Name, [scriptblock]$Command)
    Write-Host "==> $Name" -ForegroundColor Cyan
    & $Command
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED: $Name (exit $LASTEXITCODE)" -ForegroundColor Red
        exit $LASTEXITCODE
    }
}

Invoke-Step "cargo fmt --check" { cargo fmt --all --check }
Invoke-Step "cargo clippy" { cargo clippy --workspace --all-targets -- -D warnings }

if ($Quick) {
    Invoke-Step "cargo check" { cargo check --workspace --all-targets }
} else {
    Invoke-Step "cargo test" { cargo test --workspace }
}

Write-Host "OK" -ForegroundColor Green
