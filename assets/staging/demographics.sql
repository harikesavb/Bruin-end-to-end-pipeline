/* @bruin

name: staging.demographics
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - staging.country_year_spine
  - raw.wb_total_population
  - raw.wb_urban_population
  - raw.wb_population_density
  - raw.wb_rail_lines
  - raw.un_urbanization_rate

description: >
  Standardizes demographic and core transport-infrastructure metrics at the country-year grain.

tags:
  - layer:staging
  - fact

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
    description: "Observed total population from the World Bank."
  - name: urban_population
    type: numeric
    description: "Observed urban population from the World Bank."
  - name: population_density
    type: numeric
    description: "Observed population density from the World Bank."
  - name: rail_lines_km
    type: numeric
    description: "Observed rail route-kilometers from the World Bank."
  - name: urbanization_rate_pct_observed
    type: numeric
    description: "Observed urbanization rate from the UN or derived from WB population series."
  - name: urbanization_source
    type: varchar
    description: "Source used for the observed urbanization rate."

custom_checks:
  - name: staged demographics has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM staging.demographics
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: staged demographics year range is valid
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.demographics
      WHERE year < 1900 OR year > 2026
  - name: observed urban population never exceeds total population
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.demographics
      WHERE urban_population > total_population
  - name: observed urbanization rate stays within bounds
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.demographics
      WHERE urbanization_rate_pct_observed < 0 OR urbanization_rate_pct_observed > 100

@bruin */

WITH base AS (
  SELECT
    s.country_code,
    s.country_name,
    s.region_name,
    s.income_group,
    s.year,
    tp.total_population,
    up.urban_population,
    pd.population_density,
    rl.rail_lines_km,
    COALESCE(
      ur.urbanization_rate_pct,
      CASE
        WHEN tp.total_population > 0 AND up.urban_population IS NOT NULL
          THEN up.urban_population / tp.total_population * 100.0
      END
    ) AS urbanization_rate_pct_observed,
    CASE
      WHEN ur.urbanization_rate_pct IS NOT NULL THEN 'un'
      WHEN tp.total_population > 0 AND up.urban_population IS NOT NULL THEN 'wb_derived'
      ELSE NULL
    END AS urbanization_source
  FROM staging.country_year_spine s
  LEFT JOIN raw.wb_total_population tp
    ON s.country_code = tp.country_code
   AND s.year = tp.year
  LEFT JOIN raw.wb_urban_population up
    ON s.country_code = up.country_code
   AND s.year = up.year
  LEFT JOIN raw.wb_population_density pd
    ON s.country_code = pd.country_code
   AND s.year = pd.year
  LEFT JOIN raw.wb_rail_lines rl
    ON s.country_code = rl.country_code
   AND s.year = rl.year
  LEFT JOIN raw.un_urbanization_rate ur
    ON s.country_code = ur.country_code
   AND s.year = ur.year
)
SELECT *
FROM base
WHERE base.year BETWEEN
{% if full_refresh %}
  1900 AND 2026
{% else %}
  GREATEST(1900, EXTRACT(YEAR FROM DATE '{{ start_date }}')::INTEGER - 10)
  AND LEAST(2026, EXTRACT(YEAR FROM DATE '{{ end_date }}')::INTEGER + 1)
{% endif %};

