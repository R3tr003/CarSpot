"""Schede dei modelli, passo B: lotti per i testi e righe finali di `car_model_details`.

    python3 -I tools/catalog/build_details.py prepare --size 50   # out/details_llm/in_NN.json
    # … i testi si scrivono in out/details_llm/out_NN.json (formato in WRITING_RULES) …
    python3 -I tools/catalog/build_details.py merge               # out/details_rows.json
    tools/catalog/upload-details.sh                               # carica le righe (chiave service role dagli appunti)
    python3 -I tools/catalog/build_details.py checksum            # md5 da confrontare col DB (vedi CHECK_SQL)

Regole: i numeri di Wikidata (CC0) vincono; le stime dei testi riempiono solo i buchi e rendono la
riga `estimated`. `verified` = almeno un numero da Wikidata e nessun numero stimato.
"""
import argparse
import csv
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # solo i moduli della pipeline
from catalog_common import CURATED, OUT, read_json, write_json

LLM = OUT / "details_llm"
WIKI = OUT / "details_wiki"
ROWS = OUT / "details_rows.json"
# Campi che ogni scheda deve avere (da fonte o stimati) e quelli che il passo wiki può citare.
REQUIRED = ["top_speed_kmh", "power_kw_min", "power_kw_max", "acceleration_s", "price_eur_from"]
WIKI_NUMBERS = REQUIRED + ["units_built"]
BODY_TYPES = {"utilitaria", "berlina", "station_wagon", "suv", "monovolume", "coupe", "cabrio",
              "sportiva", "pickup", "furgone"}

SEGMENTS = {"A", "B", "C", "D", "E", "F", "J", "M", "S"}
POWERTRAINS = ["petrol", "diesel", "hybrid", "plug_in_hybrid", "electric", "hydrogen", "lpg", "cng"]
# Campo → (minimo, massimo) come i check della migration 0016.
NUMBERS = {"power_kw_min": (1, 32767), "power_kw_max": (1, 32767), "top_speed_kmh": (50, 500),
           "acceleration_s": (1, 60), "length_mm": (2000, 7000), "weight_kg": (400, 4000),
           "seats": (1, 9), "price_eur_from": (1, 2_000_000_000), "units_built": (1, 2_000_000_000)}
TEXTS = {"description_it": 600, "description_en": 600, "fun_fact_it": 300, "fun_fact_en": 300,
         "visual_cues_en": 300}
COLUMNS = ["model_id", "segment", "powertrains", *NUMBERS, "designer", "built_in", "generations",
           *TEXTS, "sources", "data_quality"]  # stesso ordine della stampa dei conteggi


def prepare(args) -> None:
    cat = read_json(OUT / "catalog.json")
    facts = read_json(OUT / "details_facts.json")
    desc = read_json(OUT / "descriptions.json") if (OUT / "descriptions.json").exists() else {}
    make_name = {m["id"]: m["name"] for m in cat["makes"]}
    models = {m["id"]: m for m in cat["models"]}
    # Già assegnati a un lotto (scritto o in corso): non si riassegnano.
    done = {r["id"] for p in LLM.glob("in_*.json") for r in read_json(p)} if LLM.exists() else set()
    todo = sorted((mid for mid in facts if mid not in done), key=lambda i: (-models[i]["popularity"], i))
    LLM.mkdir(parents=True, exist_ok=True)
    start = max([int(p.stem[3:]) for p in LLM.glob("in_*.json")] + [0]) + 1
    for n, i in enumerate(range(0, len(todo), args.size), start):
        batch = []
        for mid in todo[i:i + args.size]:
            m, f = models[mid], facts[mid]
            known = {k: v for k, v in f.items() if k not in ("labels", "wikidata", "field_sources", "umbrella")
                     and not k.endswith("_year")}
            if "generations" in known:
                known["generations"] = [{k: v for k, v in g.items() if k != "wikidata"} for g in known["generations"]]
            batch.append({"id": mid, "make": make_name[m["makeId"]], "model": m["name"], "body": m["bodyType"],
                          "years": [m["yearStart"], m["yearEnd"]], "aliases": m["aliases"],
                          "wikidata_description": desc.get(f.get("umbrella") or "", None),
                          "wikidata_items": sorted(set(f.get("labels", {}).values())),
                          "wikidata_facts": known})
        write_json(LLM / f"in_{n:02d}.json", batch)
        print(f"in_{n:02d}.json: {len(batch)} modelli")


