# Global Urbanization & Mobility Intelligence Pipeline

Production-grade Bruin pipeline that models 126 years of urbanization, density, land expansion, and mobility pressure across 217 countries and areas. The project uses Bruin CLI for orchestration, PostgreSQL for storage, Grafana for visualization, and GitHub Actions for CI/CD.

Bruin runtime note: Bruin CLI expects `pipeline.yml` as the executable pipeline definition and `.bruin.yml` for environment connections. The project keeps those runtime filenames so the repository is runnable without workarounds.

## Architecture

```mermaid
flowchart LR
    WB[World Bank API CSV downloads]
    UN[UN WUP 2025 XLSX]
    OWID[Our World in Data CSV feeds]
    GEN[scripts/generate_seeds.py]
    SEEDS[seeds/raw/*.csv]
    RAW[raw schema seed assets]
    STG[staging schema SQL models]
    INT[intermediate schema SQL models]
    MARTS[marts schema analytical outputs]
    GRAFANA[Grafana dashboards]
    CI[GitHub Actions]

    WB --> GEN
    UN --> GEN
    OWID --> GEN
    GEN --> SEEDS
    SEEDS --> RAW
    RAW --> STG
    STG --> INT
    INT --> MARTS
    MARTS --> GRAFANA
    CI --> RAW
    CI --> STG
    CI --> INT
    CI --> MARTS
```

## Project Overview

- Coverage: `217` countries and areas
- Primary analytical grain: `country-year`
- Main mart row count: `27,559` rows each for `urban_growth_trends`, `transport_efficiency`, `mobility_vs_population`, and `urban_sprawl_index`
- Megacity mart row count: `3,810`
- Quality status: `200` Bruin quality checks passed on the latest verified full-refresh run

### Sources

| Source | Metrics Used | Access Pattern |
| --- | --- | --- |
| World Bank | Urban population, total population, population density, rail lines | `downloadformat=csv` API snapshots |
| United Nations WUP 2025 | Urbanization rate (`Cities and Towns`) | XLSX download |
| Our World in Data | Registered vehicles, rail passenger-km, road passenger-km, urban land area | Grapher CSV snapshots |

### Layer Design

- `assets/raw`: seed assets that load the reproducible CSV snapshot into PostgreSQL.
- `assets/staging`: standardized source models and the 1900-2026 country-year spine.
- `assets/intermediate`: resolved full panel with backcast/forecast logic plus derived mobility metrics.
- `assets/marts`: five final analytical marts:
  - `marts.urban_growth_trends`
  - `marts.transport_efficiency`
  - `marts.mobility_vs_population`
  - `marts.megacity_expansion`
  - `marts.urban_sprawl_index`
- `assets/dashboards`: Bruin dashboard assets for lineage from marts into Grafana.

### Custom Metrics Implemented

- `urban_efficiency_score = (public_transport_usage + density_component) / congestion_proxy`
- `mobility_stress_index = population_growth_rate_pct / transport_growth_rate_pct`
- `urban_sprawl_index = urban_land_growth_rate_pct / population_growth_rate_pct`

`density_component` is log-normalized density and `congestion_proxy` is derived from vehicle ownership plus urban land consumed per urban resident so the final score remains comparable across countries.

## Key Insights From the Verified Run

- Highest 2026 transport efficiency scores: `India`, `Cuba`, `Egypt, Arab Rep.`, `Lao PDR`, `Nepal`
- Highest 2026 mobility stress: `Israel`, `Seychelles`, `Chad`, `Somalia, Fed. Rep.`, `Niger`
- Highest 2026 urban sprawl scores: `San Marino`, `Thailand`, `Isle of Man`, `Uruguay`, `Palau`
- Countries at megacity scale in 2026: `79`

These are model outputs, not raw-source facts. Historical pre-1960 and late-horizon 2025-2026 values are explicitly backcast or forecast where source coverage is incomplete.

## Running Locally

### Quick start (1-2 minutes)

