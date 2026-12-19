# /// script
# requires-python = ">=3.11"
# dependencies = ["geopandas>=1.0", "pyogrio", "shapely>=2.1"]
# ///
"""Confini ufficiali dei quartieri (fonti e licenze in SOURCES.md).

Legge gli archivi in `raw/ufficiale/` e scrive `raw/ufficiale/<slug>.json` con le righe
`kind = 'ufficiale'` che `load.py` aggiunge a quelle di OpenStreetMap.
- ISTAT, aree sub-comunali 2021: per città il livello che un abitante chiama "quartiere".
- Comune di Torino, quartieri: nomi più naturali delle zone statistiche ISTAT.
Deterministico: stessi archivi → stesso output.

Uso: uv run official.py
"""
import json
import pathlib
import re

import geopandas as gpd
import shapely

HERE = pathlib.Path(__file__).parent
OUT = HERE / "raw/ufficiale"
ISTAT = OUT / "istat/ASC_21.zip"
TORINO = OUT / "torino/quartieri.zip"

# Nome della città come in raw/<slug>.json → (codice ISTAT del comune, livello ASC).
ISTAT_CITIES = {
    "Milano": (15146, 2),         # 88 NIL
    "Roma": (58091, 2),           # 115 rioni, quartieri, suburbi e zone (i prefissi distinguono gli omonimi)
    "Napoli": (63049, 2),         # 30 quartieri
    "Bologna": (37006, 2),        # 18 zone (le 90 aree statistiche sono troppo minute)
    "Firenze": (48017, 2),        # 74 aree elementari (i 5 quartieri sono troppo grandi)
    "Genova": (10025, 2),         # 25 quartieri storici; le 71 unità urbanistiche li spezzano
    "Palermo": (82053, 2),        # 25 quartieri
    "Bari": (72006, 2),           # 17 quartieri
    "Verona": (23091, 2),         # 23 quartieri
    # Livello 1 con nomi veri (non "Circoscrizione 1").
    "Brescia": (17029, 1),
    "Casteddu/Cagliari": (92009, 1),
    "Parma": (34027, 1),
    "Cesena": (40007, 1),
    "Novara": (3106, 1),
    "Cuneo": (4078, 1),
    "Asti": (5005, 1),
    "Cremona": (19036, 1),
    "Pesaro": (41044, 1),
    "Lecce": (75035, 1),
    "Potenza": (76063, 1),
    "Aosta - Aoste": (7003, 1),
    "Alessandria": (6003, 1),
    "Viterbo": (56059, 1),
}

TOLERANCE_M = 12  # semplificazione: bordi condivisi restano uguali (coverage_simplify)

# ISTAT scrive alcuni accenti finali come apostrofo; elenco esplicito ("Pra'", "Tor De' Cenci" sono veri).
ACCENTS = {"Liberta'": "Libertà", "Pieta'": "Pietà", "Citta'": "Città"}


def clean(name: str) -> str:
    name = re.sub(r"\s+", " ", name).strip()
    for wrong, right in ACCENTS.items():
        name = re.sub(rf"\b{re.escape(wrong)}(?=\W|$)", right, name)
    return name


def slug(name: str) -> str:
    return "".join(c if c.isalnum() else "_" for c in name.lower()).strip("_")


def sources():
    """(città, GeoDataFrame con colonne name, ref, geometry in metri)."""
    layers = {lv: gpd.read_file(f"zip://{ISTAT}!ASC_Liv_{lv}_2021.shp", encoding="UTF-8") for lv in (1, 2)}
    for city, (code, lv) in ISTAT_CITIES.items():
        df = layers[lv][layers[lv].PRO_COM == code].sort_values(f"COD_ASC{lv}")
        yield city, gpd.GeoDataFrame({
            "name": df[f"DEN_ASC{lv}"].map(clean),
            "ref": [f"istat:asc2021/{lv}/{c}" for c in df[f"COD_ASC{lv}"]],
        }, geometry=df.geometry.values, crs=df.crs)
    df = gpd.read_file(f"zip://{TORINO}").sort_values("ID_QUART").to_crs(32632)
    yield "Torino", gpd.GeoDataFrame({
        "name": df.DENOM.map(clean),
        "ref": [f"torino:quartieri/{i}" for i in df.ID_QUART],
    }, geometry=df.geometry.values, crs=df.crs)


def main() -> None:
    for city, df in sources():
        assert len(df) >= 3, city
        dup = sorted({n for n in df.name if list(df.name).count(n) > 1})
        if dup:
            print(f"  {city}: nomi doppi {dup} (diventano un solo quartiere)")
        geoms = shapely.coverage_simplify(shapely.make_valid(df.geometry.values), TOLERANCE_M)
        assert shapely.coverage_is_valid(geoms, gap_width=0), f"{city}: sovrapposizioni"
        df = df.set_geometry(gpd.GeoSeries(geoms, index=df.index, crs=df.crs)).to_crs(4326)
        rows = []
        for name, ref, g in zip(df.name, df.ref, df.geometry):
            g = shapely.set_precision(shapely.force_2d(g), 1e-5)  # ~1 m; Torino ha anche la quota
            if not g.is_empty:
                rows.append({"kind": "ufficiale", "place": None, "name": name, "ref": ref,
                             "geometry": json.loads(shapely.to_geojson(g))})
        out = OUT / f"{slug(city)}.json"
        out.write_text(json.dumps({"city": city, "rows": rows}, ensure_ascii=False, separators=(",", ":")))
        print(f"{city}: {len(rows)} zone, {out.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
