#!/usr/bin/env python3
"""Carica su Supabase i dati grezzi di `raw/` e costruisce i quartieri di ogni città.

Per città: `import_neighborhood_raw` (righe grezze: OSM da fetch.py, frazioni e isole da
fetch_places.py, confini ufficiali da official.py) poi `build_neighborhoods` (scrive
`public.neighborhoods`). Le funzioni sono riservate alla service role: la chiave si legge da
SUPABASE_SERVICE_ROLE_KEY, mai da file del repo.

Uso: SUPABASE_SERVICE_ROLE_KEY=... python3 load.py [--dry-run] [slug ...]
"""
import json
import os
import pathlib
import sys

import requests

URL = "https://rdezjqbxqekteextolvh.supabase.co/rest/v1/rpc"
RAW = pathlib.Path(__file__).parent / "raw"


def line(geometry: list[dict]) -> list[list[float]]:
    # 7 decimali come OSM: a 6 alcuni confini si incrociano e l'area non si chiude più.
    return [[round(p["lon"], 7), round(p["lat"], 7)] for p in geometry]


def rows(data: dict) -> list[dict]:
    """Elementi Overpass → righe {kind, place, name, ref, geometry GeoJSON}."""
    out = []
    for e in data["elements"]:
        tags = e.get("tags", {})
        ref = f"osm:{e['type']}/{e['id']}"
        if e["type"] == "node":
            geometry = {"type": "Point", "coordinates": [round(e["lon"], 6), round(e["lat"], 6)]}
            kind = "point"
        elif e["type"] == "way":
            if len(e.get("geometry", [])) < 4:
                continue
            geometry = {"type": "LineString", "coordinates": line(e["geometry"])}
            kind = "area"
        else:
            lines = [line(m["geometry"]) for m in e.get("members", [])
                     if m["type"] == "way" and len(m.get("geometry", [])) >= 2]
            if not lines:
                continue
            geometry = {"type": "MultiLineString", "coordinates": lines}
            level = tags.get("admin_level")
            if tags.get("boundary") == "administrative" and level in ("8", "9", "10"):
                kind = "comune" if level == "8" else f"admin{level}"
            else:
                kind = "area"
        out.append({"kind": kind, "place": tags.get("place"), "name": tags.get("name"),
                     "ref": ref, "geometry": geometry})
    return out


def place_rows(slug: str) -> list[dict]:
    """Frazioni, paesi e centro del capoluogo (raw/places, place=town|village|city) → punti."""
    f = RAW / "places" / f"{slug}.json"
    if not f.exists():
        return []
    out = []
    for e in json.loads(f.read_text())["elements"]:
        name = e.get("tags", {}).get("name")
        if e["type"] != "node" or e["tags"].get("place") not in ("town", "village", "city") or not name:
            continue
        p = e
        out.append({"kind": "point", "place": e["tags"]["place"], "name": name,
                    "ref": f"osm:{e['type']}/{e['id']}",
                    "geometry": {"type": "Point", "coordinates": [round(p["lon"], 5), round(p["lat"], 5)]}})
    return out


def official_rows(slug: str) -> list[dict]:
    f = RAW / "ufficiale" / f"{slug}.json"
    return json.loads(f.read_text())["rows"] if f.exists() else []



def rpc(name: str, body: dict, key: str) -> object:
    headers = {"apikey": key}
    # Chiave vecchia (JWT service_role) anche come Bearer; quella nuova (sb_secret_…) solo apikey.
    if key.startswith("eyJ"):
        headers["Authorization"] = f"Bearer {key}"
    r = requests.post(f"{URL}/{name}", json=body, timeout=300, headers=headers)
    if r.status_code >= 300:
        raise RuntimeError(f"{name}: {r.status_code} {r.text[:300]}")
    return r.json()


def main() -> None:
    args = [a for a in sys.argv[1:] if a != "--dry-run"]
    dry = "--dry-run" in sys.argv
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not dry and not key:
        sys.exit("Manca SUPABASE_SERVICE_ROLE_KEY")
    files = sorted(RAW.glob("*.json"))
    if args:
        files = [f for f in files if f.stem in args]
    for f in files:
        data = json.loads(f.read_text())
        city = data["capital"]["name"]
        city_rows = rows(data) + place_rows(f.stem) + official_rows(f.stem)
        kinds = {}
        for r in city_rows:
            kinds[r["kind"]] = kinds.get(r["kind"], 0) + 1
        if dry:
            print(f"{city}: {kinds}")
            continue
        try:
            rpc("import_neighborhood_raw", {"p_city": city, "p_rows": city_rows}, key)
            source = rpc("build_neighborhoods", {"p_city": city}, key)
            print(f"{city}: {source}", flush=True)
        except RuntimeError as error:
            print(f"{city}: ERRORE {error}", flush=True)


if __name__ == "__main__":
    main()
