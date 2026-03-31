from __future__ import annotations

import io
import json
import re
import zipfile
from pathlib import Path

import pandas as pd
import requests
import yaml


ROOT = Path(__file__).resolve().parents[1]
SEED_DIR = ROOT / "seeds" / "raw"

REQUEST_HEADERS = {
    "User-Agent": "Mozilla/5.0 (compatible; urban-pipeline/1.0; +https://github.com/your-org/urban-pipeline)"
}

WORLD_BANK_INDICATORS = {
    "wb_urban_population": {
        "indicator": "SP.URB.TOTL",
        "value_column": "urban_population",
        "description": "World Bank urban population series.",
        "source_url": "https://api.worldbank.org/v2/en/indicator/SP.URB.TOTL?downloadformat=csv",
    },
    "wb_total_population": {
        "indicator": "SP.POP.TOTL",
        "value_column": "total_population",
        "description": "World Bank total population series.",
        "source_url": "https://api.worldbank.org/v2/en/indicator/SP.POP.TOTL?downloadformat=csv",
    },
    "wb_population_density": {
        "indicator": "EN.POP.DNST",
        "value_column": "population_density",
        "description": "World Bank population density series.",
        "source_url": "https://api.worldbank.org/v2/en/indicator/EN.POP.DNST?downloadformat=csv",
    },
    "wb_rail_lines": {
        "indicator": "IS.RRS.TOTL.KM",
        "value_column": "rail_lines_km",
        "description": "World Bank total rail lines series.",
        "source_url": "https://api.worldbank.org/v2/en/indicator/IS.RRS.TOTL.KM?downloadformat=csv",
    },
}

UN_SOURCE = {
    "url": "https://population.un.org/wup/assets/Download/Countries%20and%20Aggregates/WUP2025-F02-Degree-of-Urbanization_percPop_by_category.xlsx",
    "sheet": "Cities and Towns",
    "description": "United Nations urbanization rate, percentage of population in cities and towns.",
}

OWID_SOURCES = {
    "owid_registered_vehicles": {
        "slug": "registered-vehicles-per-1000-people",
        "value_column": "registered_vehicles_per_1000",
        "source_column": "Registered vehicles per 1,000 people",
        "description": "Registered vehicles per 1,000 people from Our World in Data.",
        "min_year": 1900,
    },
    "owid_rail_passenger_km": {
        "slug": "railways-passengers-carried-passenger-km",
        "value_column": "rail_passenger_km",
        "source_column": "Railways, passengers carried (passenger-km)",
        "description": "Rail passenger kilometers from Our World in Data.",
        "min_year": 1900,
    },
    "owid_road_passenger_km": {
        "slug": "relative-share-of-passenger-kilometers-travelled-by-rail-and-road",
        "value_column": "road_passenger_km",
        "source_column": "Road",
        "description": "Road passenger kilometers from Our World in Data.",
        "min_year": 1900,
    },
    "owid_urban_land_area": {
        "slug": "urban-area-long-term",
        "value_column": "urban_land_area_sq_km",
        "source_column": "Land use: Built-up area",
        "description": "Built-up urban land area in square kilometers from Our World in Data.",
        "min_year": 1900,
    },
}


def session() -> requests.Session:
    http = requests.Session()
    http.headers.update(REQUEST_HEADERS)
    return http


def fetch_bytes(http: requests.Session, url: str, timeout: int = 180) -> bytes:
    response = http.get(url, timeout=timeout)
    response.raise_for_status()
    return response.content


def read_world_bank_zip(http: requests.Session, indicator_code: str) -> tuple[pd.DataFrame, pd.DataFrame]:
    url = f"https://api.worldbank.org/v2/en/indicator/{indicator_code}?downloadformat=csv"
    content = fetch_bytes(http, url)

    with zipfile.ZipFile(io.BytesIO(content)) as archive:
        data_name = next(
            name for name in archive.namelist() if name.endswith(".csv") and "Metadata_" not in name
        )
        meta_name = next(name for name in archive.namelist() if "Metadata_Country" in name)

        data = pd.read_csv(archive.open(data_name), skiprows=4)
        metadata = pd.read_csv(archive.open(meta_name))

    return data, metadata


