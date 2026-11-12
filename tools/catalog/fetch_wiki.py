"""Schede dei modelli, passo A2: voci Wikipedia (de/it/en) dei modelli del catalogo → righe utili.

Per ogni modello prende gli item Wikidata già abbinati (`wikidata` in catalog.json: modello e
generazioni), i loro articoli su de/it/en.wikipedia (sitelink) e il wikitesto (50 titoli per chiamata,
una chiamata al secondo). Poi tiene solo infobox e righe con numeri utili (km/h, kW, 0-100, prezzo,
anni, esemplari), ripulite dal markup: sono le "prove" da cui build_details.py prende i numeri.
I fatti (numeri) non sono protetti da diritto d'autore; la voce di provenienza finisce in `sources`.

Uscita: out/wiki_snippets.json = {model_id: [{"site": "dewiki", "title": …, "url": …, "text": …}]}
Cache: out/wiki_sitelinks.json, out/wiki_text.json (cancellale per riscaricare).

    python3 -I tools/catalog/fetch_wiki.py
"""
import json
import re
import sys
import time
import urllib.parse
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # solo i moduli della pipeline
from catalog_common import OUT, http_get, read_json, write_json

WIKIDATA_API = "https://www.wikidata.org/w/api.php"
SITES = ("dewiki", "itwiki", "enwiki")
BATCH = 10            # testi interi: blocchi piccoli, se no Wikipedia risponde 429
MAX_ARTICLE_CHARS = 2600
MAX_MODEL_CHARS = 5200

# Righe da tenere: numeri di prestazioni, potenza, prezzo, produzione (de/it/en).
KEEP = re.compile(
    r"km/h|mph|\b0\s*[–-]\s*(100|60)\b|\bkW\b|\bPS\b|\bCV\b|\bhp\b|\bbhp\b|Höchstgeschw|Beschleunig|"
    r"velocit|accelera|top speed|Preis|prezz|price|€|\bEUR\b|\bEuro\b|\bLire\b|\bDM\b|"
    r"Bauzeit|Produktionszeitraum|produzion|production|produced|Stück|esemplar|units|gebaut|"
    r"hergestellt|Exemplare|vendut|verkauft|\bsold\b", re.IGNORECASE)
INFOBOX_KEY = re.compile(
    r"^\|\s*(von|bis|Motoren|Leistung|Klasse|anni_di_produzione|produzione|production|"
    r"engine|power|class|body_style|layout|prezzo|price|esemplari|units?)\s*=", re.IGNORECASE)


def sitelinks(qids: list[str], cache: dict) -> None:
    todo = sorted(set(qids) - set(cache))
    for i in range(0, len(todo), 50):
        chunk = todo[i:i + 50]
        data = json.loads(http_get(WIKIDATA_API, {"action": "wbgetentities", "ids": "|".join(chunk),
                                                  "props": "sitelinks", "sitefilter": "|".join(SITES),
                                                  "format": "json", "maxlag": "5"}))
        for q in chunk:
            e = data.get("entities", {}).get(q, {})
            cache[q] = {s: v["title"] for s, v in e.get("sitelinks", {}).items()}
        print(f"  sitelink {min(i + 50, len(todo))}/{len(todo)}", flush=True)
        time.sleep(1)


