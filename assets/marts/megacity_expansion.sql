/* @bruin

name: marts.megacity_expansion
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.urban_dynamics

description: >
  Final mart focused on countries whose urban systems reach megacity scale, tracking land expansion and efficiency.

tags:
  - layer:mart
  - megacity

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
  - name: megacity_scale_flag
    type: boolean
    description: "Whether the urban population meets the megacity-scale threshold."
    checks:
      - name: not_null

custom_checks:
  - name: megacity expansion has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM marts.megacity_expansion
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: megacity expansion only contains megacity rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM marts.megacity_expansion
      WHERE urban_population < 10000000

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
  u.urban_land_area_sq_km,
  u.urban_land_growth_rate_pct,
  u.urban_efficiency_score,
  u.megacity_scale_flag,
  u.megacity_threshold_crossed_year,
  CASE
    WHEN u.megacity_threshold_crossed_year IS NULL THEN 'not_megacity'
    WHEN u.year = u.megacity_threshold_crossed_year THEN 'threshold_year'
    WHEN u.urban_land_growth_rate_pct >= 2.0 THEN 'rapid_expansion'
    ELSE 'stabilizing'
  END AS megacity_expansion_stage
FROM intermediate.urban_dynamics u
WHERE u.megacity_scale_flag = TRUE
  AND u.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

