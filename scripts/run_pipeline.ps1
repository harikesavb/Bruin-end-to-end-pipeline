param(
  [switch]$SkipDocker,
  [switch]$Incremental
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Test-Path ".bruin.yml")) {
  Copy-Item ".bruin.yml.example" ".bruin.yml"
}

if (-not $SkipDocker) {
  docker compose up -d postgres grafana

  $postgresHealthy = $false
  for ($i = 0; $i -lt 30; $i++) {
    $status = docker inspect -f "{{.State.Health.Status}}" urban-pipeline-postgres 2>$null
    if ($status -eq "healthy") {
      $postgresHealthy = $true
      break
    }
    Start-Sleep -Seconds 2
  }

  if (-not $postgresHealthy) {
    throw "Postgres container did not become healthy in time."
  }
}

bruin validate .

$runArgs = @(
  ".",
  "--start-date", "1900-01-01",
  "--end-date", "2026-12-31",
  "--workers", "8",
  "--force"
)

if (-not $Incremental) {
  $runArgs += "--full-refresh"
}

bruin run @runArgs
bruin lineage assets/marts/urban_growth_trends.sql --full
bruin lineage assets/marts/transport_efficiency.sql --full
bruin lineage assets/marts/mobility_vs_population.sql --full
bruin lineage assets/marts/megacity_expansion.sql --full
bruin lineage assets/marts/urban_sprawl_index.sql --full
