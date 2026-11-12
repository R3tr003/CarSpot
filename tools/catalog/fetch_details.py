"""Schede dei modelli, passo A: fatti da Wikidata (CC0) per i modelli più popolari.

Per ogni modello del catalogo prende gli item Wikidata già abbinati (`wikidata` in catalog.json: il
modello "ombrello" e le sue generazioni) con l'API delle entità (50 per chiamata, con unità e
qualificatori), poi le etichette di motori, designer, luoghi e unità.
Uscita: out/details_facts.json = {model_id: {...fatti...}}, cache grezza in out/details_entities.json.

    python3 -I tools/catalog/fetch_details.py --top 500
"""
import argparse
import json
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # solo i moduli della pipeline
from catalog_common import CURATED, OUT, http_get, normalize, read_json, write_json

API = "https://www.wikidata.org/w/api.php"
CACHE = OUT / "details_entities.json"

# Unità → fattore verso l'unità della colonna (per etichetta inglese, così non servono i qid).
POWER = {"kilowatt": 1.0, "watt": 0.001, "megawatt": 1000.0, "horsepower": 0.7457,
         "metric horsepower": 0.7355, "mechanical horsepower": 0.7457, "brake horsepower": 0.7457,
         "pferdestärke": 0.7355, "cheval-vapeur": 0.7355}
MASS = {"kilogram": 1.0, "tonne": 1000.0, "pound": 0.4536, "gram": 0.001}
LENGTH = {"millimetre": 1.0, "centimetre": 10.0, "metre": 1000.0, "inch": 25.4, "foot": 304.8}
SPEED = {"kilometre per hour": 1.0, "mile per hour": 1.609, "metre per second": 3.6}

# Motori / fonte di energia (P516, P618) → alimentazione della colonna `powertrains`.
POWERTRAIN_WORDS = [("plug-in", "plug_in_hybrid"), ("hybrid", "hybrid"), ("diesel", "diesel"),
                    ("petrol", "petrol"), ("gasoline", "petrol"), ("otto engine", "petrol"),
                    ("electric", "electric"),
                    ("electricity", "electric"), ("battery", "electric"), ("hydrogen", "hydrogen"),
                    ("fuel cell", "hydrogen"), ("liquefied petroleum", "lpg"), ("autogas", "lpg"),
                    ("compressed natural gas", "cng"), ("natural gas", "cng"), ("wankel", "petrol"),
                    ("boxer engine", "petrol"), ("v8", "petrol"), ("v12", "petrol"), ("v6", "petrol")]


def fetch_entities(ids: list[str], cache: dict, props: str = "claims|labels") -> None:
    todo = sorted({q for q in ids if q not in cache})
    for i in range(0, len(todo), 50):
        chunk = todo[i:i + 50]
        data = json.loads(http_get(API, {"action": "wbgetentities", "ids": "|".join(chunk), "props": props,
                                         "languages": "en|it", "format": "json"}))
        for q, e in data.get("entities", {}).items():
            cache[q] = {"labels": {k: v["value"] for k, v in e.get("labels", {}).items()},
                        "claims": e.get("claims", {})}
        print(f"  entità {min(i + 50, len(todo))}/{len(todo)}", flush=True)
        time.sleep(0.3)


def values(e: dict, prop: str) -> list:
    """Valori del claim (salta i deprecati e i "nessun valore")."""
    out = []
    for c in e["claims"].get(prop, []):
        if c.get("rank") == "deprecated":
            continue
        dv = c["mainsnak"].get("datavalue")
        if dv:
            out.append(dv["value"])
    return out


def item_ids(e: dict, prop: str) -> list[str]:
    return [v["id"] for v in values(e, prop) if isinstance(v, dict) and "id" in v]


def quantities(e: dict, prop: str, table: dict, cache: dict) -> list[float]:
    out = []
    for v in values(e, prop):
        if not isinstance(v, dict) or "amount" not in v:
            continue
        unit = v.get("unit", "1").rsplit("/", 1)[-1]
        name = cache.get(unit, {}).get("labels", {}).get("en", "").lower()
        if name in table:
            out.append(float(v["amount"]) * table[name])
    return out


