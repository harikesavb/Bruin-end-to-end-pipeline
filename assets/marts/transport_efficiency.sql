/* @bruin

name: marts.transport_efficiency
type: pg.sql
description: |
  Final mart exposing transport capacity, efficiency scoring, and comparative ranking by country.
  This asset materializes a country-year benchmarking table from `intermediate.urban_dynamics`, which itself combines World Bank population and rail infrastructure series, UN urbanization rates, and Our World in Data mobility and urban land datasets.
  It is primarily consumed by the `dashboards.transport_efficiency_rankings` Grafana dashboard and is designed for comparing countries globally and within region cohorts while still exposing the score components that explain each rank.
  The mart is not a pure copy of observed source data. Upstream logic extends the panel across 1900-2026 with explicit backcast, forecast, and anchor-based fill rules, which is especially important because transport coverage is sparse: road passenger-kilometers currently cover 46 countries from 1970-2022, rail passenger-kilometers cover 107 countries from 1995-2021, and the registered-vehicles series is effectively a single anchor observation for 161 countries between 2007 and 2017.
  `public_transport_usage`, `density_component`, `congestion_proxy`, `transport_capacity_index`, and `transport_per_capita` are all derived components, while `urban_efficiency_score` is a composite benchmark rather than a source-system KPI. `efficiency_band` is a semantic label assigned from score thresholds in `intermediate.urban_dynamics`, and the rank columns are recalculated with `DENSE_RANK` for each year and region.
  Operationally, the pipeline is scheduled annually with cron `0 4 1 1 *`, this mart is rebuilt with a `delete+insert` strategy keyed by `year`, and the current eligible-country set implies a table size of roughly 27.6k annual rows. The data is safe for comparative analysis and long-run trend work, but the derived scores should not be treated as audit-grade counts of directly observed transport supply. The asset contains country-level aggregates only and does not expose person-level PII.
tags:
  - layer:mart
  - transport
  - domain:transport
  - domain:urbanization
  - panel
  - ranking
  - synthetic_backfill
  - sensitivity:public
meta:
  expected_row_count: approx_27559_rows
  grain: country-year
  refresh_cadence: annual
  schedule_cron: 0 4 1 1 *
  source_coverage_note: Mixes observed, backcast, forecast, and anchor-derived transport inputs from World Bank, UN, and Our World in Data.
  update_pattern: delete_insert_by_year

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.urban_dynamics

columns:
  - name: country_code
    type: varchar
    description: Canonical ISO3 country or area code. Identifier dimension at the mart grain; together with `year` it forms the composite key for one annual country snapshot.
    primary_key: true
    checks:
      - name: not_null
  - name: country_name
    type: varchar
    description: Standardized country or area name from the country reference dimension. Display label used in dashboards and analyst-facing ranking outputs.
    checks:
      - name: not_null
  - name: region_name
    type: varchar
    description: Standardized regional grouping inherited from `staging.country_reference`. Used to partition the regional rank and to filter peer comparisons.
    checks:
      - name: not_null
  - name: income_group
    type: varchar
    description: Income segment from the country reference dimension. Low-cardinality descriptive attribute used for slicing the benchmark, not a transport metric.
    checks:
      - name: not_null
  - name: year
    type: integer
    description: Calendar year for the annual snapshot. Acts as the time dimension, the incremental delete+insert key, and the second half of the composite primary key.
    primary_key: true
    checks:
      - name: not_null
      - name: positive
  - name: public_transport_usage
    type: numeric
    description: Derived public-transport usage proxy on a 0-100 scale. Uses observed rail and road passenger-kilometers where available and a rail-based fallback approximation otherwise, so it is not a literal modal-share observation for every row.
    checks:
      - name: non_negative
  - name: density_component
    type: numeric
    description: Derived unitless density term equal to `ln(1 + population_density)`. Compresses extreme density differences before they are combined into the headline efficiency score.
    checks:
      - name: positive
  - name: congestion_proxy
    type: numeric
    description: Derived unitless proxy for congestion pressure. Combines vehicle ownership per 1,000 people with urban land consumed per urban resident and is floored at 1.0 to avoid overstating efficiency.
    checks:
      - name: positive
  - name: transport_capacity_index
    type: numeric
    description: Composite transport capacity score. Derived benchmark that blends rail lines per million people, rail passenger-kilometers per capita, road passenger-kilometers per capita, and registered vehicles per 1,000 people into a single unitless capacity indicator.
    checks:
      - name: non_negative
  - name: transport_per_capita
    type: numeric
    description: Derived per-capita mobility capacity proxy. Roughly combines rail passenger-kilometers per capita, road passenger-kilometers per capita, and a scaled vehicle-ownership component into a unitless benchmark.
    checks:
      - name: non_negative
  - name: urban_efficiency_score
    type: numeric
    description: Urban efficiency score. Derived as `(public_transport_usage + density_component) / congestion_proxy`, so higher values indicate denser urban systems delivering more mobility with lower implied congestion pressure.
    checks:
      - name: positive
  - name: efficiency_band
    type: varchar
    description: Efficiency band classification. Derived semantic label from `urban_efficiency_score` thresholds in `intermediate.urban_dynamics` with expected values `high_efficiency`, `moderate_efficiency`, or `low_efficiency`.
    checks:
      - name: not_null
  - name: efficiency_rank
    type: integer
    description: Derived dense rank of `urban_efficiency_score` within each calendar year across all countries. Rank `1` represents the best-performing country for that year, and ties share the same rank.
    checks:
      - name: not_null
      - name: positive
  - name: regional_efficiency_rank
    type: integer
    description: Derived dense rank of `urban_efficiency_score` within each `(year, region_name)` partition. Used to compare countries against regional peers rather than the full global set.
    checks:
      - name: not_null
      - name: positive

custom_checks:
  - name: transport efficiency has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM marts.transport_efficiency
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: transport efficiency rankings are populated
    value: 0
    query: |-
      SELECT COUNT(*)
      FROM marts.transport_efficiency
      WHERE efficiency_rank IS NULL
  - name: regional transport efficiency rankings are populated
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.transport_efficiency
      WHERE regional_efficiency_rank IS NULL
  - name: public transport usage stays within score bounds in mart
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.transport_efficiency
      WHERE public_transport_usage < 0 OR public_transport_usage > 100
  - name: efficiency band values are recognized
    value: 0
    query: |-
      SELECT COUNT(*)
      FROM marts.transport_efficiency
      WHERE efficiency_band NOT IN ('high_efficiency', 'moderate_efficiency', 'low_efficiency')

@bruin */

SELECT
  u.country_code,
  u.country_name,
  u.region_name,
  u.income_group,
  u.year,
  u.public_transport_usage,
  u.density_component,
  u.congestion_proxy,
  u.transport_capacity_index,
  u.transport_per_capita,
  u.urban_efficiency_score,
  u.efficiency_band,
  DENSE_RANK() OVER (PARTITION BY u.year ORDER BY u.urban_efficiency_score DESC NULLS LAST) AS efficiency_rank,
  DENSE_RANK() OVER (PARTITION BY u.year, u.region_name ORDER BY u.urban_efficiency_score DESC NULLS LAST) AS regional_efficiency_rank
FROM intermediate.urban_dynamics u
WHERE u.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};
