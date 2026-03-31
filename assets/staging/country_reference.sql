/* @bruin

name: staging.country_reference
type: pg.sql

materialization:
  type: table
  strategy: create+replace

depends:
  - raw.country_reference

description: >
  Standardizes the canonical country dimension used across all layers of the pipeline.

tags:
  - layer:staging
  - dimension

columns:
  - name: country_code
    type: varchar
    primary_key: true
    description: "Canonical ISO3 country or area code."
    checks:
      - name: not_null
      - name: unique
  - name: country_name
    type: varchar
    description: "Standardized country or area name."
    checks:
      - name: not_null
  - name: region_name
    type: varchar
    description: "Standardized region name."
    checks:
      - name: not_null
  - name: income_group
    type: varchar
    description: "Standardized income group."
    checks:
      - name: not_null
  - name: source_system
    type: varchar
    description: "Source system that contributed the reference row."
    checks:
      - name: not_null

custom_checks:
  - name: staged country reference has 200 plus entities
    value: 0
    query: |
      SELECT CASE WHEN COUNT(*) >= 200 THEN 0 ELSE 1 END
      FROM staging.country_reference
  - name: no blank staged region names
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.country_reference
      WHERE TRIM(region_name) = ''

@bruin */

SELECT
  UPPER(TRIM(country_code)) AS country_code,
  REGEXP_REPLACE(TRIM(country_name), '\s+', ' ', 'g') AS country_name,
  COALESCE(NULLIF(TRIM(region_name), ''), 'Unknown') AS region_name,
  COALESCE(NULLIF(TRIM(income_group), ''), 'Unknown') AS income_group,
  LOWER(TRIM(source_system)) AS source_system
FROM raw.country_reference;

