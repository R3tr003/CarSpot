"""Embedding per TUTTI i modelli del catalogo dell'app (catalog-snapshot.json) e misura.

    .venv/bin/python -I catalog_embeddings.py build      # testo + prototipi immagine → export/catalog/
    .venv/bin/python -I catalog_embeddings.py build-cues # frasi con gli indizi visivi → export/catalog/cues.f16
    .venv/bin/python -I catalog_embeddings.py measure    # accuratezza su samples/degraded/stanford
    .venv/bin/python -I catalog_embeddings.py export-app # file per l'app (solo testo) → CarSpot/…/Resources

Due matrici, una riga per modello del catalogo (stesso ordine di `models.json`):
- `text.f16`  : media dei prompt "a photo of a {marca} {modello}." (text encoder PyTorch)
- `image.f16` : media degli embedding delle immagini standard delle versioni (encoder Core ML
                dell'app), righe a zero se il modello non ha immagini
- `cues.f16`  : "a photo of a {marca} {modello}, {indizi visivi}." per i modelli con `visual_cues_en`
                (tools/catalog/out/details_rows.json), righe a zero per gli altri. Il vettore usato è
                norm(text + c × cues): gli indizi non entrano nei template perché il testo è troncato a 64 token.
Le immagini delle foto da misurare passano dallo stesso encoder Core ML che va nell'app.
"""
import argparse
import csv
import json
import shutil
import ssl
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import certifi  # noqa: E402
import coremltools as ct  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
from PIL import Image  # noqa: E402

from convert_coreml import pixels  # noqa: E402
from evaluate import load_model, slug, text_embeddings  # noqa: E402

SNAPSHOT = HERE.parent.parent / "CarSpot" / "Services" / "Catalog" / "Resources" / "catalog-snapshot.json"
OUT = HERE / "export" / "catalog"
IMAGES = HERE / ".cache" / "catalog-images"
ENCODER = HERE / "export" / "base" / "CarEncoder.mlpackage"
DETAILS = HERE.parent / "catalog" / "out" / "details_rows.json"


def load_catalog():
    s = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
    makes = {m["id"]: m for m in s["makes"]}
    return s, makes, s["models"]


def encoder():
    return ct.models.MLModel(str(ENCODER))


def embed(ml, path: Path) -> np.ndarray:
    v = np.asarray(ml.predict({"pixel_values": pixels(Image.open(path))})["image_embeds"]).reshape(-1)
    return v / np.linalg.norm(v)


def fetch(url: str, dest: Path) -> Path | None:
    if dest.exists():
        return dest
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
        ctx = ssl.create_default_context(cafile=certifi.where())  # il Python del venv non ha i certificati di sistema
        with urllib.request.urlopen(url, timeout=30, context=ctx) as r:
            dest.write_bytes(r.read())
        return dest
    except Exception as e:  # immagine mancante: il modello resta solo testo
        print("skip", url, e)
        return None


@torch.no_grad()
def build(_args) -> None:
    snap, makes, models = load_catalog()
    OUT.mkdir(parents=True, exist_ok=True)

    names = [f"{makes[m['makeId']]['name']} {m['name']}" for m in models]
    model, proc = load_model("base")
    T = text_embeddings(model, proc, names)
    print("testo:", T.shape)

    # Prototipi: immagini standard delle versioni (Storage pubblico), raggruppate per modello.
    by_model: dict[str, list[str]] = {}
    for v in snap["variants"]:
        if v.get("image"):
            by_model.setdefault(v["modelId"], []).append(v["image"]["path"])
    jobs = [(p, IMAGES / p) for paths in by_model.values() for p in paths]
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(lambda j: fetch(snap["imageBaseURL"] + j[0], j[1]), jobs))
    ml = encoder()
    I = np.zeros_like(T)
    for i, m in enumerate(models):
        vs = [embed(ml, IMAGES / p) for p in by_model.get(m["id"], []) if (IMAGES / p).exists()]
        if vs:
            v = np.mean(vs, 0)
            I[i] = v / np.linalg.norm(v)
    print("prototipi:", int((np.abs(I).sum(1) > 0).sum()), "modelli con immagine su", len(models))

    T.astype(np.float16).tofile(OUT / "text.f16")
    I.astype(np.float16).tofile(OUT / "image.f16")
    meta = {
        "catalogVersion": snap["version"], "count": len(models), "dim": int(T.shape[1]),
        "logitScale": float(model.logit_scale.exp()), "logitBias": float(model.logit_bias),
        "modelIds": [m["id"] for m in models],
    }
    (OUT / "models.json").write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
    print("→", OUT)