def prepare_wiki(args) -> None:
    """Lotti per il passo wiki (wiki_brief.md): tutti i modelli del catalogo, con le righe di prova."""
    cat = read_json(OUT / "catalog.json")
    facts = read_json(OUT / "details_facts.json")
    snippets = read_json(OUT / "wiki_snippets.json")
    texts = {t["id"]: t for p in LLM.glob("out_*.json") for t in read_json(p)}
    make_name = {m["id"]: m["name"] for m in cat["makes"]}
    WIKI.mkdir(parents=True, exist_ok=True)
    done = {r["id"] for p in WIKI.glob("in_*.json") for r in read_json(p)}
    todo = sorted((m for m in cat["models"] if m["id"] not in done), key=lambda m: (-m["popularity"], m["id"]))
    start = max([int(p.stem[3:]) for p in WIKI.glob("in_*.json")] + [0]) + 1
    for n, i in enumerate(range(0, len(todo), args.size), start):
        batch = []
        for m in todo[i:i + args.size]:
            f = facts.get(m["id"], {})
            t = texts.get(m["id"], {})
            batch.append({"id": m["id"], "make": make_name[m["makeId"]], "model": m["name"], "body": m["bodyType"],
                          "years": [m["yearStart"], m["yearEnd"]], "aliases": m["aliases"],
                          "current": {k: f[k] for k in [*WIKI_NUMBERS, "powertrains"] if f.get(k) is not None},
                          "needs_texts": not (t.get("description_it") and not t.get("skip")),
                          "evidence": [{"id": f"S{j}", "url": e["url"], "text": e["text"]}
                                       for j, e in enumerate(snippets.get(m["id"], []), 1)]})
        write_json(WIKI / f"in_{n:02d}.json", batch)
        print(f"in_{n:02d}.json: {len(batch)} modelli")


NUM = re.compile(r"\d+(?:[.,' ]\d{3})*(?:[.,]\d+)?")


def numbers_in(text: str) -> set[float]:
    """Tutti i modi di leggere i numeri di una citazione: "1.979" = 1979 o 1,979; "4,5" = 4.5."""
    out = set()
    text = re.sub(r'(\d)"(\d)', r"\1,\2", text)  # tabelle italiane: 8"1 = 8,1 secondi
    for raw in NUM.findall(text):
        for t in {raw.replace(" ", "").replace("'", "")}:
            for cand in (t.replace(".", "").replace(",", "."), t.replace(",", ""), t.replace(".", "").replace(",", "")):
                try:
                    out.add(float(cand))
                except ValueError:
                    pass
    for m in re.finditer(r"(\d+(?:[.,]\d+)?)\s*(?:Millionen|Million|milioni|million|Mio\.?)", text, re.IGNORECASE):
        out.add(float(m.group(1).replace(",", ".")) * 1_000_000)
    return out


def norm_text(t: str) -> str:
    return " ".join(t.replace("\u2013", "-").replace("\u2014", "-").replace("\xa0", " ").split()).lower()


def quote_ok(field: str, value, quote: str, evidence: str) -> bool:
    """La citazione è nel testo di prova e contiene il numero (anche convertito da PS, mph, DM, lire)."""
    if not isinstance(quote, str) or not quote.strip() or norm_text(quote) not in norm_text(evidence):
        return False
    if value is None:
        return field == "year_end"
    q = quote.lower()
    tol = 0.05 if field == "acceleration_s" else 0.5
    conv = [1.0]
    if field.startswith("power") and re.search(r"(?<![a-z])(ps|cv|hp|bhp)\b", q):
        conv += [0.7355, 0.7457]
    if field == "top_speed_kmh" and "mph" in q:
        conv.append(1.609)
    if field == "price_eur_from":
        if re.search(r"\bdm\b|mark", q):
            conv.append(1 / 1.95583)
        if re.search(r"lire|\blit\b|\bl\.", q):
            conv.append(1 / 1936.27)
    for n in numbers_in(quote):
        for c in conv:
            if abs(n * c - value) <= max(tol, abs(value) * (0.01 if c != 1.0 else 0)) or \
                    (c != 1.0 and abs(n * c - value) <= 2):
                return True
    return False


