/* @bruin

name: staging.transport_metrics
type: pg.sql

materialization:
  type: table
  strategy: delete+insert
  incremental_key: year

depends:
  - staging.country_year_spine
  - raw.owid_urban_land_area
  - raw.owid_rail_passenger_km
  - raw.owid_road_passenger_km
  - raw.owid_registered_vehicles

description: >
  Standardizes transport, mobility, and land-expansion metrics at the country-year grain.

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
  - name: urban_land_area_sq_km
    type: numeric
    description: "Observed built-up urban land area in square kilometers."
  - name: rail_passenger_km
    type: numeric
    description: "Observed rail passenger-kilometers."
  - name: road_passenger_km
    type: numeric
    description: "Observed road passenger-kilometers."
  - name: registered_vehicles_per_1000
    type: numeric
    description: "Observed registered vehicles per 1,000 people."
  - name: vehicle_anchor_year
    type: integer
    description: "Observation year available for the vehicles anchor."

custom_checks:
  - name: staged transport metrics has no duplicate country year rows
    value: 0
    query: |
      SELECT COUNT(*)
      FROM (
        SELECT country_code, year
        FROM staging.transport_metrics
        GROUP BY 1, 2
        HAVING COUNT(*) > 1
      ) duplicates
  - name: staged transport metrics year range is valid
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.transport_metrics
      WHERE year < 1900 OR year > 2026
  - name: observed transport metrics are non negative
    value: 0
    query: |
      SELECT COUNT(*)
      FROM staging.transport_metrics
      WHERE urban_land_area_sq_km < 0
         OR rail_passenger_km < 0
         OR road_passenger_km < 0
         OR registered_vehicles_per_1000 < 0

@bruin */

WITH base AS (
  SELECT
    s.country_code,
    s.country_name,
    s.region_name,
    s.income_group,
    s.year,
    ula.urban_land_area_sq_km,
    rpk.rail_passenger_km,
    ropk.road_passenger_km,
    rv.registered_vehicles_per_1000,
    MAX(CASE WHEN rv.registered_vehicles_per_1000 IS NOT NULL THEN s.year END)
      OVER (PARTITION BY s.country_code) AS vehicle_anchor_year
  FROM staging.country_year_spine s
  LEFT JOIN raw.owid_urban_land_area ula
    ON s.country_code = ula.country_code
   AND s.year = ula.year
  LEFT JOIN raw.owid_rail_passenger_km rpk
    ON s.country_code = rpk.country_code
   AND s.year = rpk.year
  LEFT JOIN raw.owid_road_passenger_km ropk
    ON s.country_code = ropk.country_code
   AND s.year = ropk.year
  LEFT JOIN raw.owid_registered_vehicles rv
    ON s.country_code = rv.country_code
   AND s.year = rv.year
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

