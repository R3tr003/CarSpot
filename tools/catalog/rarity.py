"""Rarità decisa per ogni versione del catalogo (decisione utente 2026-11-12).

La rarità è un dato del catalogo (`car_variants.rarity`, campo `rarity` dello snapshot): app e
server la leggono, nessuno la ricalcola. Questo modulo la riempie con le regole di `RarityEngine`
(elenchi letti dal sorgente Swift, così le regole stanno in un posto solo), più le correzioni a
mano di `curated/rarity_overrides.csv` (variant_id, rarity, note), che vincono sempre.

    python3 -I tools/catalog/rarity.py            # aggiunge `rarity` allo snapshot dell'app e
                                                  # scrive out/rarity_review.csv e out/seed_rarity.sql
`export.py` usa `assign()` a ogni nuovo export.
"""
import csv
import json
import re
import sys
import unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # solo i moduli della pipeline
from catalog_common import OUT, ROOT

APP = ROOT.parent.parent / "CarSpot"
ENGINE = APP / "Services" / "Recognition" / "RarityEngine.swift"
SNAPSHOT = APP / "Services" / "Catalog" / "Resources" / "catalog-snapshot.json"
OVERRIDES = ROOT / "curated" / "rarity_overrides.csv"
LEVELS = ["Comune", "Rara", "Epica", "Leggendaria"]


def swift_set(source: str, name: str) -> list[str]:
    body = re.search(r"static let " + name + r": Set<String> = \[(.*?)\]", source, re.S).group(1)
    return re.findall(r'"([^"]+)"', re.sub(r"//.*", "", body))


_SRC = ENGINE.read_text(encoding="utf-8")
HYPER, EXOTIC, PREMIUM = (swift_set(_SRC, n) for n in ("hyperMakes", "exoticMakes", "premiumMakes"))
LEGENDARY, EPIC, RARE = (swift_set(_SRC, n) for n in ("legendaryModels", "epicModels", "rareModels"))


