# Fonti dei confini dei quartieri

Tutte le fonti permettono l'uso commerciale con attribuzione. I file scaricati stanno in `raw/`,
che git ignora, e si riscaricano dagli URL qui sotto. Ogni riga di `public.neighborhoods`
indica in `source` la sua fonte e in `source_ref` l'identificativo originale.

| Fonte | Cosa | URL | Scaricato | Licenza |
|---|---|---|---|---|
| ISTAT, Basi territoriali 2021: aree sub-comunali (ASC) | 23 città (elenco in `official.py`) | https://www.istat.it/wp-content/uploads/2025/04/ASC_21.zip (pagina: https://www.istat.it/notizia/basi-territoriali-e-variabili-censuarie/) | 2026-12-16, sha256 `7c3dfbaab24940b996978ecb237d820ae1da6cfa6b9c05f5d1d40db4170e47b9` | CC BY 4.0 (https://www.istat.it/note-legali/: vale per tutto il sito, salvo diversa indicazione; la pagina dei dati non ne riporta altre) |
| Comune di Torino, Quartieri | Torino (23 quartieri): convertito ma **non caricato** (scelta dell'utente 2026-12-19): Torino è ancora quello costruito il 2026-11-13; `load.py` senza filtri lo caricherebbe | https://risorse.comune.torino.it/opendata/geodata/quartieri.zip (scheda: https://aperto.comune.torino.it/dataset/quartieri) | 2026-12-18, sha256 `f0aa0443e67072a7735ec829f0aca6d544cd4a43557b313ecee425cd77c5e114` | CC BY 4.0 (scheda su dati.gov.it) |
| OpenStreetMap, via Overpass | confini dei comuni, quartieri disegnati, nomi di quartieri, frazioni e paesi | https://overpass-api.de/api/interpreter (`fetch.py`, `fetch_places.py`) | 2026-11-13 (`fetch.py`), 2026-12-18 (`fetch_places.py`) | ODbL 1.0, © OpenStreetMap contributors (https://www.openstreetmap.org/copyright) |

ISTAT ha sostituito `ASC_21.zip` il 27 febbraio 2026 (nomi di Milano) e il 14 maggio 2026: se lo
sha256 cambia, rilancia `official.py` e controlla nomi e numero di zone.

## Modifiche fatte ai dati (le chiede CC BY)

- Livello scelto città per città (es. Milano NIL, Roma zone toponomastiche, Bologna zone).
- Bordi semplificati a 12 m tenendo uguali quelli in comune fra due zone; coordinate a 5 decimali.
- Accenti finali scritti con l'apostrofo corretti (es. "Liberta'" → "Libertà"); spazi doppi tolti.
- Zone ritagliate sul confine del comune di OpenStreetMap; i ritagli scoperti vanno alla zona più
  vicina. Due zone con lo stesso nome diventano una (Potenza, "Macchia Romana").
- Città senza fonte ufficiale: quartieri disegnati in OSM, poi celle attorno ai nomi di quartieri,
  frazioni e paesi (`source = 'ricostruito'`): sono confini stimati, non ufficiali.

## Testo di attribuzione da mostrare nell'app

> Confini dei quartieri: elaborazione CarSpot su dati ISTAT (Basi territoriali 2021), licenza
> CC BY 4.0, e © OpenStreetMap contributors, licenza ODbL. Alcuni confini sono stimati.

Se si carica Torino dal Comune, aggiungere "e Comune di Torino" dopo "(Basi territoriali 2021)".

Con i link: CC BY 4.0 → https://creativecommons.org/licenses/by/4.0/deed.it,
OpenStreetMap → https://www.openstreetmap.org/copyright.

Va vicino alla mappa dei quartieri, o in una schermata "Fonti dei dati" raggiungibile da lì.
