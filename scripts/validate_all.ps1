# Validate frontend (Flutter) and backend (Spring Boot) from repository root
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== 1. Frontend Validation (frontend/) ===" -ForegroundColor Cyan
if (Get-Command flutter -ErrorAction SilentlyContinue) {
    Push-Location (Join-Path $root "frontend")
    flutter pub get
    dart analyze --fatal-warnings
    flutter test
    Pop-Location
} else {
    Write-Warning "Flutter SDK not found on PATH; skipping frontend analyze/test."
}

Write-Host "`n=== 2. Backend Validation (backend/) ===" -ForegroundColor Cyan
$mvnCmd = Get-Command mvn -ErrorAction SilentlyContinue
if (-not $mvnCmd) {
    $fallbackMvn = "C:\Program Files\Apache\apache-maven-3.9.12-bin\apache-maven-3.9.12\bin\mvn.cmd"
    if (Test-Path $fallbackMvn) { $mvnCmd = $fallbackMvn }
} else {
    $mvnCmd = $mvnCmd.Source
}

if ($mvnCmd) {
    Push-Location (Join-Path $root "backend")
    & $mvnCmd test
    Pop-Location
} else {
    Write-Warning "Maven (mvn) not found; skipping backend compile/test."
}
