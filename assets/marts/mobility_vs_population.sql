/* @bruin

name: marts.mobility_vs_population
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.urban_dynamics

description: >
  Final mart measuring population growth against transport growth to highlight infrastructure stress.

tags:
  - layer:mart
  - imbalance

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
  - name: mobility_stress_index
    type: numeric
    description: "Mobility stress index."
  - name: imbalance_category
    type: varchar
    description: "Population versus transport imbalance label."
    checks:
      - name: not_null

custom_checks:
  - name: mobility versus population has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM marts.mobility_vs_population
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: imbalance category is always populated
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.mobility_vs_population
      WHERE imbalance_category IS NULL

@bruin */

SELECT
  u.country_code,
  u.country_name,
  u.region_name,
  u.income_group,
  u.year,
  u.population_growth_rate_pct,
  u.transport_growth_rate_pct,
  u.population_infrastructure_gap_pct,
  u.mobility_stress_index,
  u.imbalance_category,
  u.congestion_alert_level
FROM intermediate.urban_dynamics u
WHERE u.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

