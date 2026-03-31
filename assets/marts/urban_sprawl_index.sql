/* @bruin

name: marts.urban_sprawl_index
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.urban_dynamics

description: >
  Final mart quantifying urban sprawl risk by comparing land growth against population growth.

tags:
  - layer:mart
  - sprawl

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
  - name: urban_sprawl_index
    type: numeric
    description: "Urban sprawl index."
  - name: sprawl_risk_category
    type: varchar
    description: "Sprawl risk label."
    checks:
      - name: not_null

custom_checks:
  - name: urban sprawl mart has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM marts.urban_sprawl_index
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: sprawl risk category is always populated
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.urban_sprawl_index
      WHERE sprawl_risk_category IS NULL

@bruin */

SELECT
  u.country_code,
  u.country_name,
  u.region_name,
  u.income_group,
  u.year,
  u.population_growth_rate_pct,
  u.urban_land_growth_rate_pct,
  u.urban_sprawl_index,
  u.sprawl_risk_category,
  u.urban_land_sq_m_per_urban_resident,
  u.congestion_alert_level
FROM intermediate.urban_dynamics u
WHERE u.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