1. Open PowerShell in the repo root (`urban-pipeline`).
2. Initialize and seed the pipeline:

```powershell
pwsh scripts/setup_local.ps1
```

3. Run the full pipeline end-to-end:

```powershell
pwsh scripts/run_pipeline.ps1
```

4. Open Grafana and inspect dashboards:

```text
http://localhost:3000
Username: admin
Password: admin
```

### Docker (no local Python install required)

1. From repo root, start the full stack in detached mode:

```powershell
docker compose up -d
```

2. Run pipeline steps inside the `bruini` container (or the container name from `docker compose ps`):

```powershell
docker compose exec bruin pwsh scripts/setup_local.ps1

docker compose exec bruin pwsh scripts/run_pipeline.ps1
```

3. View dashboards in your browser:

```text
http://localhost:3000
Username: admin
Password: admin
```

4. Stop the stack when done:

```powershell
docker compose down
```

### 1. Prepare the environment

```powershell
pwsh scripts/setup_local.ps1
```

This installs Python dependencies, copies `.bruin.yml.example` to `.bruin.yml` if needed, and regenerates the reproducible seed snapshot.

### 2. Run the full pipeline

```powershell
pwsh scripts/run_pipeline.ps1
```

What it does:

- starts PostgreSQL and Grafana with Docker Compose
- validates the Bruin project
- runs a full-refresh for `1900-01-01` through `2026-12-31`
- validates lineage for the final marts

### 3. Open Grafana

- URL: `http://localhost:3000`
- Username: `admin`
- Password: `admin`

Provisioned dashboards:

- `Global Urbanization Map`
- `Population vs Transport Trends`
- `Transport Efficiency Rankings`
- `Megacity Growth Over Time`
- `Mobility Stress Heatmap`

Each dashboard includes time filtering plus region and country drill-down variables.

## Public Dashboard Sharing

To publish the Grafana dashboards on a temporary public URL:

```powershell
pwsh scripts/start_public_dashboard.ps1
```

This recreates Grafana in anonymous `Viewer` mode, disables the login form, and starts a Cloudflare quick tunnel that prints a public `trycloudflare.com` URL.

To stop public sharing and return Grafana to the normal local-only login setup:

```powershell
pwsh scripts/stop_public_dashboard.ps1
```

Notes:

- The generated public URL is temporary and can change every time public mode starts.
- For a permanent custom domain, replace the quick tunnel with a named Cloudflare Tunnel later.

## CI/CD

GitHub Actions lives at `.github/workflows/ci.yml` and runs on every push, plus a monthly schedule.

The workflow:

- installs Python dependencies
- installs Bruin CLI from the official installer
- regenerates the seed snapshot
- runs `bruin validate .`
- runs a full-refresh pipeline in PostgreSQL
- validates lineage for marts and dashboard assets

## AI Enhancement

Bruin AI is wired into the repository through `scripts/run_ai_enhance.ps1`.

Validated example used in this project:

```powershell
bruin ai enhance --codex --output json assets/marts/transport_efficiency.sql
```

That command successfully enriched the `marts.transport_efficiency` asset metadata, and the project was revalidated and rerun afterward with all checks still passing.

## Repository Layout

```text
urban-pipeline/
├── assets/
│   ├── raw/
│   ├── staging/
│   ├── intermediate/
│   ├── marts/
│   └── dashboards/
├── models/
├── checks/
├── seeds/
├── scripts/
├── dashboards/
├── .github/workflows/
├── pipeline.yml
├── .bruin.yml.example
├── docker-compose.yml
└── README.md
```

## Notes

- `models/` mirrors the conceptual layering from the brief, while executable Bruin assets live under `assets/` because that is Bruin's runtime convention.
- The dashboard JSON is versioned and provisioned from files, not stored only in Grafana UI state.
- The project is idempotent: repeated runs replace seed tables deterministically and incremental SQL assets refresh by `year`.
>>>>>>> 475b92d (docs: add step-by-step local and Docker run instructions and cleanup)