@torch.no_grad()
def build_cues(_args) -> None:
    _, makes, models = load_catalog()
    cues = {r["model_id"]: r["visual_cues_en"] for r in json.loads(DETAILS.read_text(encoding="utf-8"))
            if r.get("visual_cues_en")}
    model, proc = load_model("base")
    meta = json.loads((OUT / "models.json").read_text())
    C = np.zeros((meta["count"], meta["dim"]), dtype=np.float32)
    done = 0
    for i, m in enumerate(models):
        if m["id"] not in cues:
            continue
        text = f"a photo of a {makes[m['makeId']]['name']} {m['name']}, {cues[m['id']]}.".lower()
        inp = proc(text=[text], padding="max_length", max_length=64, truncation=True, return_tensors="pt").to(model.device)
        f = model.get_text_features(**inp)
        f = f if isinstance(f, torch.Tensor) else f.pooler_output
        C[i] = (f / f.norm(dim=-1, keepdim=True))[0].float().cpu().numpy()
        done += 1
    C.astype(np.float16).tofile(OUT / "cues.f16")
    print(f"indizi: {done} modelli su {len(models)} → {OUT / 'cues.f16'}")


def mix_cues(T: np.ndarray, C: np.ndarray, c: float) -> np.ndarray:
    """Matrice testo con gli indizi: i modelli senza indizi (riga a zero) restano uguali."""
    if not c:
        return T
    M = T + c * C
    return M / np.linalg.norm(M, axis=1, keepdims=True)


def families(models) -> list[int]:
    """Indice della "famiglia" di ogni modello: il modello della stessa marca col nome più corto
    di cui questo è il nome intero o un prefisso ("A5 8T" → "A5"). Il catalogo divide spesso le
    generazioni in modelli separati: in classifica contano come una sola auto."""
    by_make: dict[str, list[int]] = {}
    for i, m in enumerate(models):
        by_make.setdefault(m["makeId"], []).append(i)
    fam = list(range(len(models)))
    for idx in by_make.values():
        names = {i: slug(models[i]["name"]) for i in idx}
        for i in idx:
            roots = [j for j in idx if names[i] == names[j] or names[i].startswith(names[j] + "-")]
            fam[i] = min(roots, key=lambda j: (len(names[j]), -models[j]["popularity"], j))
    return fam


def ranked(p: np.ndarray, fam: list[int], k: int = 3) -> list[tuple[int, float]]:
    """Top-k per famiglia: probabilità sommate, rappresentante = il modello più probabile."""
    tot: dict[int, float] = {}
    best: dict[int, int] = {}
    for i in np.argsort(-p)[:50]:
        f = fam[i]
        tot[f] = tot.get(f, 0.0) + float(p[i])
        best.setdefault(f, int(i))
    return sorted(((best[f], t) for f, t in tot.items()), key=lambda x: -x[1])[:k]


def truth_ids(models, makes) -> dict[tuple[str, str], set[str]]:
    """(slug marca, slug modello) → id del catalogo che lo rappresentano (nome o alias)."""
    out: dict[tuple[str, str], set[str]] = {}
    for m in models:
        mk = slug(makes[m["makeId"]]["name"])
        for n in [m["name"]] + m["aliases"]:
            out.setdefault((mk, slug(n)), set()).add(m["id"])
    return out


def scores(T, I, e, w: float, scale: float, prior: np.ndarray, beta: float) -> np.ndarray:
    """Logit: testo (scala del modello) + w × somiglianza ai prototipi + β × log(popolarità)."""
    return scale * (T @ e) + w * scale * (I @ e) + beta * prior


def leaked() -> set[str]:
    """Foto di prova Commons che sono anche immagini standard del catalogo: falserebbero i prototipi."""
    snap, _, _ = load_catalog()
    src = {v["image"]["title"] for v in snap["variants"] if v.get("image")}
    out = set()
    for folder in ("samples", "extra"):
        path = HERE / folder / "LICENSES.csv"
        if path.exists():
            out |= {r["file"] for r in csv.DictReader(open(path, encoding="utf-8")) if r["title"] in src}
    return out


