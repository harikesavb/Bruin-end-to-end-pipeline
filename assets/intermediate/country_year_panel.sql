/* @bruin

name: intermediate.country_year_panel
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - staging.country_reference
  - staging.demographics
  - staging.transport_metrics

description: >
  Produces the complete annual country panel from 1900 through 2026 by combining observed data
  with transparent backfill and short-horizon forecast logic.

tags:
  - layer:intermediate
  - panel
  - synthetic_backfill

columns:
  - name: country_code
    type: varchar
    description: "Canonical ISO3 country or area code."
    checks:
      - name: not_null
  - name: country_name
    type: varchar
    description: "Country or area name."
    checks:
      - name: not_null
  - name: region_name
    type: varchar
    description: "Region name."
    checks:
      - name: not_null
  - name: income_group
    type: varchar
    description: "Income group."
    checks:
      - name: not_null
  - name: year
    type: integer
    description: "Calendar year."
    checks:
      - name: not_null
      - name: positive
  - name: total_population
    type: numeric
    description: "Resolved total population across observed and synthetic years."
    checks:
      - name: positive
  - name: urban_population
    type: numeric
    description: "Resolved urban population across observed and synthetic years."
    checks:
      - name: positive
  - name: urbanization_rate_pct
    type: numeric
    description: "Resolved urbanization rate expressed as a percentage."
    checks:
      - name: non_negative
  - name: population_density
    type: numeric
    description: "Resolved population density."
    checks:
      - name: positive
  - name: urban_land_area_sq_km
    type: numeric
    description: "Resolved built-up urban land area in square kilometers."
    checks:
      - name: positive

custom_checks:
  - name: country year panel has no duplicate rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM intermediate.country_year_panel
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: country year panel has no null key metrics
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.country_year_panel
      WHERE total_population IS NULL
         OR urban_population IS NULL
         OR urbanization_rate_pct IS NULL
         OR population_density IS NULL
         OR urban_land_area_sq_km IS NULL
  - name: urban population does not exceed total population in panel
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.country_year_panel
      WHERE urban_population > total_population
  - name: urbanization stays within bounds in panel
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.country_year_panel
      WHERE urbanization_rate_pct < 0 OR urbanization_rate_pct > 100

@bruin */

