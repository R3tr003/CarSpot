"""Crea o aggiorna la dashboard Sentry "CarSpot · Riconoscimento" (API REST, regione DE).

    SENTRY_AUTH_TOKEN="$(pbpaste)" python3 tools/sentry/recognition_dashboard.py

Token personale (Settings → Account → Personal Tokens) con scope org:read + org:write: lo si
copia negli appunti e il comando lo legge da lì, senza scriverlo da nessuna parte.
Stesso formato delle altre dashboard CarSpot: metriche applicative (`tracemetrics`) dell'app
(`AppServices.errors.metric`) e span (`AppServices.errors.measure`). Idempotente: se esiste già
una dashboard con questo titolo la sostituisce.
"""
import json
import os
import ssl
import sys
import urllib.parse
import urllib.request

API = "https://de.sentry.io/api/0/organizations/andrea-qm/dashboards/"
PROJECT = 4512293180538960
TITLE = "CarSpot · Riconoscimento"


def metric(name: str, kind: str, unit: str = "-") -> str:
    return f"value,{name},{kind},{unit}"


def widget(title, display, aggregates, x, y, w=3, h=2, columns=(), conditions="",
           kind="tracemetrics", limit=None):
    """Un widget come quelli già salvati: campi = colonne + aggregati, ordinati sul primo."""
    query = {
        "name": "",
        "fields": [*columns, *aggregates],
        "aggregates": list(aggregates),
        "columns": list(columns),
        "conditions": conditions,
        "orderby": f"-{aggregates[0]}" if columns else "",
    }
    out = {
        "title": title, "displayType": display, "widgetType": kind, "interval": "1h",
        "queries": [query], "layout": {"x": x, "y": y, "w": w, "h": h, "minH": 1},
    }
    if limit:
        out["limit"] = limit
    return out


def counter(name):
    return f"sum({metric(name, 'counter')})"


def dist(stat, name, unit="-"):
    return f"{stat}({metric(name, 'distribution', unit)})"


MS = "millisecond"
WIDGETS = [
    # Riga 0: numeri chiave
    widget("Riconoscimenti", "big_number", [counter("recognition.engine")], 0, 0, 1, 1),
    widget("Nessuna di queste", "big_number", [counter("recognition.none_of_these")], 1, 0, 1, 1),
    widget("Bassa confidenza", "big_number", [counter("recognition.low_confidence")], 2, 0, 1, 1),
    widget("Inviate in verifica", "big_number", [counter("review.submitted")], 3, 0, 1, 1),
    widget("Catture abbandonate", "big_number", [counter("capture.abandoned")], 4, 0, 1, 1),
    widget("Core ML p95 (ms)", "big_number", [dist("p95", "recognition.encode_ms", MS)], 5, 0, 1, 1),

    # Motore e precisione
    widget("Motore in uso (mock = encoder mancante)", "bar", [counter("recognition.engine")], 0, 1,
           columns=["engine"], limit=3),
    widget("Posizione della scelta (1 = primo giusto)", "bar", [counter("recognition.choice")], 3, 1,
           columns=["rank"], limit=3),
    widget("Confidenza del primo p50 / p10", "line",
           [dist("p50", "recognition.confidence"), dist("p10", "recognition.confidence")], 0, 3),
    widget("Distacco fra 1° e 2° p50 / p10", "line",
           [dist("p50", "recognition.margin"), dist("p10", "recognition.margin")], 3, 3),

    # Tempi on-device
    widget("Core ML p50 / p95 (ms)", "line",
           [dist("p50", "recognition.encode_ms", MS), dist("p95", "recognition.encode_ms", MS)], 0, 5),
    widget("Primo caricamento del modello p50 / p95 (ms)", "line",
           [dist("p50", "recognition.load_ms", MS), dist("p95", "recognition.load_ms", MS)], 3, 5),
    widget("Preparazione foto e classifica p95 (ms)", "line",
           [dist("p95", "recognition.preprocess_ms", MS), dist("p95", "recognition.rank_ms", MS)], 0, 7),
    widget("Core ML p95 per stato termico (ms)", "bar", [dist("p95", "recognition.encode_ms", MS)], 3, 7,
           columns=["thermal"], limit=4),

    # Qualità e abbandoni
    widget("Bassa confidenza per fonte", "bar", [counter("recognition.low_confidence")], 0, 9,
           columns=["source"], limit=2),
    widget("Colori riconosciuti", "bar", [counter("recognition.color")], 3, 9,
           columns=["color"], limit=10),  # Sentry: massimo 10 barre
    widget("Catture abbandonate per fase", "bar", [counter("capture.abandoned")], 0, 11,
           columns=["phase"], limit=3),
    widget("Tempi di cattura e verifica p95", "line", ["p95(span.duration)"], 3, 11,
           columns=["span.description"], kind="spans", limit=5,
           conditions="span.description:[capture.recognize,review.upload,review.verify]"),

    # Verifica (Gemini → revisione a mano)
    widget("Verifiche chiuse: esito e chi decide", "categorical_bar", [counter("review.resolved")], 0, 13,
           columns=["status", "resolved_by"], limit=6),
    widget("Risposte di verify-card per codice", "bar", [counter("review.verify_status")], 3, 13,
           columns=["code"], limit=6),
    widget("Foto inviate in verifica p50 / p95 (KB)", "line",
           [dist("p50", "review.photo_kb"), dist("p95", "review.photo_kb")], 0, 15),
    widget("Avvio: pannello bloccato in attesa del profilo p50 / p95 (ms)", "line",
           [dist("p50", "startup.locked_ms", MS), dist("p95", "startup.locked_ms", MS)], 3, 15),
]


# Il Python di python.org non usa i certificati di sistema: si passano quelli di macOS (o certifi).
def tls_context() -> ssl.SSLContext:
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        cafile = "/etc/ssl/cert.pem"
        return ssl.create_default_context(cafile=cafile if os.path.exists(cafile) else None)


def request(method, url, token, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={
        "Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30, context=tls_context()) as resp:
            return json.loads(resp.read() or b"null")
    except urllib.error.HTTPError as e:
        sys.exit(f"Sentry {method} {e.code}: {e.read().decode()[:600]}")


def main() -> None:
    token = os.environ.get("SENTRY_AUTH_TOKEN", "").strip()
    if not token.startswith("sntryu_"):
        sys.exit("Copia negli appunti un token personale Sentry (inizia con sntryu_) e rilancia.")

    body = {"title": TITLE, "projects": [PROJECT], "period": "7d", "widgets": WIDGETS}
    found = request("GET", API + "?" + urllib.parse.urlencode({"query": TITLE}), token) or []
    existing = next((d for d in found if d.get("title") == TITLE), None)
    if existing:
        result = request("PUT", f"{API}{existing['id']}/", token, body)
        print(f"Aggiornata: {len(WIDGETS)} widget")
    else:
        result = request("POST", API, token, body)
        print(f"Creata: {len(WIDGETS)} widget")
    print(f"https://andrea-qm.sentry.io/dashboard/{result['id']}/?project={PROJECT}")


if __name__ == "__main__":
    main()