def norm(s: str) -> str:
    """Come `CatalogText.normalize`: minuscole, senza accenti, - e _ come spazi."""
    s = unicodedata.normalize("NFKD", s.lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return " ".join("".join(" " if c in "-_" else c for c in s).split())


def assess(make: str, name: str, year: int | None, details: dict | None) -> tuple[str, str]:
    """(rarità, motivo) con le regole di `RarityEngine.assess`."""
    mk = norm(make)
    text = f" {mk} {norm(name)} "
    rank, why = 0, []

    def lift(r: int, reason: str) -> None:
        nonlocal rank
        if r > rank:
            rank = r
        if r > 0:
            why.append(reason)

    def is_make(keys: list[str]) -> bool:
        return any(mk == k or mk.startswith(k + " ") for k in keys)

    def has(keys: list[str]) -> str | None:
        return next((k for k in keys if f" {k} " in text), None)

    if is_make(HYPER): lift(3, "marca hypercar")
    elif is_make(EXOTIC): lift(2, "marca esotica")
    elif is_make(PREMIUM): lift(1, "marca premium")
    if (k := has(LEGENDARY)): lift(3, f"iconica '{k}'")
    elif (k := has(EPIC)): lift(2, f"sportiva '{k}'")
    elif (k := has(RARE)): lift(1, f"modello '{k}'")
    if details:
        price, units = details.get("priceEurFrom"), details.get("unitsBuilt")
        if price:
            if price >= 1_000_000: lift(3, "prezzo ≥ 1 Mln €")
            elif price >= 150_000: lift(2, "prezzo ≥ 150k €")
            elif price >= 80_000: lift(1, "prezzo ≥ 80k €")
        if units and units > 0:
            if units <= 1_000: lift(3, "≤ 1000 esemplari")
            elif units <= 10_000: lift(2, "≤ 10.000 esemplari")
            elif units <= 50_000: lift(1, "≤ 50.000 esemplari")
        if details.get("segment") in ("S", "F"): lift(1, f"segmento {details['segment']}")
    if year is not None and year < 1960:
        rank = min(rank + 2, 3); why.append(f"epoca {year} (+2)")
    elif year is not None and year <= 1986:
        rank = min(rank + 1, 3); why.append(f"epoca {year} (+1)")
    return LEVELS[rank], ", ".join(why) or "comune per strada"


def overrides() -> dict[str, tuple[str, str]]:
    if not OVERRIDES.exists():
        return {}
    with OVERRIDES.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    bad = [r for r in rows if r["rarity"] not in LEVELS]
    assert not bad, f"rarità non valide in {OVERRIDES.name}: {bad}"
    return {r["variant_id"]: (r["rarity"], "a mano: " + (r.get("note") or "")) for r in rows}


def assign(makes: list[dict], models: list[dict], variants: list[dict],
           details: list[dict]) -> dict[str, tuple[str, str]]:
    """variant_id -> (rarità, motivo). Anno = metà produzione (versione, poi modello), come l'app."""
    make_name = {m["id"]: m["name"] for m in makes}
    model_by_id = {m["id"]: m for m in models}
    det = {d["modelId"]: d for d in details}
    manual = overrides()
    result = {}
    for v in variants:
        m = model_by_id[v["modelId"]]
        start = v.get("yearStart") or m.get("yearStart")
        end = v.get("yearEnd") or m.get("yearEnd")
        year = (start + end) // 2 if start and end else None
        result[v["id"]] = manual.get(v["id"]) or assess(make_name[m["makeId"]], v["name"], year, det.get(m["id"]))
    return result


def self_check() -> None:
    assert assess("Ferrari", "250 GTO", 1963, None)[0] == "Leggendaria"
    assert assess("Fiat", "Panda", None, None)[0] == "Comune"
    assert assess("Mercedes-Benz", "Classe G", None, None)[0] == "Rara"
    assert assess("Mercedes-Benz", "AMG G 63", None, None)[0] == "Epica"
    assert assess("Fiat", "500", 1966, None)[0] == "Rara"
    assert assess("Rimac Automobili", "Nevera", None, None)[0] == "Leggendaria"


def main() -> None:
    self_check()
    snap = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
    rarity = assign(snap["makes"], snap["models"], snap["variants"], snap.get("details") or [])
    # Solo il campo nuovo: il resto dello snapshot resta identico.
    for v in snap["variants"]:
        v["rarity"] = rarity[v["id"]][0]
    SNAPSHOT.write_text(json.dumps(snap, ensure_ascii=False, separators=(",", ":"), sort_keys=True),
                        encoding="utf-8")

    make_name = {m["id"]: m["name"] for m in snap["makes"]}
    model_by_id = {m["id"]: m for m in snap["models"]}
    rows = sorted(snap["variants"], key=lambda v: (-LEVELS.index(rarity[v["id"]][0]),
                                                   make_name[model_by_id[v["modelId"]]["makeId"]], v["name"]))
    with (OUT / "rarity_review.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["rarity", "make", "model", "variant", "variant_id", "reason"])
        for v in rows:
            m = model_by_id[v["modelId"]]
            w.writerow([rarity[v["id"]][0], make_name[m["makeId"]], m["name"], v["name"], v["id"], rarity[v["id"]][1]])
    values = ",\n".join(f"('{vid}', '{r}')" for vid, (r, _) in sorted(rarity.items()))
    (OUT / "seed_rarity.sql").write_text(
        "update public.car_variants v set rarity = x.rarity\n"
        f"from (values\n{values}\n) as x(id, rarity)\nwhere v.id = x.id;\n", encoding="utf-8")
    counts = {lvl: sum(1 for r, _ in rarity.values() if r == lvl) for lvl in LEVELS}
    print(f"rarità di {len(rarity)} versioni: {counts} · out/rarity_review.csv · out/seed_rarity.sql")


if __name__ == "__main__":
    sys.exit(main())