WITH eligible_countries AS (
  SELECT c.*
  FROM staging.country_reference c
  WHERE EXISTS (
    SELECT 1
    FROM staging.demographics d
    WHERE d.country_code = c.country_code
      AND d.total_population IS NOT NULL
  )
),
base AS (
  SELECT
    c.country_code,
    c.country_name,
    c.region_name,
    c.income_group,
    d.year,
    d.total_population AS total_population_raw,
    d.urban_population AS urban_population_raw,
    d.population_density AS population_density_raw,
    d.rail_lines_km AS rail_lines_km_raw,
    d.urbanization_rate_pct_observed,
    d.urbanization_source,
    t.urban_land_area_sq_km AS urban_land_area_sq_km_raw,
    t.rail_passenger_km AS rail_passenger_km_raw,
    t.road_passenger_km AS road_passenger_km_raw,
    t.registered_vehicles_per_1000 AS registered_vehicles_per_1000_raw,
    t.vehicle_anchor_year AS vehicle_anchor_year_raw
  FROM eligible_countries c
  JOIN staging.demographics d
    ON c.country_code = d.country_code
  LEFT JOIN staging.transport_metrics t
    ON d.country_code = t.country_code
   AND d.year = t.year
),
country_agg AS (
  SELECT
    country_code,
    MIN(country_name) AS country_name,
    MIN(region_name) AS region_name,
    MIN(income_group) AS income_group,
    MAX(total_population_raw) FILTER (WHERE year = 1960) AS pop_1960,
    MAX(total_population_raw) FILTER (WHERE year = 1970) AS pop_1970,
    MAX(total_population_raw) FILTER (WHERE year = 2014) AS pop_2014,
    MAX(total_population_raw) FILTER (WHERE year = 2024) AS pop_2024,
    MAX(urbanization_rate_pct_observed) FILTER (WHERE year = 1950) AS urban_rate_1950,
    MAX(urbanization_rate_pct_observed) FILTER (WHERE year = 1960) AS urban_rate_1960,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
      ORDER BY total_population_raw / NULLIF(population_density_raw, 0)
    ) FILTER (
      WHERE total_population_raw IS NOT NULL
        AND population_density_raw IS NOT NULL
        AND population_density_raw > 0
    ) AS land_area_sq_km_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
      ORDER BY rail_lines_km_raw / NULLIF(total_population_raw / 1000000.0, 0)
    ) FILTER (
      WHERE rail_lines_km_raw IS NOT NULL
        AND total_population_raw IS NOT NULL
        AND total_population_raw > 0
    ) AS rail_lines_per_million_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
      ORDER BY rail_passenger_km_raw / NULLIF(total_population_raw, 0)
    ) FILTER (
      WHERE rail_passenger_km_raw IS NOT NULL
        AND total_population_raw IS NOT NULL
        AND total_population_raw > 0
    ) AS rail_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
      ORDER BY road_passenger_km_raw / NULLIF(total_population_raw, 0)
    ) FILTER (
      WHERE road_passenger_km_raw IS NOT NULL
        AND total_population_raw IS NOT NULL
        AND total_population_raw > 0
    ) AS road_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
      ORDER BY urban_land_area_sq_km_raw * 1000000.0 / NULLIF(COALESCE(urban_population_raw, total_population_raw * urbanization_rate_pct_observed / 100.0), 0)
    ) FILTER (
      WHERE urban_land_area_sq_km_raw IS NOT NULL
        AND COALESCE(urban_population_raw, total_population_raw * urbanization_rate_pct_observed / 100.0) IS NOT NULL
        AND COALESCE(urban_population_raw, total_population_raw * urbanization_rate_pct_observed / 100.0) > 0
    ) AS urban_land_sq_m_per_urban_resident_anchor,
    MAX(registered_vehicles_per_1000_raw) FILTER (WHERE registered_vehicles_per_1000_raw IS NOT NULL) AS vehicle_anchor,
    MAX(vehicle_anchor_year_raw) FILTER (WHERE vehicle_anchor_year_raw IS NOT NULL) AS vehicle_anchor_year
  FROM base
  GROUP BY country_code
),
country_anchor_metrics AS (
  SELECT
    country_code,
    country_name,
    region_name,
    income_group,
    land_area_sq_km_anchor,
    rail_lines_per_million_anchor,
    rail_passenger_per_capita_anchor,
    road_passenger_per_capita_anchor,
    urban_land_sq_m_per_urban_resident_anchor,
    vehicle_anchor,
    vehicle_anchor_year,
    CASE
      WHEN pop_1960 > 0 AND pop_1970 > 0
        THEN GREATEST(-0.010, LEAST(0.040, POWER(pop_1970 / pop_1960, 1.0 / 10.0) - 1.0))
    END AS pop_backcast_growth,
    CASE
      WHEN pop_2014 > 0 AND pop_2024 > 0
        THEN GREATEST(-0.020, LEAST(0.050, POWER(pop_2024 / pop_2014, 1.0 / 10.0) - 1.0))
    END AS pop_forecast_growth,
    CASE
      WHEN urban_rate_1950 IS NOT NULL AND urban_rate_1960 IS NOT NULL
        THEN GREATEST(-0.20, LEAST(1.50, (urban_rate_1960 - urban_rate_1950) / 10.0))
    END AS urban_rate_backcast_delta,
    pop_1960,
    pop_2024,
    urban_rate_1950
  FROM country_agg
),
region_anchor_metrics AS (
  SELECT
    region_name,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY land_area_sq_km_anchor)
      FILTER (WHERE land_area_sq_km_anchor IS NOT NULL) AS land_area_sq_km_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY rail_lines_per_million_anchor)
      FILTER (WHERE rail_lines_per_million_anchor IS NOT NULL) AS rail_lines_per_million_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY rail_passenger_per_capita_anchor)
      FILTER (WHERE rail_passenger_per_capita_anchor IS NOT NULL) AS rail_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY road_passenger_per_capita_anchor)
      FILTER (WHERE road_passenger_per_capita_anchor IS NOT NULL) AS road_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY urban_land_sq_m_per_urban_resident_anchor)
      FILTER (WHERE urban_land_sq_m_per_urban_resident_anchor IS NOT NULL) AS urban_land_sq_m_per_urban_resident_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY vehicle_anchor)
      FILTER (WHERE vehicle_anchor IS NOT NULL) AS vehicle_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pop_backcast_growth)
      FILTER (WHERE pop_backcast_growth IS NOT NULL) AS pop_backcast_growth,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pop_forecast_growth)
      FILTER (WHERE pop_forecast_growth IS NOT NULL) AS pop_forecast_growth,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY urban_rate_backcast_delta)
      FILTER (WHERE urban_rate_backcast_delta IS NOT NULL) AS urban_rate_backcast_delta
  FROM country_anchor_metrics
  GROUP BY region_name
),
global_anchor_metrics AS (
  SELECT
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY land_area_sq_km_anchor)
      FILTER (WHERE land_area_sq_km_anchor IS NOT NULL) AS land_area_sq_km_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY rail_lines_per_million_anchor)
      FILTER (WHERE rail_lines_per_million_anchor IS NOT NULL) AS rail_lines_per_million_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY rail_passenger_per_capita_anchor)
      FILTER (WHERE rail_passenger_per_capita_anchor IS NOT NULL) AS rail_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY road_passenger_per_capita_anchor)
      FILTER (WHERE road_passenger_per_capita_anchor IS NOT NULL) AS road_passenger_per_capita_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY urban_land_sq_m_per_urban_resident_anchor)
      FILTER (WHERE urban_land_sq_m_per_urban_resident_anchor IS NOT NULL) AS urban_land_sq_m_per_urban_resident_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY vehicle_anchor)
      FILTER (WHERE vehicle_anchor IS NOT NULL) AS vehicle_anchor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pop_backcast_growth)
      FILTER (WHERE pop_backcast_growth IS NOT NULL) AS pop_backcast_growth,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pop_forecast_growth)
      FILTER (WHERE pop_forecast_growth IS NOT NULL) AS pop_forecast_growth,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY urban_rate_backcast_delta)
      FILTER (WHERE urban_rate_backcast_delta IS NOT NULL) AS urban_rate_backcast_delta
  FROM country_anchor_metrics
),
demographic_filled AS (
  SELECT
    b.country_code,
    b.country_name,
    b.region_name,
    b.income_group,
    b.year,
    b.total_population_raw,
    b.urban_population_raw,
    b.population_density_raw,
    b.rail_lines_km_raw,
    b.urbanization_rate_pct_observed,
    b.urbanization_source,
    b.urban_land_area_sq_km_raw,
    b.rail_passenger_km_raw,
    b.road_passenger_km_raw,
    b.registered_vehicles_per_1000_raw,
    b.vehicle_anchor_year_raw,
    COALESCE(cam.pop_backcast_growth, ram.pop_backcast_growth, gam.pop_backcast_growth, 0.010) AS pop_backcast_growth,
    COALESCE(cam.pop_forecast_growth, ram.pop_forecast_growth, gam.pop_forecast_growth, 0.008) AS pop_forecast_growth,
    COALESCE(cam.urban_rate_backcast_delta, ram.urban_rate_backcast_delta, gam.urban_rate_backcast_delta, 0.120) AS urban_rate_backcast_delta,
    COALESCE(cam.land_area_sq_km_anchor, ram.land_area_sq_km_anchor, gam.land_area_sq_km_anchor, 50000.0) AS land_area_sq_km_anchor,
    COALESCE(cam.rail_lines_per_million_anchor, ram.rail_lines_per_million_anchor, gam.rail_lines_per_million_anchor, 5.0) AS rail_lines_per_million_anchor,
    COALESCE(cam.rail_passenger_per_capita_anchor, ram.rail_passenger_per_capita_anchor, gam.rail_passenger_per_capita_anchor, 25.0) AS rail_passenger_per_capita_anchor,
    COALESCE(cam.road_passenger_per_capita_anchor, ram.road_passenger_per_capita_anchor, gam.road_passenger_per_capita_anchor, 150.0) AS road_passenger_per_capita_anchor,
    COALESCE(cam.urban_land_sq_m_per_urban_resident_anchor, ram.urban_land_sq_m_per_urban_resident_anchor, gam.urban_land_sq_m_per_urban_resident_anchor, 150.0) AS urban_land_sq_m_per_urban_resident_anchor,
    COALESCE(cam.vehicle_anchor, ram.vehicle_anchor, gam.vehicle_anchor, 80.0) AS vehicle_anchor,
    COALESCE(cam.vehicle_anchor_year, 2016) AS vehicle_anchor_year,
    cam.pop_1960,
    cam.pop_2024,
    cam.urban_rate_1950
  FROM base b
  LEFT JOIN country_anchor_metrics cam
    ON b.country_code = cam.country_code
  LEFT JOIN region_anchor_metrics ram
    ON b.region_name = ram.region_name
  CROSS JOIN global_anchor_metrics gam
),
population_resolved AS (
  SELECT
    d.*,
    GREATEST(
      1.0,
      COALESCE(
        d.total_population_raw,
        CASE
          WHEN d.year < 1960 AND d.pop_1960 IS NOT NULL
            THEN d.pop_1960 / POWER(1.0 + d.pop_backcast_growth, 1960 - d.year)
          WHEN d.year > 2024 AND d.pop_2024 IS NOT NULL
            THEN d.pop_2024 * POWER(1.0 + d.pop_forecast_growth, d.year - 2024)
        END
      )
    ) AS total_population,
    CASE
      WHEN d.total_population_raw IS NOT NULL THEN 'observed'
      WHEN d.year < 1960 THEN 'backcast'
      WHEN d.year > 2024 THEN 'forecast'
      ELSE 'synthetic'
    END AS total_population_source
  FROM demographic_filled d
),
urbanization_resolved AS (
  SELECT
    p.*,
    LEAST(
      99.5,
      GREATEST(
        1.0,
        COALESCE(
          p.urbanization_rate_pct_observed,
          CASE
            WHEN p.year < 1950 AND p.urban_rate_1950 IS NOT NULL
              THEN p.urban_rate_1950 - ((1950 - p.year) * p.urban_rate_backcast_delta)
          END,
          100.0 * p.urban_population_raw / NULLIF(p.total_population, 0),
          35.0
        )
      )
    ) AS urbanization_rate_pct,
    CASE
      WHEN p.urbanization_rate_pct_observed IS NOT NULL THEN COALESCE(p.urbanization_source, 'observed')
      WHEN p.year < 1950 THEN 'backcast'
      ELSE 'synthetic'
    END AS urbanization_rate_source
  FROM population_resolved p
),
demographic_core AS (
  SELECT
    u.*,
    LEAST(
      u.total_population,
      GREATEST(
        1.0,
        COALESCE(
          u.urban_population_raw,
          u.total_population * u.urbanization_rate_pct / 100.0
        )
      )
    ) AS urban_population,
    CASE
      WHEN u.urban_population_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_population_rate'
    END AS urban_population_source,
    GREATEST(
      0.01,
      COALESCE(
        u.population_density_raw,
        u.total_population / NULLIF(u.land_area_sq_km_anchor, 0)
      )
    ) AS population_density,
    CASE
      WHEN u.population_density_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_land_area_anchor'
    END AS population_density_source
  FROM urbanization_resolved u
),
transport_filled AS (
  SELECT
    c.country_code,
    c.country_name,
    c.region_name,
    c.income_group,
    c.year,
    c.total_population,
    c.total_population_source,
    c.urban_population,
    c.urban_population_source,
    c.urbanization_rate_pct,
    c.urbanization_rate_source,
    c.population_density,
    c.population_density_source,
    c.land_area_sq_km_anchor AS land_area_sq_km,
    GREATEST(
      0.01,
      COALESCE(
        c.urban_land_area_sq_km_raw,
        c.urban_population * c.urban_land_sq_m_per_urban_resident_anchor / 1000000.0
      )
    ) AS urban_land_area_sq_km,
    CASE
      WHEN c.urban_land_area_sq_km_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_anchor'
    END AS urban_land_area_source,
    GREATEST(
      0.0,
      COALESCE(
        c.rail_lines_km_raw,
        c.rail_lines_per_million_anchor * c.total_population / 1000000.0
          * (
            (0.20 + POWER((c.year - 1900)::NUMERIC / 126.0, 1.10))
            / (0.20 + POWER((2021 - 1900)::NUMERIC / 126.0, 1.10))
          )
      )
    ) AS rail_lines_km,
    CASE
      WHEN c.rail_lines_km_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_anchor'
    END AS rail_lines_source,
    GREATEST(
      0.0,
      COALESCE(
        c.rail_passenger_km_raw,
        c.rail_passenger_per_capita_anchor * c.total_population
          * (
            (0.08 + POWER((c.year - 1900)::NUMERIC / 126.0, 1.35))
            / (0.08 + POWER((2021 - 1900)::NUMERIC / 126.0, 1.35))
          )
      )
    ) AS rail_passenger_km,
    CASE
      WHEN c.rail_passenger_km_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_anchor'
    END AS rail_passenger_source,
    GREATEST(
      0.0,
      COALESCE(
        c.road_passenger_km_raw,
        c.road_passenger_per_capita_anchor * c.total_population
          * (
            (0.10 + POWER((c.year - 1900)::NUMERIC / 126.0, 1.55))
            / (0.10 + POWER((2022 - 1900)::NUMERIC / 126.0, 1.55))
          )
      )
    ) AS road_passenger_km,
    CASE
      WHEN c.road_passenger_km_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_anchor'
    END AS road_passenger_source,
    GREATEST(
      1.0,
      COALESCE(
        c.registered_vehicles_per_1000_raw,
        c.vehicle_anchor
          * (
            (0.12 + POWER((c.year - 1900)::NUMERIC / 126.0, 1.80))
            / (0.12 + POWER((c.vehicle_anchor_year - 1900)::NUMERIC / 126.0, 1.80))
          )
      )
    ) AS registered_vehicles_per_1000,
    CASE
      WHEN c.registered_vehicles_per_1000_raw IS NOT NULL THEN 'observed'
      ELSE 'derived_from_anchor'
    END AS registered_vehicles_source
  FROM demographic_core c
)
SELECT *
FROM transport_filled
WHERE year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