def wikitexts(site: str, titles: list[str], cache: dict, save) -> None:
    host = f"https://{site[:2]}.wikipedia.org/w/api.php"
    todo = sorted({t for t in titles if f"{site}:{t}" not in cache})
    for i in range(0, len(todo), BATCH):
        chunk = todo[i:i + BATCH]
        for attempt in range(4):  # 429: Wikipedia chiede di rallentare
            try:
                body = http_get(host, {"action": "query", "prop": "revisions", "rvprop": "content",
                                       "rvslots": "main", "format": "json", "formatversion": "2",
                                       "redirects": "1", "maxlag": "5", "titles": "|".join(chunk)})
                break
            except RuntimeError as err:
                if attempt == 3:
                    raise
                print(f"  pausa: {err}"[:120], flush=True)
                time.sleep(90)
        q = json.loads(body).get("query", {})
        # titolo chiesto → titolo finale (normalizzazioni e redirect)
        final = {t: t for t in chunk}
        for step in ("normalized", "redirects"):
            for n in q.get(step, []):
                for k, v in final.items():
                    if v == n["from"]:
                        final[k] = n["to"]
        text = {p["title"]: p["revisions"][0]["slots"]["main"]["content"]
                for p in q.get("pages", []) if p.get("revisions")}
        for t in chunk:
            cache[f"{site}:{t}"] = {"title": final[t], "text": text.get(final[t], "")}
        print(f"  {site} {min(i + BATCH, len(todo))}/{len(todo)}", flush=True)
        if (i // BATCH) % 10 == 9 or i + BATCH >= len(todo):
            save()
        time.sleep(3)


def clean(line: str) -> str:
    """Wikitesto → testo leggibile: niente ref, link, template di conversione, entità."""
    s = re.sub(r"<ref[^>/]*/>", "", line)
    s = re.sub(r"<ref[^>]*>.*?</ref>", "", s)
    s = re.sub(r"<br\s*/?>", " / ", s)
    s = re.sub(r"<[^>]+>", "", s)
    s = re.sub(r"\{\{kW2PS\|([\d.,]+)[^}]*\}\}", r"\1 kW", s, flags=re.IGNORECASE)
    s = re.sub(r"\{\{PS2kW\|([\d.,]+)[^}]*\}\}", r"\1 PS", s, flags=re.IGNORECASE)
    s = re.sub(r"\{\{(?:convert|cvt)\|([\d.,]+)\|([^|}]+)[^}]*\}\}", r"\1 \2", s, flags=re.IGNORECASE)
    s = re.sub(r"\{\{(?:FN|efn|Nota|nota|sfn|cn|citation needed)[^}]*\}\}", "", s, flags=re.IGNORECASE)
    s = re.sub(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]", r"\1", s)
    s = re.sub(r"\[https?://\S+\s([^\]]*)\]", r"\1", s)
    s = s.replace("&nbsp;", " ").replace("&shy;", "").replace("&thinsp;", " ").replace("'''", "").replace("''", "")
    s = re.sub(r'\b(?:rowspan|colspan|style|align|class)\s*=\s*"[^"]*"\s*\|?', "", s)
    return " ".join(s.split())


UNIT = re.compile(r"\d\s*(km/h|mph|kW|PS|CV|hp|bhp|s\b|sec|€|Euro|EUR|Lire|DM|Mark|Stück|Exemplare|esemplari|"
                  r"units|examples|unità|vetture|Fahrzeuge)|(€|£|\$|DM|Lire|L\.)\s*\d", re.IGNORECASE)


def snippet(text: str) -> str:
    """Prima infobox e tabelle (numeri ordinati per versione), poi le frasi con un numero e un'unità."""
    box, table, prose, seen = [], [], [], set()
    for raw in text.split("\n"):
        r = raw.strip()
        if not r or r.startswith(("[[Datei:", "[[File:", "[[Immagine:", "[[Kategorie:", "[[Categoria:")):
            continue
        if INFOBOX_KEY.match(r):
            target, parts = box, [clean(r)]
        elif r.startswith("!") and KEEP.search(r):
            target, parts = table, [clean(r)[:300]]
        elif r.startswith("|") and UNIT.search(r):
            target, parts = table, [clean(r)[:220]]
        elif KEEP.search(r) and not r.startswith(("{", "|", "!", "=")):
            target = prose
            parts = [x.strip()[:260] for x in re.split(r"(?<=[.;])\s+", clean(r)) if UNIT.search(x)]
        else:
            continue
        for c in parts:
            if len(c) >= 4 and c not in seen:
                seen.add(c)
                target.append(c)
    return "\n".join(box + table[:45] + prose)[:MAX_ARTICLE_CHARS]


def main() -> None:
    cat = read_json(OUT / "catalog.json")
    sl_path, tx_path = OUT / "wiki_sitelinks.json", OUT / "wiki_text.json"
    links = read_json(sl_path) if sl_path.exists() else {}
    texts = read_json(tx_path) if tx_path.exists() else {}
    sitelinks([q for m in cat["models"] for q in m["wikidata"]], links)
    write_json(sl_path, links)
    for site in SITES:
        wikitexts(site, [links[q][site] for m in cat["models"] for q in m["wikidata"] if site in links.get(q, {})],
                  texts, lambda: write_json(tx_path, texts))

    snippets = {}
    for m in cat["models"]:
        parts, total = [], 0
        for site in SITES:  # de prima: le tabelle "Technische Daten" sono le più complete
            for q in m["wikidata"]:
                t = links.get(q, {}).get(site)
                page = texts.get(f"{site}:{t}") if t else None
                if not page or not page["text"]:
                    continue
                s = snippet(page["text"])
                if not s or total >= MAX_MODEL_CHARS:
                    continue
                s = s[:MAX_MODEL_CHARS - total]
                total += len(s)
                url = f"https://{site[:2]}.wikipedia.org/wiki/" + urllib.parse.quote(page["title"].replace(" ", "_"))
                parts.append({"site": site, "title": page["title"], "url": url, "text": s})
        snippets[m["id"]] = parts
    write_json(OUT / "wiki_snippets.json", snippets)
    print(f"snippet per {sum(1 for v in snippets.values() if v)}/{len(snippets)} modelli, "
          f"{sum(len(p['text']) for v in snippets.values() for p in v) // 1000} KB")


if __name__ == "__main__":
    sys.exit(main())