def wiki_values(mid: str, w: dict, evidence: dict, problems: list) -> tuple[dict, dict, list]:
    """Valori del passo wiki: ({campo: valore}, {campo citato: url}, [campi stimati])."""
    cited, urls, estimated = {}, {}, []
    for field in [*WIKI_NUMBERS, "year_start", "year_end"]:
        v = w.get(field)
        if not isinstance(v, dict):
            continue
        value = v.get("value")
        if value is not None and not isinstance(value, (int, float)):
            problems.append(f"{mid}: {field} non numerico")
            continue
        src = evidence.get(v.get("src") or "")
        if src and quote_ok(field, value, v.get("quote"), src["text"]):
            cited[field], urls[field] = value, src["url"]
        elif field == "year_end" and value is None:
            cited[field] = None
        elif value is not None and field != "units_built":
            if v.get("src"):
                problems.append(f"{mid}: {field}={value} citazione non trovata, diventa stima")
            cited[field] = value
            estimated.append(field)
    return cited, urls, estimated


# Estrattore deterministico (senza LLM): stessi campi e formato delle risposte di wiki_brief.md.
NOT_STOCK = re.compile(r"brabus|alpina|abt\b|mansory|hamann|novitec|irmscher|lorinser|tuning|preparat|"
                       r"rennwagen|rennversion|\bcorsa\b|\brace\b|racing|rally|le mans|gt3|gt4|dtm|"
                       r"rekord|record|concept|prototyp|studie", re.IGNORECASE)
KW = re.compile(r"(\d{2,4}(?:[.,]\d)?)\s*kW\b(?!h)")
KW_RANGE = re.compile(r"(\d{2,4})\s*[–-]\s*\d{2,4}\s*kW\b(?!h)")  # "(53–243 kW)": anche il minimo
PS = re.compile(r"(\d{2,4})\s*(?:PS|CV|hp|bhp)\b")
KMH = re.compile(r"(?<![\d–-])(\d{2,3})\s*km/h")
SECONDS = re.compile(r"(?<![\d.,])(\d{1,2}(?:[.,]\d{1,2}|\"\d))\s*(?:s\b|sec|Sek|second)")
YEARS = re.compile(r"\b(18[89]\d|19\d\d|20[0-3]\d)\b")
ONGOING = re.compile(r"present|heute|oggi|in produzione|attuale|today", re.IGNORECASE)


def quote_around(line: str, m: re.Match) -> str:
    """Pezzo di riga attorno al numero (5-80 caratteri), sottostringa esatta del testo."""
    a, b = max(0, m.start() - 25), min(len(line), m.end() + 10)
    return line[a:b].strip()