def measure(args) -> None:
    _, makes, models = load_catalog()
    skip = leaked()
    meta = json.loads((OUT / "models.json").read_text())
    T = np.fromfile(OUT / "text.f16", dtype=np.float16).astype(np.float32).reshape(meta["count"], meta["dim"])
    I = np.fromfile(OUT / "image.f16", dtype=np.float16).astype(np.float32).reshape(meta["count"], meta["dim"])
    lookup = truth_ids(models, makes)
    fam = families(models)
    index = {mid: i for i, mid in enumerate(meta["modelIds"])}
    prior = np.log1p(np.array([m["popularity"] for m in models], dtype=np.float32))
    C = np.fromfile(OUT / "cues.f16", dtype=np.float16).astype(np.float32).reshape(T.shape) if (OUT / "cues.f16").exists() else np.zeros_like(T)
    has_cues = np.abs(C).sum(1) > 0
    ml = encoder()
    for folder in args.sets:
        rows = list(csv.DictReader(open(HERE / folder / "truth.csv", encoding="utf-8")))[: args.limit]
        data, missing = [], set()
        for r in rows:
            if r["file"] in skip:
                continue
            ids = lookup.get((slug(r["make"]), slug(r["model"].split(" (")[0])))
            if not ids:
                missing.add(f"{r['make']} {r['model']}")
                continue
            data.append((embed(ml, HERE / folder / r["file"]), ids))
        print(f"\n{folder}: {len(data)} foto (fuori catalogo: {sorted(missing) or 'nessuna'})")
        for c in args.cues:
            Tc = mix_cues(T, C, c)
            for w in args.weights:
                for beta in args.betas:
                    top1 = top3 = mk1 = with_cue = 0
                    confs = []
                    wrong: dict[str, int] = {}
                    for e, ids in data:
                        fams = {fam[index[i]] for i in ids}
                        s = scores(Tc, I, e, w, meta["logitScale"], prior, beta)
                        p = np.exp(s - s.max()); p /= p.sum()
                        top = ranked(p, fam)
                        ok1 = fam[top[0][0]] in fams
                        top1 += ok1; top3 += any(fam[i] in fams for i, _ in top)
                        mk1 += models[top[0][0]]["makeId"] in {models[index[i]]["makeId"] for i in ids}
                        with_cue += bool(has_cues[top[0][0]])
                        confs.append((top[0][1], ok1))
                        for i, _ in top:  # calamite: modelli proposti in top-3 per foto d'altro
                            if fam[i] not in fams:
                                wrong[models[i]["id"]] = wrong.get(models[i]["id"], 0) + 1
                    n = len(data)
                    hi = [ok for conf, ok in confs if conf >= 0.7]
                    lo = [ok for conf, ok in confs if conf < 0.5]
                    worst = sorted(wrong.items(), key=lambda x: -x[1])[:4]
                    smart = sum(v for k, v in wrong.items() if k in ("smart-1", "smart-2", "smart-3", "smart-5"))
                    print(f"  c={c:<4} w={w:<4} β={beta:<4} marca {mk1/n:.1%} · modello top1 {top1/n:.1%} top3 {top3/n:.1%}"
                          f" · conf≥0,7: {len(hi)/n:.0%} tenute {sum(hi)/max(1,len(hi)):.0%} giuste"
                          f" · conf<0,5: {len(lo)/n:.0%} · top1 con indizi {with_cue/n:.0%}"
                          f" · smart# errati in top3: {smart} · calamite {worst}")


APP = HERE.parent.parent / "CarSpot" / "Services" / "Recognition" / "Resources"
# Scelti con `measure` (2026-11-03): i prototipi immagine peggiorano (w=0), il peso della
# popolarità aiuta senza schiacciare i modelli rari (β=2; 3+ non provato per non adattarsi a 76 foto).
APP_BETA = 2.0
# Peso degli indizi visivi nei vettori di testo (REPORT.md, 2026-11-06). Sale di uno APP_VECTORS_VERSION
# ogni volta che i vettori cambiano: finisce nella versione del riconoscimento nelle metriche.
APP_CUE_WEIGHT = 0.25
APP_VECTORS_VERSION = 3


# Colore della carrozzeria, zero-shot con lo stesso encoder. Chiave = nome italiano mostrato
# nell'app (tradotto via Localizable.xcstrings); valore = colore nei prompt inglesi.
COLORS = {
    "Bianco": "white", "Nero": "black", "Grigio": "grey", "Argento": "silver", "Rosso": "red",
    "Blu": "blue", "Azzurro": "light blue", "Verde": "green", "Giallo": "yellow",
    "Arancione": "orange", "Marrone": "brown", "Beige": "beige", "Viola": "purple",
    "Bordeaux": "dark red burgundy",
}
COLOR_TEMPLATES = ["a photo of a {c} car.", "a {c} car parked on the street.", "a {c} colored vehicle."]


