# /// script
# requires-python = ">=3.11"
# dependencies = ["requests", "shapely>=2.1"]
# ///
"""Frazioni e paesi dei capoluoghi da OpenStreetMap (Overpass), come punti con il nome.

Servono a `build_neighborhoods` per dividere campagna e laguna: ogni frazione (place=village)
o paese (place=town, es. Mestre e Lido) che cade fuori dai quartieri disegnati diventa il seme
di una cella. Anche il nodo del capoluogo è un seme, col nome della città: senza, il centro
prendeva il nome della frazione più vicina (Campobasso → "Santo Stefano"). Le isole no: Murano da sola ne ha sette e la spezzerebbero.
Una sola richiesta per tutta Italia (118 richieste per città sovraccaricano il server pubblico),
poi ogni punto va al capoluogo il cui comune (da `raw/<slug>.json`) lo contiene.
Scrive `raw/places/<slug>.json`.

Uso: uv run fetch_places.py
"""
import json

import shapely

from fetch import RAW, overpass

PLACES = RAW / "places"
QUERY = """[out:json][timeout:600];
area["ISO3166-1"="IT"][admin_level=2]->.it;
node(area.it)["place"~"^(town|village)$"]["name"];
out;"""


def comune(data: dict):
    """Area del comune dalle linee del confine OSM, nodate come in `build_neighborhoods`."""
    lines = [shapely.LineString([(p["lon"], p["lat"]) for p in m["geometry"]])
             for e in data["elements"]
             if e["type"] == "relation" and e.get("tags", {}).get("admin_level") == "8"
             for m in e.get("members", []) if m["type"] == "way" and len(m.get("geometry", [])) >= 2]
    return shapely.make_valid(shapely.build_area(shapely.node(shapely.MultiLineString(lines))))


def main() -> None:
    PLACES.mkdir(exist_ok=True)
    nodes = overpass(QUERY)["elements"]
    print(f"Italia: {len(nodes)} frazioni e paesi", flush=True)
    lon = [n["lon"] for n in nodes]
    lat = [n["lat"] for n in nodes]
    ids = [json.loads(f.read_text())["capital"]["id"] for f in RAW.glob("*.json")]
    capitals = {n["id"]: n for n in overpass(f"[out:json];node(id:{','.join(map(str, ids))});out;")["elements"]}
    for f in sorted(RAW.glob("*.json")):
        data = json.loads(f.read_text())
        inside = [n for n, ok in zip(nodes, shapely.contains_xy(comune(data), lon, lat)) if ok]
        capital = capitals[data["capital"]["id"]]
        inside.append({**capital, "tags": {"place": "city", "name": data["capital"]["name"]}})
        (PLACES / f.name).write_text(json.dumps({"capital": data["capital"], "elements": inside}))
        print(f"{data['capital']['name']}: {len(inside)}")


if __name__ == "__main__":
    main()
