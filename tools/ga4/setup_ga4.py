"""Configura la proprietà GA4 di CarSpot (Admin API): custom dimension, custom metric,
key event e conservazione dati 14 mesi. Idempotente: salta ciò che esiste già.

    python3 tools/ga4/setup_ga4.py <firebase-project-id> [property-id]

Google blocca lo scope Analytics per il login di gcloud ("This app is blocked"): lo script usa
il service account `ga4-setup@<project>.iam.gserviceaccount.com` (Editor sulla proprietà GA4),
impersonato con l'utente gcloud corrente (ruolo Service Account Token Creator). Una tantum:

    P=<firebase-project-id>
    gcloud services enable analyticsadmin.googleapis.com iamcredentials.googleapis.com --project $P
    gcloud iam service-accounts create ga4-setup --project $P
    gcloud iam service-accounts add-iam-policy-binding ga4-setup@$P.iam.gserviceaccount.com \
      --project $P --member user:$(gcloud config get account) --role roles/iam.serviceAccountTokenCreator

poi GA4 → Amministrazione → Gestione accessi alla proprietà → aggiungere l'email del service
account come Editor.

Senza property-id usa l'unica proprietà GA4 visibile all'account (errore se sono più d'una).
Le dashboard/esplorazioni GA4 non hanno API: le ricette sono in docs/analytics/ga4.md.
Elenchi allineati a `AnalyticsEvent.properties` (MixpanelAnalytics.swift) e al profilo di
`GoogleAnalyticsService`: se si aggiunge una proprietà, aggiungerla qui e rilanciare.
"""
import json
import subprocess
import sys
import urllib.error
import urllib.request

API = "https://analyticsadmin.googleapis.com/v1beta"

# Parametri evento → custom dimension (scope EVENT). Limite GA4 gratuito: 50.
# Gli interi qui (rank, top1_confidence, level, step) l'app li invia come testo, altrimenti
# GA4 li lascia `(not set)`: vedi `numericDimensions` in GoogleAnalyticsService.swift.
EVENT_DIMENSIONS = [
    # default su ogni evento
    "build", "app_language", "environment", "recognition_engine", "recognition_version",
    # eventi
    "kind", "origin", "method", "reason", "step", "granted", "is_new_user", "permission",
    "name", "detent", "source", "outcome", "rarity", "make", "is_first_card", "is_new_make",
    "filter", "is_found", "engine", "confidence_level", "top_make", "color",
    "is_low_confidence", "rank", "was_preselected", "changed_selection", "same_make_as_top1",
    "in_engine_top50", "confirmed", "initial_status", "status", "resolved_by", "phase",
    "skipped", "is_repeat", "action", "id", "level",
    # dimensione (non metrica) per la calibrazione per fascia di confidenza
    "top1_confidence",
]

# Parametri numerici → custom metric (scope EVENT). Limite: 50.
EVENT_METRICS = {
    "duration_ms": "MILLISECONDS", "time_to_pick_ms": "MILLISECONDS", "watched_ms": "MILLISECONDS",
    "candidates": "STANDARD", "xp_gained": "STANDARD", "versions_count": "STANDARD",
    "cluster_size": "STANDARD", "margin": "STANDARD", "chosen_confidence": "STANDARD",
    "candidates_shown": "STANDARD", "query_length": "STANDARD", "query_edits": "STANDARD",
    "results_count": "STANDARD", "hours_to_resolution": "STANDARD", "copy_number": "STANDARD",
    "reward": "STANDARD", "rank_in_engine": "STANDARD",
}

# User properties → custom dimension (scope USER). Limite: 25.
USER_DIMENSIONS = [
    "level", "xp", "cards_count", "legendary_count", "epic_count", "streak_days",
    "has_real_name", "signup_method", "captures_count", "manual_corrections_count",
    "reviews_approved_count", "reviews_rejected_count", "top1_accept_rate", "favorite_make",
    "first_capture_at", "first_capture_result",
]

KEY_EVENTS = ["signed_in", "profile_setup_completed", "card_saved"]


