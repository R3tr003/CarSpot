#!/usr/bin/env python3
"""Scarica da OpenStreetMap (Overpass) i confini dei quartieri dei capoluoghi italiani.

Per ogni capoluogo (place con capital=2|4|6) salva in `raw/<città>.json` il comune
(admin_level 8) e le sue suddivisioni candidate:
  - admin_level 9 e 10 (circoscrizioni/municipi e quartieri amministrativi);
  - place=suburb|quarter|neighbourhood disegnati come aree o solo come punti (nome).
La scelta del livello giusto per città la fa `build.py`. Deterministico, riprendibile:
le città già scaricate si saltano.

Uso: python3 fetch.py [Nome città ...]   (senza nomi: tutti i capoluoghi)
"""
import json
import pathlib
import sys
import time

import requests

OVERPASS = "https://overpass-api.de/api/interpreter"
HEADERS = {"User-Agent": "carspot-tools/1.0"}
RAW = pathlib.Path(__file__).parent / "raw"


def overpass(query: str) -> dict:
    for attempt in range(4):
        r = requests.post(OVERPASS, data={"data": query}, headers=HEADERS, timeout=300)
        if r.status_code == 200:
            return r.json()
        # 429/504: server occupato, si riprova con attesa crescente.
        time.sleep(20 * (attempt + 1))
    r.raise_for_status()
    return {}


# Capoluoghi senza il tag `capital` giusto in OSM (Roma ha quello di capitale dello Stato).
EXTRA = ["Roma", "Verbania", "Lanusei", "Sanluri"]


def capitals() -> list[dict]:
    names = "|".join(EXTRA)
    q = f"""[out:json][timeout:120];
area["ISO3166-1"="IT"][admin_level=2]->.it;
(
  node["place"~"^(city|town)$"]["capital"~"^(2|4|6)$"](area.it);
  node["place"~"^(city|town|village)$"]["name"~"(^|/ ?)({names})$"](area.it);
);
out tags;"""
    nodes = overpass(q)["elements"]
    # Un nodo per nome: per gli EXTRA vince quello di grado più alto (city > town > village).
    rank = {"city": 0, "town": 1, "village": 2}
    best: dict[str, dict] = {}
    for n in sorted(nodes, key=lambda n: rank.get(n["tags"].get("place"), 3)):
        best.setdefault(n["tags"].get("name", str(n["id"])), n)
    return list(best.values())


def city_query(node_id: int) -> str:
    # Il comune che contiene il nodo del capoluogo, poi le suddivisioni dentro il comune.
    return f"""[out:json][timeout:240];
node({node_id});
is_in->.a;
area.a["boundary"="administrative"]["admin_level"="8"]->.c;
rel(pivot.c)->.city;
(
  .city;
  rel(area.c)["boundary"="administrative"]["admin_level"~"^(9|10)$"];
  rel(area.c)["place"~"^(suburb|quarter|neighbourhood)$"];
  way(area.c)["place"~"^(suburb|quarter|neighbourhood)$"];
  node(area.c)["place"~"^(suburb|quarter|neighbourhood)$"];
);
out geom;"""


def slug(name: str) -> str:
    return "".join(c if c.isalnum() else "_" for c in name.lower()).strip("_")


def main() -> None:
    RAW.mkdir(exist_ok=True)
    wanted = set(sys.argv[1:])
    nodes = capitals()
    if wanted:
        nodes = [n for n in nodes if n["tags"].get("name") in wanted]
    for node in sorted(nodes, key=lambda n: n["tags"].get("name", "")):
        name = node["tags"].get("name", str(node["id"]))
        out = RAW / f"{slug(name)}.json"
        if out.exists():
            continue
        data = overpass(city_query(node["id"]))
        data["capital"] = {"id": node["id"], "name": name, "tags": node["tags"]}
        out.write_text(json.dumps(data))
        print(f"{name}: {len(data['elements'])} elementi", flush=True)
        time.sleep(5)  # gentili con il server pubblico


if __name__ == "__main__":
    main()