# Controllo "c'è un'auto?": softmax fra frasi con auto (prime GATE_POS) e senza. Misurato il
# 2026-11-03 su 355 foto con auto (Commons, peggiorate, Stanford, utente) e 30 senza (Commons):
# p(auto) minimo 0,62 con auto, massimo 0,002 senza. Soglia 0,3: nessun errore su queste foto.
GATE_POS = ["a photo of a car.", "a photo of a car parked on the street.", "a photo of a sports car.",
            "a photo of a car driving on the road.", "a close-up photo of part of a car."]
GATE_NEG = ["a photo of a room.", "a photo of a person.", "a photo of people.", "a photo of food.",
            "a photo of an animal.", "a photo of a landscape.", "a photo of a building.",
            "a photo of a desk with objects.", "a photo of a motorcycle.", "a photo of a bicycle.",
            "a photo of a bus.", "a photo of a phone.", "a blurry photo.", "a photo of a table.",
            "a photo of a cup.", "a photo of a street with no cars."]
GATE_THRESHOLD = 0.3


@torch.no_grad()
def gate_embeddings() -> np.ndarray:
    model, proc = load_model("base")
    inp = proc(text=[t.lower() for t in GATE_POS + GATE_NEG], padding="max_length",
               max_length=64, truncation=True, return_tensors="pt").to(model.device)
    f = model.get_text_features(**inp)
    f = f if isinstance(f, torch.Tensor) else f.pooler_output
    return (f / f.norm(dim=-1, keepdim=True)).cpu().numpy()


@torch.no_grad()
def color_embeddings() -> np.ndarray:
    model, proc = load_model("base")
    out = []
    for c in COLORS.values():
        inp = proc(text=[t.format(c=c) for t in COLOR_TEMPLATES], padding="max_length",
                   max_length=64, truncation=True, return_tensors="pt").to(model.device)
        f = model.get_text_features(**inp)
        f = f if isinstance(f, torch.Tensor) else f.pooler_output
        f = f / f.norm(dim=-1, keepdim=True)
        m = f.mean(0)
        out.append((m / m.norm()).cpu().numpy())
    return np.stack(out)


def export_app(_args) -> None:
    """Scrive nel bundle dell'app la matrice testo e le etichette (con famiglia e popolarità)."""
    _, makes, models = load_catalog()
    meta = json.loads((OUT / "models.json").read_text())
    assert meta["modelIds"] == [m["id"] for m in models], "export/catalog non allineato allo snapshot: rifai build"
    APP.mkdir(parents=True, exist_ok=True)
    T = np.fromfile(OUT / "text.f16", dtype=np.float16).astype(np.float32).reshape(meta["count"], meta["dim"])
    C = np.fromfile(OUT / "cues.f16", dtype=np.float16).astype(np.float32).reshape(T.shape)
    mix_cues(T, C, APP_CUE_WEIGHT).astype(np.float16).tofile(APP / "car-embeddings.f16")
    # Encoder (93 MB, gitignorato: si rigenera con convert_coreml.py). Senza, l'app usa il mock.
    shutil.rmtree(APP / ENCODER.name, ignore_errors=True)
    shutil.copytree(ENCODER, APP / ENCODER.name)
    color_embeddings().astype(np.float16).tofile(APP / "car-colors.f16")
    gate_embeddings().astype(np.float16).tofile(APP / "car-gate.f16")
    fam = families(models)
    labels = {
        "catalogVersion": APP_VECTORS_VERSION, "dim": meta["dim"], "logitScale": meta["logitScale"],
        "popularityWeight": APP_BETA, "colors": list(COLORS),
        "gate": {"count": len(GATE_POS) + len(GATE_NEG), "positives": len(GATE_POS), "threshold": GATE_THRESHOLD},
        "models": [{"id": m["id"], "make": makes[m["makeId"]]["name"], "model": m["name"],
                    "family": fam[i], "popularity": m["popularity"],
                    "yearStart": m["yearStart"], "yearEnd": m["yearEnd"]} for i, m in enumerate(models)],
    }
    (APP / "car-labels.json").write_text(json.dumps(labels, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print("→", APP, [f.name for f in APP.iterdir()])


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("build").set_defaults(fn=build)
    sub.add_parser("build-cues").set_defaults(fn=build_cues)
    m = sub.add_parser("measure")
    m.add_argument("--sets", nargs="+", default=["samples", "degraded", "stanford", "extra"])
    m.add_argument("--cues", nargs="+", type=float, default=[0.0, 0.5, 1.0])
    m.add_argument("--weights", nargs="+", type=float, default=[0.0])
    m.add_argument("--betas", nargs="+", type=float, default=[2.0])
    m.add_argument("--limit", type=int, default=400)
    m.set_defaults(fn=measure)
    sub.add_parser("export-app").set_defaults(fn=export_app)
    args = ap.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