def auto_values(evidence: list[dict]) -> dict:
    """Numeri dalle righe di prova: anni dalle infobox, potenza/velocità/0-100 dalle tabelle e dalle frasi."""
    out: dict = {}
    best: dict = {}  # campo → (valore, src, quote)

    def keep(field, value, src, quote, better):
        if field not in best or better(value, best[field][0]):
            best[field] = (value, src, quote)

    starts, ends, ongoing, powers = [], [], False, []
    for e in evidence:
        for line in e["text"].split("\n"):
            if re.match(r"\|\s*(von|production|anni_di_produzione|produzione)\s*=", line, re.IGNORECASE):
                ys = [int(y) for y in YEARS.findall(line)]
                if ys:
                    m = YEARS.search(line)
                    starts.append((min(ys), e["id"], quote_around(line, m)))
                    if ONGOING.search(line):
                        ongoing = True
                    elif len(ys) > 1:
                        m = max(YEARS.finditer(line), key=lambda x: int(x.group(1)))
                        ends.append((int(m.group(1)), e["id"], quote_around(line, m)))
            elif m := re.match(r"\|\s*bis\s*=\s*(\d{4})", line):
                ends.append((int(m.group(1)), e["id"], m.group(0).strip()))
            elif re.match(r"\|\s*bis\s*=\s*$", line):
                ongoing = True
            if NOT_STOCK.search(line):
                continue
            charging = re.search(r"lade|charg|ricaric|batter|wallbox", line, re.IGNORECASE)
            for m in ([] if charging else [*KW.finditer(line), *KW_RANGE.finditer(line)]):
                v = float(m.group(1).replace(",", "."))
                if 10 <= v <= 1500:
                    powers.append((round(v), e["id"], quote_around(line, m)))
            if "power_kw_max" not in best:
                for m in PS.finditer(line):
                    v = round(int(m.group(1)) * 0.7355)
                    if 10 <= v <= 1500:
                        keep("power_kw_min_ps", v, e["id"], quote_around(line, m), lambda a, b: a < b)
                        keep("power_kw_max_ps", v, e["id"], quote_around(line, m), lambda a, b: a > b)
            for m in KMH.finditer(line):
                v = int(m.group(1))
                if 60 <= v <= 450 and not re.search(r"0\s*[–-]\s*$", line[:m.start()]):
                    keep("top_speed_kmh", v, e["id"], quote_around(line, m), lambda a, b: a > b)
            if re.search(r"0\s*[–-]\s*100|Beschleunig|accelera|\|", line):
                for m in SECONDS.finditer(line):
                    v = float(m.group(1).replace('"', ".").replace(",", "."))
                    if 2.0 <= v <= 30:
                        keep("acceleration_s", round(v, 1), e["id"], quote_around(line, m), lambda a, b: a < b)
    if powers:
        best["power_kw_max"] = max(powers)
        # Sotto un decimo del massimo = motore ausiliario, ricarica o refuso: non è la versione base.
        best["power_kw_min"] = min(p for p in powers if p[0] >= best["power_kw_max"][0] / 10)
    for f in ("power_kw_min", "power_kw_max"):
        if f not in best and f + "_ps" in best:
            best[f] = best[f + "_ps"]
    # Plausibilità: velocità e 0-100 devono essere coerenti con la potenza (altrimenti erano di un'altra auto).
    kw = best.get("power_kw_max", (None,))[0]
    if kw and "top_speed_kmh" in best:
        v = best["top_speed_kmh"][0]
        if (kw >= 150 and v < 180) or (kw <= 50 and v > 180) or (kw <= 80 and v > 230):
            del best["top_speed_kmh"]
    if kw and "acceleration_s" in best:
        a = best["acceleration_s"][0]
        if (kw >= 200 and a > 9) or (kw <= 60 and a < 8) or (kw <= 100 and a < 5):
            del best["acceleration_s"]
    for f in ("power_kw_min", "power_kw_max", "top_speed_kmh", "acceleration_s"):
        if f in best:
            v, src, q = best[f]
            out[f] = {"value": v, "src": src, "quote": q}
    if starts:
        y, src, q = min(starts)
        out["year_start"] = {"value": y, "src": src, "quote": q}
        if ongoing or not ends:
            out["year_end"] = {"value": None}
        else:
            y, src, q = max(ends)
            out["year_end"] = {"value": y, "src": src, "quote": q}
    return out


def auto(args) -> None:
    """out_NN.json deterministici per i lotti senza risposta (nessun LLM): solo numeri citati."""
    for n in args.batches:
        src, dst = WIKI / f"in_{n}.json", WIKI / f"out_{n}.json"
        if dst.exists():
            print(f"{dst.name}: già presente, salto")
            continue
        rows = [{"id": m["id"], **auto_values(m["evidence"]), "auto": True} for m in read_json(src)]
        write_json(dst, rows)
        print(f"{dst.name}: {len(rows)} modelli, {sum(len(r) - 2 for r in rows)} valori")


