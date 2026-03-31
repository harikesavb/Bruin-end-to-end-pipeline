# Dashboard Query Notes

The provisioned Grafana dashboards embed their final SQL directly inside the JSON files so they can be imported without extra templating.

This folder is reserved for future extracted query templates if you want to manage dashboard SQL outside the Grafana JSON exports.

Current dashboard-to-mart mapping:

- `global_urbanization_map.json` -> `marts.urban_growth_trends`
- `population_vs_transport_trends.json` -> `marts.mobility_vs_population`, `marts.urban_growth_trends`
- `transport_efficiency_rankings.json` -> `marts.transport_efficiency`
- `megacity_growth_over_time.json` -> `marts.megacity_expansion`
- `mobility_stress_heatmap.json` -> `marts.mobility_vs_population`, `marts.urban_sprawl_index`