def token(project: str) -> str:
    """Token del service account con scope analytics.edit, firmato dall'utente gcloud."""
    user = subprocess.run(["gcloud", "auth", "print-access-token"],
                          check=True, capture_output=True, text=True).stdout.strip()
    account = f"ga4-setup@{project}.iam.gserviceaccount.com"
    req = urllib.request.Request(
        f"https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/{account}:generateAccessToken",
        data=json.dumps({"scope": ["https://www.googleapis.com/auth/analytics.edit"]}).encode(),
        headers={"Authorization": f"Bearer {user}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as res:
            return json.loads(res.read())["accessToken"]
    except urllib.error.HTTPError as err:
        sys.exit(f"Token di {account}: {err.code} {err.read().decode()}")


def call(method, path, quota_project, body=None):
    req = urllib.request.Request(
        f"{API}/{path}", method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json",
                 "x-goog-user-project": quota_project})
    try:
        with urllib.request.urlopen(req) as res:
            return json.loads(res.read() or b"{}")
    except urllib.error.HTTPError as err:
        sys.exit(f"{method} {path}: {err.code} {err.read().decode()}")


def list_all(path, key, quota_project):
    items, page = [], ""
    while True:
        res = call("GET", f"{path}?pageSize=200" + (f"&pageToken={page}" if page else ""), quota_project)
        items += res.get(key, [])
        page = res.get("nextPageToken")
        if not page:
            return items


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    quota = sys.argv[1]
    if len(sys.argv) > 2:
        prop = f"properties/{sys.argv[2]}"
    else:
        props = [p for a in list_all("accountSummaries", "accountSummaries", quota)
                 for p in a.get("propertySummaries", [])]
        if len(props) != 1:
            names = ", ".join(f"{p['property']} ({p['displayName']})" for p in props) or "nessuna"
            sys.exit(f"Passa il property-id: proprietà trovate: {names}")
        prop = props[0]["property"]
    print(f"Proprietà: {prop}")

    dims = {(d["parameterName"], d["scope"]) for d in list_all(f"{prop}/customDimensions", "customDimensions", quota)}
    for scope, names in (("EVENT", EVENT_DIMENSIONS), ("USER", USER_DIMENSIONS)):
        for name in names:
            if (name, scope) in dims:
                continue
            display = name if scope == "EVENT" else f"user_{name}"
            call("POST", f"{prop}/customDimensions", quota,
                 {"parameterName": name, "displayName": display, "scope": scope})
            print(f"+ dimensione {scope.lower()}: {name}")

    metrics = {m["parameterName"] for m in list_all(f"{prop}/customMetrics", "customMetrics", quota)}
    for name, unit in EVENT_METRICS.items():
        if name not in metrics:
            call("POST", f"{prop}/customMetrics", quota,
                 {"parameterName": name, "displayName": name, "measurementUnit": unit, "scope": "EVENT"})
            print(f"+ metrica: {name}")

    keys = {k["eventName"] for k in list_all(f"{prop}/keyEvents", "keyEvents", quota)}
    for name in KEY_EVENTS:
        if name not in keys:
            call("POST", f"{prop}/keyEvents", quota, {"eventName": name, "countingMethod": "ONCE_PER_EVENT"})
            print(f"+ key event: {name}")

    call("PATCH", f"{prop}/dataRetentionSettings?updateMask=eventDataRetention", quota,
         {"eventDataRetention": "FOURTEEN_MONTHS"})
    print("Conservazione eventi: 14 mesi. Fatto.")


if __name__ == "__main__":
    assert len(EVENT_DIMENSIONS) == len(set(EVENT_DIMENSIONS)) <= 50
    assert not set(EVENT_DIMENSIONS) & set(EVENT_METRICS) and len(EVENT_METRICS) <= 50
    assert len(USER_DIMENSIONS) <= 25 and all(len(n) <= 24 for n in USER_DIMENSIONS)
    TOKEN = token(sys.argv[1]) if len(sys.argv) > 1 else ""
    main()
