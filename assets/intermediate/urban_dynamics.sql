/* @bruin

name: intermediate.urban_dynamics
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - intermediate.transport_enrichment

description: >
  Adds interpretive labels, thresholds, and megacity-scale flags to the core metric panel.

tags:
  - layer:intermediate
  - semantic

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
  - name: urban_growth_trend
    type: varchar
    description: "Growth-trend label for urban expansion."
    checks:
      - name: not_null
  - name: imbalance_category
    type: varchar
    description: "Population versus infrastructure imbalance label."
    checks:
      - name: not_null
  - name: sprawl_risk_category
    type: varchar
    description: "Urban sprawl risk band."
    checks:
      - name: not_null

custom_checks:
  - name: urban dynamics has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM intermediate.urban_dynamics
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: megacity flag is consistent with threshold
    value: 0
    query: |
      SELECT COUNT(*)
      FROM intermediate.urban_dynamics
      WHERE (megacity_scale_flag = TRUE AND urban_population < 10000000)
         OR (megacity_scale_flag = FALSE AND urban_population >= 10000000)

@bruin */

WITH labeled AS (
  SELECT
    t.*,
    CASE
      WHEN t.urban_growth_rate_pct IS NULL THEN 'insufficient_history'
      WHEN t.urban_growth_rate_pct >= 3.0 THEN 'hyper_growth'
      WHEN t.urban_growth_rate_pct >= 1.5 THEN 'fast_growth'
      WHEN t.urban_growth_rate_pct >= 0.5 THEN 'steady_growth'
      WHEN t.urban_growth_rate_pct >= 0.0 THEN 'mature'
      ELSE 'contraction'
    END AS urban_growth_trend,
    CASE
      WHEN t.urban_efficiency_score >= 15.0 THEN 'high_efficiency'
      WHEN t.urban_efficiency_score >= 7.0 THEN 'moderate_efficiency'
      ELSE 'low_efficiency'
    END AS efficiency_band,
    CASE
      WHEN t.mobility_stress_index IS NULL THEN 'insufficient_history'
      WHEN t.mobility_stress_index >= 1.50 THEN 'infrastructure_lag'
      WHEN t.mobility_stress_index >= 1.00 THEN 'balanced_but_tight'
      WHEN t.mobility_stress_index >= 0.50 THEN 'capacity_keeping_up'
      ELSE 'capacity_outpacing_growth'
    END AS imbalance_category,
    CASE
      WHEN t.urban_sprawl_index IS NULL THEN 'insufficient_history'
      WHEN t.urban_sprawl_index >= 1.25 THEN 'high_sprawl'
      WHEN t.urban_sprawl_index >= 0.90 THEN 'moderate_sprawl'
      ELSE 'compact_growth'
    END AS sprawl_risk_category,
    CASE
      WHEN t.congestion_proxy >= 8.0 THEN 'severe'
      WHEN t.congestion_proxy >= 4.0 THEN 'elevated'
      ELSE 'manageable'
    END AS congestion_alert_level,
    (t.urban_population >= 10000000) AS megacity_scale_flag,
    MIN(CASE WHEN t.urban_population >= 10000000 THEN t.year END)
      OVER (PARTITION BY t.country_code) AS megacity_threshold_crossed_year
  FROM intermediate.transport_enrichment t
)
SELECT *
FROM labeled
WHERE year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

