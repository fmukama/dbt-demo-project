# Loads .env into the current PowerShell session.
# Usage:  . .\load-env.ps1     (note the leading dot — it must be dot-sourced)

$envFile = Join-Path $PSScriptRoot ".env"

if (-not (Test-Path $envFile)) {
    Write-Host "No .env found at $envFile" -ForegroundColor Red
    return
}

Get-Content $envFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -eq "" -or $line.StartsWith("#")) { return }

    $idx = $line.IndexOf("=")
    if ($idx -lt 1) { return }

    $key = $line.Substring(0, $idx).Trim()
    $val = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")

    Set-Item -Path "Env:$key" -Value $val
    Write-Host "  loaded $key"
}

Write-Host "Environment loaded from .env" -ForegroundColor Green