def melt_years(frame: pd.DataFrame, id_columns: list[str], value_name: str) -> pd.DataFrame:
    year_columns = [column for column in frame.columns if re.fullmatch(r"\d{4}", str(column))]
    melted = frame.melt(
        id_vars=id_columns,
        value_vars=year_columns,
        var_name="year",
        value_name=value_name,
    )
    melted["year"] = melted["year"].astype(int)
    melted[value_name] = pd.to_numeric(melted[value_name], errors="coerce")
    melted = melted.dropna(subset=[value_name])
    return melted


def build_world_bank_country_reference(metadata: pd.DataFrame) -> pd.DataFrame:
    reference = metadata.loc[metadata["Region"].notna(), ["Country Code", "TableName", "Region", "IncomeGroup"]].copy()
    reference = reference.rename(
        columns={
            "Country Code": "country_code",
            "TableName": "country_name",
            "Region": "region_name",
            "IncomeGroup": "income_group",
        }
    )
    reference["country_name"] = reference["country_name"].fillna("Unknown")
    reference["region_name"] = reference["region_name"].fillna("Unknown")
    reference["income_group"] = reference["income_group"].fillna("Unknown")
    reference["source_system"] = "world_bank"
    reference = reference.drop_duplicates(subset=["country_code"]).sort_values(["country_code"])
    return reference.reset_index(drop=True)


def build_world_bank_indicator_table(
    data: pd.DataFrame, country_reference: pd.DataFrame, value_column: str
) -> pd.DataFrame:
    table = melt_years(
        data,
        id_columns=["Country Name", "Country Code", "Indicator Name", "Indicator Code"],
        value_name=value_column,
    )
    table = table.rename(
        columns={
            "Country Name": "country_name",
            "Country Code": "country_code",
            "Indicator Name": "indicator_name",
            "Indicator Code": "indicator_code",
        }
    )
    table = table[table["country_code"].isin(country_reference["country_code"])]
    table = table.sort_values(["country_code", "year"]).reset_index(drop=True)
    return table


def build_un_urbanization(http: requests.Session) -> pd.DataFrame:
    workbook_bytes = fetch_bytes(http, UN_SOURCE["url"])
    frame = pd.read_excel(io.BytesIO(workbook_bytes), sheet_name=UN_SOURCE["sheet"])

    countries_only = frame.loc[(frame["LocType"] == 4) & frame["ISO3_Code"].notna()].copy()
    table = melt_years(
        countries_only,
        id_columns=["Location", "ISO3_Code", "ISO2_Code", "LocTypeName"],
        value_name="urbanization_rate_pct",
    )
    table = table.rename(
        columns={
            "Location": "country_name",
            "ISO3_Code": "country_code",
            "ISO2_Code": "country_code_alpha2",
            "LocTypeName": "location_type",
        }
    )
    table = table[(table["year"] >= 1950) & (table["year"] <= 2026)]
    table = table.sort_values(["country_code", "year"]).reset_index(drop=True)
    return table


def build_owid_table(
    http: requests.Session, slug: str, source_column: str, value_column: str, min_year: int = 1900
) -> pd.DataFrame:
    url = f"https://ourworldindata.org/grapher/{slug}.csv?v=1&csvType=full&useColumnShortNames=false"
    response = http.get(url, timeout=180)
    response.raise_for_status()
    frame = pd.read_csv(io.StringIO(response.text))

    table = frame[["Entity", "Code", "Year", source_column]].copy()
    table = table.rename(
        columns={
            "Entity": "country_name",
            "Code": "country_code",
            "Year": "year",
            source_column: value_column,
        }
    )
    table["year"] = table["year"].astype(int)
    table[value_column] = pd.to_numeric(table[value_column], errors="coerce")
    table = table.dropna(subset=["country_code", value_column])
    table = table[table["country_code"].str.fullmatch(r"[A-Z]{3}")]
    table = table[table["year"] >= min_year]
    table = table.sort_values(["country_code", "year"]).reset_index(drop=True)
    return table


