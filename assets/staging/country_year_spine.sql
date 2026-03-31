/* @bruin

name: staging.country_year_spine
type: pg.sql

materialization:
  type: table
  strategy: create+replace

depends:
  - staging.country_reference

description: >
  Builds the complete country-year scaffold for 1900 through 2026 so all downstream
  models operate on a consistent annual panel.

tags:
  - layer:staging
  - scaffold

columns:
  - name: country_code
    type: varchar
    primary_key: true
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
    primary_key: true
    description: "Calendar year."
    checks:
      - name: not_null
      - name: positive

custom_checks:
  - name: no duplicate staged country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM staging.country_year_spine
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: spine covers the full project range
    value: 0
    query: |
      SELECT CASE WHEN MIN(year) = 1900 AND MAX(year) = 2026 THEN 0 ELSE 1 END
      FROM staging.country_year_spine
  - name: spine has expected scale
    value: 0
    query: |
      SELECT CASE WHEN COUNT(*) >= 25000 THEN 0 ELSE 1 END
      FROM staging.country_year_spine

@bruin */

SELECT
  c.country_code,
  c.country_name,
  c.region_name,
  c.income_group,
  y.year::INTEGER AS year
FROM staging.country_reference c
CROSS JOIN GENERATE_SERIES(1900, 2026) AS y(year);

