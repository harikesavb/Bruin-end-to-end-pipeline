# Quality Inventory

Bruin quality checks live with each asset definition so validation and runtime execution use the same source of truth.

Latest verified run:

- Run date: `2026-03-31`
- Pipeline: `global-urbanization-mobility-intelligence`
- Assets executed: `28`
- Quality checks passed: `200`

Coverage highlights:

- Raw layer enforces schema completeness, positive metrics, valid year windows, and duplicate protection for every source feed.
- Staging layer validates country-year uniqueness, bounded urbanization rates, and `urban_population <= total_population`.
- Intermediate layer validates full-panel completeness, positive resolved metrics, valid custom score bounds, and consistent megacity flags.
- Mart layer validates ranking completeness, non-null business labels, duplicate protection, and final business-rule checks for sprawl, efficiency, and imbalance outputs.

Representative rule categories:

- No nulls in key identifiers and essential metrics
- Positive population and density measures
- Urban population never exceeds total population
- Valid year ranges across all source and mart tables
- No duplicate country-year rows
- Public transport and efficiency scores stay within expected bounds
- Megacity and sprawl labels remain internally consistent