def add_missing_country_rows(
    reference: pd.DataFrame, tables: list[tuple[str, pd.DataFrame]]
) -> pd.DataFrame:
    known_codes = set(reference["country_code"])
    additions: dict[str, dict[str, str]] = {}

    for source_name, table in tables:
        names = (
            table[["country_code", "country_name"]]
            .dropna()
            .drop_duplicates(subset=["country_code"])
            .to_dict(orient="records")
        )
        for row in names:
            code = row["country_code"]
            if code in known_codes or not re.fullmatch(r"[A-Z]{3}", code):
                continue
            additions.setdefault(
                code,
                {
                    "country_code": code,
                    "country_name": row["country_name"],
                    "region_name": "Unknown",
                    "income_group": "Unknown",
                    "source_system": source_name,
                },
            )

    if additions:
        reference = pd.concat([reference, pd.DataFrame(additions.values())], ignore_index=True)

    return reference.sort_values(["country_code"]).reset_index(drop=True)


def write_csv(frame: pd.DataFrame, filename: str) -> None:
    destination = SEED_DIR / filename
    frame.to_csv(destination, index=False)


def main() -> None:
    SEED_DIR.mkdir(parents=True, exist_ok=True)
    http = session()

    wb_tables: dict[str, pd.DataFrame] = {}
    wb_metadata: pd.DataFrame | None = None

    for dataset_name, spec in WORLD_BANK_INDICATORS.items():
        raw_data, metadata = read_world_bank_zip(http, spec["indicator"])
        if wb_metadata is None:
            wb_metadata = metadata

        if wb_metadata is None:
            raise RuntimeError("World Bank metadata could not be loaded.")

        if "country_reference" not in wb_tables:
            wb_tables["country_reference"] = build_world_bank_country_reference(wb_metadata)

        wb_tables[dataset_name] = build_world_bank_indicator_table(
            raw_data,
            wb_tables["country_reference"],
            spec["value_column"],
        )

    un_urbanization = build_un_urbanization(http)

    owid_tables: dict[str, pd.DataFrame] = {}
    for dataset_name, spec in OWID_SOURCES.items():
        owid_tables[dataset_name] = build_owid_table(
            http,
            slug=spec["slug"],
            source_column=spec["source_column"],
            value_column=spec["value_column"],
            min_year=spec["min_year"],
        )

    country_reference = add_missing_country_rows(
        wb_tables["country_reference"],
        [("un", un_urbanization), *[(name, table) for name, table in owid_tables.items()]],
    )

    wb_tables["country_reference"] = country_reference
    for dataset_name, frame in wb_tables.items():
        if dataset_name == "country_reference":
            continue
        wb_tables[dataset_name] = frame[frame["country_code"].isin(country_reference["country_code"])].copy()

    un_urbanization = un_urbanization[un_urbanization["country_code"].isin(country_reference["country_code"])].copy()
    for dataset_name, frame in owid_tables.items():
        owid_tables[dataset_name] = frame[frame["country_code"].isin(country_reference["country_code"])].copy()

    write_csv(country_reference, "country_reference.csv")
    write_csv(wb_tables["wb_urban_population"], "wb_urban_population.csv")
    write_csv(wb_tables["wb_total_population"], "wb_total_population.csv")
    write_csv(wb_tables["wb_population_density"], "wb_population_density.csv")
    write_csv(wb_tables["wb_rail_lines"], "wb_rail_lines.csv")
    write_csv(un_urbanization, "un_urbanization_rate.csv")
    write_csv(owid_tables["owid_registered_vehicles"], "owid_registered_vehicles.csv")
    write_csv(owid_tables["owid_rail_passenger_km"], "owid_rail_passenger_km.csv")
    write_csv(owid_tables["owid_road_passenger_km"], "owid_road_passenger_km.csv")
    write_csv(owid_tables["owid_urban_land_area"], "owid_urban_land_area.csv")

    manifest = {
        "generated_at_utc": pd.Timestamp.utcnow().isoformat(),
        "outputs": {
            "country_reference.csv": {
                "rows": int(len(country_reference)),
                "description": "Canonical country and area reference used to align the pipeline.",
            },
            "wb_urban_population.csv": {
                "rows": int(len(wb_tables["wb_urban_population"])),
                **WORLD_BANK_INDICATORS["wb_urban_population"],
            },
            "wb_total_population.csv": {
                "rows": int(len(wb_tables["wb_total_population"])),
                **WORLD_BANK_INDICATORS["wb_total_population"],
            },
            "wb_population_density.csv": {
                "rows": int(len(wb_tables["wb_population_density"])),
                **WORLD_BANK_INDICATORS["wb_population_density"],
            },
            "wb_rail_lines.csv": {
                "rows": int(len(wb_tables["wb_rail_lines"])),
                **WORLD_BANK_INDICATORS["wb_rail_lines"],
            },
            "un_urbanization_rate.csv": {
                "rows": int(len(un_urbanization)),
                "description": UN_SOURCE["description"],
                "source_url": UN_SOURCE["url"],
                "sheet": UN_SOURCE["sheet"],
            },
            "owid_registered_vehicles.csv": {
                "rows": int(len(owid_tables["owid_registered_vehicles"])),
                "source_url": f"https://ourworldindata.org/grapher/{OWID_SOURCES['owid_registered_vehicles']['slug']}.csv?v=1&csvType=full&useColumnShortNames=false",
                "description": OWID_SOURCES["owid_registered_vehicles"]["description"],
            },
            "owid_rail_passenger_km.csv": {
                "rows": int(len(owid_tables["owid_rail_passenger_km"])),
                "source_url": f"https://ourworldindata.org/grapher/{OWID_SOURCES['owid_rail_passenger_km']['slug']}.csv?v=1&csvType=full&useColumnShortNames=false",
                "description": OWID_SOURCES["owid_rail_passenger_km"]["description"],
            },
            "owid_road_passenger_km.csv": {
                "rows": int(len(owid_tables["owid_road_passenger_km"])),
                "source_url": f"https://ourworldindata.org/grapher/{OWID_SOURCES['owid_road_passenger_km']['slug']}.csv?v=1&csvType=full&useColumnShortNames=false",
                "description": OWID_SOURCES["owid_road_passenger_km"]["description"],
            },
            "owid_urban_land_area.csv": {
                "rows": int(len(owid_tables["owid_urban_land_area"])),
                "source_url": f"https://ourworldindata.org/grapher/{OWID_SOURCES['owid_urban_land_area']['slug']}.csv?v=1&csvType=full&useColumnShortNames=false",
                "description": OWID_SOURCES["owid_urban_land_area"]["description"],
            },
        },
    }

    with (SEED_DIR / "source_manifest.yml").open("w", encoding="utf-8") as manifest_file:
        yaml.safe_dump(manifest, manifest_file, sort_keys=False, allow_unicode=False)

    summary = {
        "country_reference_rows": int(len(country_reference)),
        "urban_population_rows": int(len(wb_tables["wb_urban_population"])),
        "total_population_rows": int(len(wb_tables["wb_total_population"])),
        "population_density_rows": int(len(wb_tables["wb_population_density"])),
        "rail_lines_rows": int(len(wb_tables["wb_rail_lines"])),
        "urbanization_rows": int(len(un_urbanization)),
    }
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