def prepare_fill(args) -> None:
    """Lotti piccoli per le stime e i testi dei modelli fatti dallo script (fill_brief.md): niente prove,
    solo nome, anni, numeri già citati e campi mancanti."""
    todo = []
    for p in sorted(WIKI.glob("out_*.json")):
        outs = read_json(p)
        if not any(o.get("auto") for o in outs):
            continue
        ins = {i["id"]: i for i in read_json(WIKI / p.name.replace("out_", "in_"))}
        for o in outs:
            i = ins[o["id"]]
            known = {k: o[k]["value"] for k in [*WIKI_NUMBERS, "year_start", "year_end"]
                     if isinstance(o.get(k), dict) and o[k].get("src")}
            todo.append({"id": o["id"], "make": i["make"], "model": i["model"], "body": i["body"],
                              "known": known, "missing": [k for k in REQUIRED + ["year_start"] if k not in known],
                              "needs_texts": i["needs_texts"]})
    for n, k in enumerate(range(0, len(todo), args.size), 1):
        write_json(WIKI / f"fill_in_{n:02d}.json", todo[k:k + args.size])
    print(f"{len(todo)} modelli in {-(-len(todo) // args.size)} lotti fill_in_NN.json")


def clean_generations(gens) -> list | None:
    if not isinstance(gens, list):
        return None
    out = []
    for g in gens:
        if not isinstance(g, dict) or not isinstance(g.get("name"), str) or not g["name"].strip():
            return None
        ys, ye = g.get("yearStart"), g.get("yearEnd")
        if any(y is not None and not (isinstance(y, int) and 1880 <= y <= 2100) for y in (ys, ye)):
            return None
        code = g.get("code")
        out.append({"name": g["name"].strip(), "code": code.strip() if isinstance(code, str) and code.strip() else None,
                    "yearStart": ys, "yearEnd": ye})
    return sorted(out, key=lambda g: (g["yearStart"] or 0, g["name"]))


def covers_latest(year: int | None, gens: list) -> bool:
    """Il dato di un item vale per il modello se non ha più generazioni o se è dell'ultima."""
    dated = [g["yearStart"] for g in gens if g["yearStart"]]
    return len(gens) < 2 or (year is not None and bool(dated) and year >= max(dated) - 1)


def row_for(mid: str, f: dict, t: dict, problems: list) -> dict | None:
    if t.get("skip"):
        return None
    est = t.get("estimates") or {}
    gens = clean_generations(t.get("generations")) if t.get("generations") else None
    if t.get("generations") and gens is None:
        problems.append(f"{mid}: generazioni non valide, uso Wikidata")
    gens = gens if gens is not None else clean_generations(f.get("generations") or []) or []
    f = {k: v for k, v in f.items()
         if not (k in ("length_mm", "weight_kg") and not covers_latest(f.get(f"{k}_year"), gens))}
    row: dict = {"model_id": mid}
    seg = t.get("segment")
    row["segment"] = seg if seg in SEGMENTS else None
    pts = [p for p in POWERTRAINS if p in set(t.get("powertrains") or f.get("powertrains") or [])]
    row["powertrains"] = pts
    estimated = []
    for key, (lo, hi) in NUMBERS.items():
        v = f.get(key)
        if v is None and est.get(key) is not None:
            v = est[key]
            estimated.append(key)
        if v is not None:
            if not isinstance(v, (int, float)) or not lo <= v <= hi:
                problems.append(f"{mid}: {key}={v} fuori intervallo, tolto")
                if key in estimated:
                    estimated.remove(key)
                v = None
            else:
                v = round(float(v), 1) if key == "acceleration_s" else int(round(v))
        row[key] = v
    if row["power_kw_min"] and row["power_kw_max"] and row["power_kw_max"] < row["power_kw_min"]:
        row["power_kw_min"], row["power_kw_max"] = row["power_kw_max"], row["power_kw_min"]
    if row["power_kw_max"] and not row["power_kw_min"]:
        row["power_kw_min"] = row["power_kw_max"]
    if row["power_kw_min"] and not row["power_kw_max"]:
        row["power_kw_max"] = row["power_kw_min"]
    row["designer"] = f.get("designer")
    built = f.get("built_in") or [c for c in (est.get("built_in") or []) if isinstance(c, str) and len(c) == 2]
    row["built_in"] = [c.upper() for c in built]
    row["generations"] = gens
    for key, limit in TEXTS.items():
        v = t.get(key)
        v = " ".join(v.split()) if isinstance(v, str) and v.strip() else None
        if v and len(v) > limit:
            problems.append(f"{mid}: {key} {len(v)} caratteri > {limit}, tolto")
            v = None
        row[key] = v
    wikidata_numbers = [k for k in NUMBERS if f.get(k) is not None and row[k] is not None]
    used = {q for k, qs in f.get("field_sources", {}).items() if row.get(k) not in (None, []) and f.get(k) is not None
            for q in qs}
    sources = [{"kind": "wikidata", "id": q} for q in sorted(used)]
    if f.get("umbrella") and f["umbrella"] not in used:
        sources.insert(0, {"kind": "wikidata", "id": f["umbrella"]})
    if estimated:
        sources.append({"kind": "estimate", "fields": estimated})
    row["sources"] = sources
    row["data_quality"] = "verified" if wikidata_numbers and not estimated else "estimated"
    return row


