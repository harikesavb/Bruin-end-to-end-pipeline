/* @bruin

name: intermediate.transport_enrichment
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.country_year_panel

description: >
  Derives transport capacity, growth rates, and the custom efficiency, stress, and sprawl metrics.

tags:
  - layer:intermediate
  - metrics

columns:
  - name: country_code
    type: varchar
    description: "Canonical ISO3 country or area code."
    checks:
      - name: not_null
  - name: year
    type: integer
    description: "Calendar year."
    checks:
      - name: not_null
      - name: positive
  - name: transport_capacity_index
    type: numeric
    description: "Composite transport capacity score."
    checks:
      - name: non_negative
  - name: public_transport_usage
    type: numeric
    description: "Public transport usage proxy score."
    checks:
      - name: non_negative
  - name: congestion_proxy
    type: numeric
    description: "Congestion proxy used in the urban efficiency score."
    checks:
      - name: positive
  - name: urban_efficiency_score
    type: numeric
    description: "Urban efficiency score based on transport use, density, and congestion."
    checks:
      - name: positive

custom_checks:
  - name: transport enrichment has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM intermediate.transport_enrichment
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: public transport usage stays within score bounds
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.transport_enrichment
      WHERE public_transport_usage < 0 OR public_transport_usage > 100
  - name: congestion proxy is always positive
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.transport_enrichment
      WHERE congestion_proxy <= 0
  - name: transport capacity index is always non negative
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.transport_enrichment
      WHERE transport_capacity_index < 0

@bruin */

WITH metrics AS (
  SELECT
    p.*,
    p.rail_lines_km * 1000000.0 / NULLIF(p.total_population, 0) AS rail_lines_per_million,
    p.rail_passenger_km / NULLIF(p.total_population, 0) AS rail_passenger_km_per_capita,
    p.road_passenger_km / NULLIF(p.total_population, 0) AS road_passenger_km_per_capita,
    p.urban_land_area_sq_km * 1000000.0 / NULLIF(p.urban_population, 0) AS urban_land_sq_m_per_urban_resident,
    CASE
      WHEN p.rail_passenger_km + p.road_passenger_km > 0
        THEN 100.0 * p.rail_passenger_km / NULLIF(p.rail_passenger_km + p.road_passenger_km, 0)
      ELSE LEAST(100.0, 15.0 * LN(1.0 + GREATEST(p.rail_passenger_km / NULLIF(p.total_population, 0), 0.0)))
    END AS public_transport_usage,
    LN(1.0 + p.population_density) AS density_component,
    GREATEST(
      1.0,
      (p.registered_vehicles_per_1000 / 100.0)
      * GREATEST((p.urban_land_area_sq_km * 1000000.0 / NULLIF(p.urban_population, 0)) / 150.0, 0.5)
    ) AS congestion_proxy
  FROM intermediate.country_year_panel p
),
indexed AS (
  SELECT
    m.*,
    (
      0.35 * LEAST(100.0, 10.0 * LN(1.0 + COALESCE(m.rail_lines_per_million, 0.0))) +
      0.35 * LEAST(100.0, 10.0 * LN(1.0 + COALESCE(m.rail_passenger_km_per_capita, 0.0))) +
      0.15 * LEAST(100.0, 8.0 * LN(1.0 + COALESCE(m.road_passenger_km_per_capita, 0.0))) +
      0.15 * LEAST(100.0, COALESCE(m.registered_vehicles_per_1000, 0.0) / 10.0)
    ) AS transport_capacity_index,
    GREATEST(
      0.0,
      COALESCE(m.rail_passenger_km_per_capita, 0.0) +
      COALESCE(m.road_passenger_km_per_capita, 0.0) +
      COALESCE(m.registered_vehicles_per_1000, 0.0) / 10.0
    ) AS transport_per_capita,
    (m.public_transport_usage + m.density_component) / m.congestion_proxy AS urban_efficiency_score
  FROM metrics m
),
growths AS (
  SELECT
    i.*,
    CASE
      WHEN LAG(i.total_population, 5) OVER country_window > 0
        THEN (POWER(i.total_population / NULLIF(LAG(i.total_population, 5) OVER country_window, 0), 1.0 / 5.0) - 1.0) * 100.0
    END AS population_growth_rate_pct,
    CASE
      WHEN LAG(i.urban_population, 5) OVER country_window > 0
        THEN (POWER(i.urban_population / NULLIF(LAG(i.urban_population, 5) OVER country_window, 0), 1.0 / 5.0) - 1.0) * 100.0
    END AS urban_growth_rate_pct,
    CASE
      WHEN LAG(i.population_density, 5) OVER country_window > 0
        THEN (POWER(i.population_density / NULLIF(LAG(i.population_density, 5) OVER country_window, 0), 1.0 / 5.0) - 1.0) * 100.0
    END AS density_growth_rate_pct,
    CASE
      WHEN LAG(i.transport_capacity_index, 5) OVER country_window > 0
        THEN (POWER(i.transport_capacity_index / NULLIF(LAG(i.transport_capacity_index, 5) OVER country_window, 0), 1.0 / 5.0) - 1.0) * 100.0
    END AS transport_growth_rate_pct,
    CASE
      WHEN LAG(i.urban_land_area_sq_km, 5) OVER country_window > 0
        THEN (POWER(i.urban_land_area_sq_km / NULLIF(LAG(i.urban_land_area_sq_km, 5) OVER country_window, 0), 1.0 / 5.0) - 1.0) * 100.0
    END AS urban_land_growth_rate_pct
  FROM indexed i
  WINDOW country_window AS (PARTITION BY i.country_code ORDER BY i.year)
),
final AS (
  SELECT
    g.*,
    g.population_growth_rate_pct - g.transport_growth_rate_pct AS population_infrastructure_gap_pct,
    g.population_growth_rate_pct / NULLIF(g.transport_growth_rate_pct, 0) AS mobility_stress_index,
    g.urban_land_growth_rate_pct / NULLIF(g.population_growth_rate_pct, 0) AS urban_sprawl_index
  FROM growths g
)
SELECT *
FROM final
WHERE year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