def year(e: dict, *props: str) -> int | None:
    for p in props:
        for v in values(e, p):
            if isinstance(v, dict) and (t := v.get("time")) and not t.startswith("-"):
                y = int(t.lstrip("+")[:4])
                if 1880 <= y <= 2100:
                    return y
    return None


def label(e: dict) -> str:
    return e["labels"].get("en") or e["labels"].get("it") or ""


def generation_name(full: str, make: str, model: str) -> str:
    """"Volkswagen Golf Mk8" → "Mk8"; se non resta niente, il nome intero."""
    t = full
    for prefix in (make, model):
        if normalize(t).startswith(normalize(prefix) + " "):
            t = t[len(prefix):].strip(" -–(")
    t = t.strip(" ()")
    return t or full


def facts_for(model: dict, make: str, cache: dict) -> dict:
    items = [(q, cache[q]) for q in model["wikidata"] if q in cache]
    full = normalize(f"{make} {model['name']}")
    # Ombrello: il nome uguale a "marca modello", altrimenti quello con P527 (ha parti), altrimenti il primo.
    umbrella = next((q for q, e in items if normalize(label(e)) == full), None) \
        or next((q for q, e in items if item_ids(e, "P527")), None) or (items[0][0] if items else None)
    # Vero ombrello: vale per tutto il modello. Il primo item di ripiego può essere una generazione.
    whole_model = umbrella if len(items) == 1 or any(
        q == umbrella and (normalize(label(e)) == full or item_ids(e, "P527")) for q, e in items) else None

    sources: dict[str, list[str]] = {}  # campo → item da cui viene
    out: dict = {"wikidata": [q for q, _ in items], "umbrella": umbrella, "field_sources": sources}

    def collect(prop, table):
        vals = []
        for q, e in items:
            if (vs := quantities(e, prop, table, cache)):
                vals.append((year(e, "P580", "P571", "P5204"), vs, q))
        return vals

    if (p := collect("P2109", POWER)):
        kw = [x for _, vs, _ in p for x in vs if 3 <= x <= 1500]
        if kw:
            out["power_kw_min"], out["power_kw_max"] = round(min(kw)), round(max(kw))
            sources["power_kw_min"] = sources["power_kw_max"] = [q for _, _, q in p]
    # Peso e lunghezza: quelli dell'item più recente (la scheda mostra un numero solo). Con l'anno:
    # row_for li tiene solo se quell'item è davvero l'ultima generazione del modello.
    for key, prop, table, lo, hi in (("weight_kg", "P2067", MASS, 400, 4000),
                                     ("length_mm", "P2043", LENGTH, 2000, 7000)):
        vals = [(y, v, q) for y, vs, q in collect(prop, table) for v in vs if lo <= v <= hi]
        if vals:
            y, v, q = max(vals, key=lambda t: (t[0] or 0, t[1]))
            out[key], out[f"{key}_year"] = round(v), y
            sources[key] = [q]
    if (s := [(v, q) for _, vs, q in collect("P2052", SPEED) for v in vs if 50 <= v <= 500]):
        v, q = max(s)
        out["top_speed_kmh"] = round(v)
        sources["top_speed_kmh"] = [q]
    seats = []
    for q, e in items:
        for v in values(e, "P1083"):
            if isinstance(v, dict) and "amount" in v and 1 <= float(v["amount"]) <= 9:
                seats.append((int(float(v["amount"])), q))
    if seats:
        out["seats"], q = max(seats)
        sources["seats"] = [q]
    # Solo dall'ombrello: il dato di una generazione (Panda 2003: 2,1 milioni) non è il totale del modello.
    units = [(int(float(v["amount"])), q) for q, e in items if q == whole_model for v in values(e, "P1092")
             if isinstance(v, dict) and "amount" in v and float(v["amount"]) >= 1]
    if units:
        out["units_built"], q = max(units)
        sources["units_built"] = [q]

    order = [umbrella] + [q for q, _ in items if q != umbrella] if umbrella else []
    designers = []
    for q in order:
        for d in item_ids(cache[q], "P287"):
            name = label(cache.get(d, {"labels": {}}))
            if name and name not in designers:
                designers.append(name)
    if designers:
        text = ", ".join(designers[:2])
        if len(text) <= 120:
            out["designer"] = text
    countries = []
    for q, e in items:
        for place in item_ids(e, "P1071"):
            for c in [place] + item_ids(cache.get(place, {"claims": {}}), "P17"):
                for iso in values(cache.get(c, {"claims": {}}), "P297"):
                    if isinstance(iso, str) and iso.upper() not in countries:
                        countries.append(iso.upper())
                    break
    if countries:
        out["built_in"] = countries
        sources["built_in"] = [q for q, e in items if item_ids(e, "P1071")]
    power = []
    for q, e in items:
        for ref in item_ids(e, "P516") + item_ids(e, "P618"):
            name = label(cache.get(ref, {"labels": {}})).lower()
            for word, kind in POWERTRAIN_WORDS:
                if word in name:
                    if kind not in power:
                        power.append(kind)
                    break
    if power:
        out["powertrains"] = power

    gens = []
    for q, e in items:
        if q == umbrella:
            continue
        start = year(e, "P580", "P571", "P5204", "P729")
        if not start:
            continue  # versioni di carrozzeria (Golf R, Variant) senza date: non sono generazioni
        gens.append({"name": generation_name(label(e), make, model["name"]), "code": None,
                     "yearStart": start, "yearEnd": year(e, "P582", "P576", "P730", "P2669"),
                     "wikidata": q})
    gens.sort(key=lambda g: (g["yearStart"], g["name"]))
    if gens:
        out["generations"] = gens
    out["labels"] = {q: label(e) for q, e in items}
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--top", type=int, default=500)
    args = ap.parse_args()
    # Modelli sotto il taglio ma che servono: foto di prova, smart, auto moderne di strada.
    extra = set((CURATED / "details_extra.txt").read_text().split())
    cat = read_json(OUT / "catalog.json")
    make_name = {m["id"]: m["name"] for m in cat["makes"]}
    ranked = sorted(cat["models"], key=lambda m: (-m["popularity"], m["id"]))
    chosen = ranked[:args.top] + [m for m in ranked[args.top:] if m["id"] in extra]

    cache = read_json(CACHE) if CACHE.exists() else {}
    print(f"{len(chosen)} modelli", flush=True)
    fetch_entities([q for m in chosen for q in m["wikidata"]], cache)
    # Secondo giro: motori, designer, luoghi, unità; terzo: paesi dei luoghi.
    refs = set()
    for m in chosen:
        for q in m["wikidata"]:
            e = cache.get(q)
            if not e:
                continue
            for p in ("P516", "P618", "P287", "P1071"):
                refs.update(item_ids(e, p))
            for p in ("P2109", "P2067", "P2043", "P2052"):
                for v in values(e, p):
                    if isinstance(v, dict) and v.get("unit", "1") != "1":
                        refs.add(v["unit"].rsplit("/", 1)[-1])
    fetch_entities(sorted(refs), cache)
    places = {c for q in refs if q in cache for c in item_ids(cache[q], "P17")}
    fetch_entities(sorted(places), cache)
    write_json(CACHE, cache)

    facts = {m["id"]: facts_for(m, make_name[m["makeId"]], cache) for m in chosen}
    write_json(OUT / "details_facts.json", facts)
    for key in ("power_kw_min", "weight_kg", "length_mm", "top_speed_kmh", "seats", "units_built",
                "designer", "built_in", "powertrains", "generations"):
        print(f"  {key}: {sum(1 for f in facts.values() if key in f)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