TEXT_KEYS = ["description_it", "description_en", "fun_fact_it", "fun_fact_en", "visual_cues_en", "generations"]
FIXES = CURATED / "model_fixes.csv"
FIX_COLS = ["model_id", "name", "body_type", "year_start", "year_end", "aliases", "popularity", "source"]


def with_wiki(mid: str, f: dict, t: dict, w: dict, evidence: dict, problems: list) -> tuple[dict, dict, dict, dict]:
    """Sovrappone il passo wiki a fatti Wikidata e testi: i numeri citati vincono, le stime riempiono
    solo i buchi. Ritorna (fatti, testi, url per campo, valori del modello: anni, carrozzeria, nome)."""
    values, urls, estimated = wiki_values(mid, w, evidence, problems)
    f = dict(f, field_sources={k: v for k, v in f.get("field_sources", {}).items() if k not in urls})
    t = dict(t, estimates=dict(t.get("estimates") or {}))
    t.pop("skip", None)
    for k in WIKI_NUMBERS:
        if k in urls:
            f[k] = values[k]
        elif k in estimated and f.get(k) is None:
            t["estimates"][k] = values[k]
    if w.get("segment") in SEGMENTS:
        t["segment"] = w["segment"]
    if isinstance(w.get("powertrains"), list) and w["powertrains"]:
        t["powertrains"] = w["powertrains"]
    for k in TEXT_KEYS:
        if w.get(k) and not t.get(k):
            t[k] = w[k]
    model = {"year_start": values.get("year_start"), "year_end": values.get("year_end"),
             "years_estimated": any(k in estimated for k in ("year_start", "year_end")),
             "body_type": w.get("body_type") if w.get("body_type") in BODY_TYPES else None,
             "name_eu": w["name_eu"].strip() if isinstance(w.get("name_eu"), str) and w["name_eu"].strip() else None}
    return f, t, urls, model


