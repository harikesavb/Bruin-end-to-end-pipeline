param(
    [int]$TimeoutSeconds = 180
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$composeFiles = @(
    "-f", (Join-Path $projectRoot "docker-compose.yml"),
    "-f", (Join-Path $projectRoot "docker-compose.public.yml")
)

function New-RandomPassword {
    $prefix = [guid]::NewGuid().ToString("N")
    $suffix = [guid]::NewGuid().ToString("N").Substring(0, 12)
    return "$prefix$suffix"
}

$env:GRAFANA_PUBLIC_ADMIN_PASSWORD = New-RandomPassword

try {
    & docker rm -f urban-pipeline-cloudflared 2>$null | Out-Null
} catch {
    # Ignore if the container does not exist yet.
}

& docker compose @composeFiles up -d --force-recreate grafana cloudflared

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$publicUrl = $null

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 5
    $logs = (& cmd /c "docker logs urban-pipeline-cloudflared 2>&1") -join [Environment]::NewLine
    $match = [regex]::Match($logs, 'https://[a-z0-9-]+\.trycloudflare\.com')
    if ($match.Success) {
        $publicUrl = $match.Value
        break
    }
}

if (-not $publicUrl) {
    throw "Could not find a public tunnel URL in cloudflared logs within $TimeoutSeconds seconds."
}

Write-Host ""
Write-Host "Public dashboard URL:"
Write-Host $publicUrl
Write-Host ""
Write-Host "Public mode is anonymous, read-only, and the login form is disabled."
Write-Host "To stop public sharing, run:"
Write-Host "powershell -ExecutionPolicy Bypass -File `"$projectRoot\scripts\stop_public_dashboard.ps1`""
