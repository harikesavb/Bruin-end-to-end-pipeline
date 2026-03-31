param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$publicComposeFiles = @(
    "-f", (Join-Path $projectRoot "docker-compose.yml"),
    "-f", (Join-Path $projectRoot "docker-compose.public.yml")
)
$baseComposeFiles = @(
    "-f", (Join-Path $projectRoot "docker-compose.yml")
)

& docker compose @publicComposeFiles rm -fsv cloudflared
& docker compose @baseComposeFiles up -d --force-recreate grafana

Write-Host ""
Write-Host "Public sharing stopped."
Write-Host "Grafana is back to the default local-only login configuration."