def write_fixes(fixes: dict[str, dict], cat: dict) -> None:
    """curated/model_fixes.csv: le righe "manual" restano, quelle "wiki" si rigenerano."""
    keep = {}
    if FIXES.exists():
        with FIXES.open(encoding="utf-8") as fh:
            keep = {r["model_id"]: r for r in csv.DictReader(fh) if r.get("source") == "manual"}
    models = {m["id"]: m for m in cat["models"]}
    rows = dict(keep)
    for mid, fx in fixes.items():
        if mid not in models:
            continue
        ys = fx["year_start"] if isinstance(fx["year_start"], int) and 1880 <= fx["year_start"] <= 2030 else None
        ye = fx["year_end"] if isinstance(fx["year_end"], int) and 1880 <= fx["year_end"] <= 2030 else None
        row = {"model_id": mid, "name": fx["name_eu"] or "", "aliases": "",
               "body_type": fx["body_type"] or "",
               "year_start": ys or "", "year_end": (ye or "-") if ys else "",
               "source": "wiki-estimate" if fx["years_estimated"] else "wiki"}
        if mid in keep:  # riga a mano: vince, il passo wiki riempie solo i campi vuoti
            rows[mid] = {**row, **{k: v for k, v in keep[mid].items() if v}}
        elif any(row[k] for k in ("name", "body_type", "year_start")):
            rows[mid] = row
    with FIXES.open("w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, FIX_COLS)
        w.writeheader()
        for mid in sorted(rows):
            w.writerow({k: rows[mid].get(k, "") for k in FIX_COLS})
    print(f"{FIXES.name}: {len(rows)} righe ({len(keep)} a mano)")


def merge(_args) -> None:
    facts = read_json(OUT / "details_facts.json")
    texts = {}
    for p in sorted(LLM.glob("out_*.json")):
        for t in read_json(p):
            texts[t["id"]] = t
    wiki, evidence = {}, {}
    for p in sorted(WIKI.glob("out_*.json")):
        for w in read_json(p):
            wiki[w["id"]] = w
    for p in sorted(WIKI.glob("in_*.json")):
        for i in read_json(p):
            evidence[i["id"]] = {e["id"]: e for e in i["evidence"]}
    # Stime e testi del passo fill: riempiono solo i campi che il passo wiki non ha.
    for p in sorted(WIKI.glob("fill_out_*.json")):
        for fl in read_json(p):
            w = wiki.setdefault(fl["id"], {"id": fl["id"]})
            for k, v in fl.items():
                if w.get(k) in (None, [], "") or (isinstance(w.get(k), dict) and w[k].get("value") is None
                                                   and k != "year_end"):
                    w[k] = {"value": v, "estimate": True} if k in [*WIKI_NUMBERS, "year_start", "year_end"] else v
    problems: list[str] = []
    rows, skipped, fixes = [], [], {}
    for mid in sorted(set(texts) | set(wiki)):
        f, t, urls = facts.get(mid, {}), texts.get(mid, {}), {}
        if mid in wiki:
            f, t, urls, fixes[mid] = with_wiki(mid, f, t, wiki[mid], evidence.get(mid, {}), problems)
        elif mid not in facts:
            problems.append(f"{mid}: non nei fatti, saltato")
            continue
        r = row_for(mid, f, t, problems)
        if not r:
            skipped.append(mid)
            continue
        by_url: dict[str, list] = {}
        for k, u in urls.items():
            if k in NUMBERS and r.get(k) is not None:
                by_url.setdefault(u, []).append(k)
        r["sources"] += [{"kind": "url", "url": u, "fields": ks} for u, ks in sorted(by_url.items())]
        if urls and not any(s["kind"] == "estimate" for s in r["sources"]):
            r["data_quality"] = "verified"
        missing = [k for k in REQUIRED if r.get(k) is None]
        if missing:
            problems.append(f"{mid}: mancano {', '.join(missing)}")
        rows.append(r)
    write_json(ROWS, rows)
    if fixes:
        write_fixes(fixes, read_json(OUT / "catalog.json"))
    print(f"{len(rows)} righe, {len(skipped)} saltate ({', '.join(skipped) or '-'})")
    for p in problems:
        print("  !", p)
    for key in COLUMNS[1:]:
        n = sum(1 for r in rows if r[key] not in (None, [], ""))
        print(f"  {key}: {n}")
    print(f"  verified: {sum(r['data_quality'] == 'verified' for r in rows)}")


# Stesso testo canonico in Postgres (CHECK_SQL) e qui: serve a provare che il DB ha le righe del file.
CHECK_SQL = """select md5(string_agg(md5(concat_ws('|', model_id, coalesce(segment, ''),
  array_to_string(powertrains, ','), coalesce(power_kw_min::text, ''), coalesce(power_kw_max::text, ''),
  coalesce(top_speed_kmh::text, ''), coalesce(acceleration_s::text, ''), coalesce(length_mm::text, ''),
  coalesce(weight_kg::text, ''), coalesce(seats::text, ''), coalesce(price_eur_from::text, ''),
  coalesce(units_built::text, ''), coalesce(designer, ''), array_to_string(built_in, ','),
  coalesce(description_it, ''), coalesce(description_en, ''), coalesce(fun_fact_it, ''),
  coalesce(fun_fact_en, ''), coalesce(visual_cues_en, ''), data_quality,
  jsonb_array_length(generations)::text, jsonb_array_length(sources)::text)), '' order by model_id collate "C")) as total,
  count(*) from public.car_model_details;"""


def row_text(r: dict) -> str:
    s = lambda v: "" if v is None else (f"{v:.1f}" if isinstance(v, float) else str(v))  # noqa: E731
    parts = [r["model_id"], s(r["segment"]), ",".join(r["powertrains"])]
    parts += [s(r[k]) for k in NUMBERS]
    parts += [s(r["designer"]), ",".join(r["built_in"])]
    parts += [s(r[k]) for k in TEXTS]
    parts += [r["data_quality"], str(len(r["generations"])), str(len(r["sources"]))]
    return "|".join(parts)


def checksum(_args) -> None:
    rows = sorted(read_json(ROWS), key=lambda r: r["model_id"])
    total = hashlib.md5("".join(hashlib.md5(row_text(r).encode()).hexdigest() for r in rows).encode()).hexdigest()
    print(f"file: {total} · {len(rows)} righe\nSQL da lanciare sul DB:\n{CHECK_SQL}")


def upload(_args) -> int:
    """Upsert via REST con la chiave service role dall'ambiente (come seed_data.py), a blocchi."""
    url, key = os.environ.get("SUPABASE_URL", "").rstrip("/"), os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not url or not key:
        print("Mancano SUPABASE_URL o SUPABASE_SERVICE_ROLE_KEY nell'ambiente.")
        return 1
    now = datetime.now(timezone.utc).isoformat()
    rows = [{**r, "updated_at": now} for r in read_json(ROWS)]
    # La chiave passa a curl da stdin (-K -), mai sulla riga di comando.
    config = (f'header = "Authorization: Bearer {key}"\nheader = "apikey: {key}"\n'
              'header = "Content-Type: application/json"\n'
              'header = "Prefer: resolution=merge-duplicates,return=minimal"\n')
    for i in range(0, len(rows), 200):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as f:
            json.dump(rows[i:i + 200], f, ensure_ascii=False)
        proc = subprocess.run(["curl", "-sS", "-K", "-", "-X", "POST", "--data-binary", f"@{f.name}",
                               "-w", "\n%{http_code}", f"{url}/rest/v1/car_model_details?on_conflict=model_id"],
                              input=config, capture_output=True, text=True)
        Path(f.name).unlink(missing_ok=True)
        out, _, code = proc.stdout.rpartition("\n")
        if code not in ("200", "201", "204"):
            print(f"errore {code} (blocco {i // 200 + 1}): {out[:300]}")
            return 2
        print(f"  {min(i + 200, len(rows))}/{len(rows)}", flush=True)
    print("schede caricate")
    return 0


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("prepare")
    p.add_argument("--size", type=int, default=50)
    p.set_defaults(fn=prepare)
    p = sub.add_parser("prepare-wiki")
    p.add_argument("--size", type=int, default=25)
    p.set_defaults(fn=prepare_wiki)
    p = sub.add_parser("auto")
    p.add_argument("batches", nargs="+")
    p.set_defaults(fn=auto)
    p = sub.add_parser("prepare-fill")
    p.add_argument("--size", type=int, default=40)
    p.set_defaults(fn=prepare_fill)
    sub.add_parser("merge").set_defaults(fn=merge)
    sub.add_parser("checksum").set_defaults(fn=checksum)
    sub.add_parser("upload").set_defaults(fn=upload)
    args = ap.parse_args()
    sys.exit(args.fn(args))


if __name__ == "__main__":
    main()
