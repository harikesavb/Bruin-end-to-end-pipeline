/* @bruin

name: marts.urban_growth_trends
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.urban_dynamics

description: >
  Final mart tracking long-run urban growth, density shifts, and annual ranking changes by country.

tags:
  - layer:mart
  - growth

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
  - name: urban_population
    type: numeric
    description: "Resolved urban population."
    checks:
      - name: positive
  - name: urbanization_rate_pct
    type: numeric
    description: "Resolved urbanization rate."
    checks:
      - name: non_negative
  - name: urban_growth_trend
    type: varchar
    description: "Urban growth trend classification."
    checks:
      - name: not_null

custom_checks:
  - name: urban growth trends has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM marts.urban_growth_trends
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: urban growth trends urban population stays below total population
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.urban_growth_trends
      WHERE urban_population > total_population

@bruin */

SELECT
  u.country_code,
  u.country_name,
  u.region_name,
  u.income_group,
  u.year,
  u.total_population,
  u.urban_population,
  u.urbanization_rate_pct,
  u.population_density,
  u.urban_growth_rate_pct,
  u.density_growth_rate_pct,
  u.urban_growth_trend,
  u.megacity_scale_flag,
  DENSE_RANK() OVER (PARTITION BY u.year ORDER BY u.urban_growth_rate_pct DESC NULLS LAST) AS global_urban_growth_rank,
  DENSE_RANK() OVER (PARTITION BY u.year, u.region_name ORDER BY u.urban_growth_rate_pct DESC NULLS LAST) AS regional_urban_growth_rank
FROM intermediate.urban_dynamics u
WHERE u.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

