# Pipeline del catalogo (prova)

Costruisce il catalogo Marca → Modello → Versione della Collezione album da Wikidata, con immagini
libere di Wikimedia Commons scontornate. Design: `docs/superpowers/specs/2026-10-25-catalog-album-design.md`,
ADR `docs/adr/0001-catalogo-modelli.md`. Tutto l'output va in `out/` (ignorato da git).

```bash
python3 -I tools/catalog/test_catalog.py      # regole pure
python3 -I tools/catalog/fetch_wikidata.py    # 1. grezzo Wikidata (incrementale)
python3 -I tools/catalog/build_catalog.py     # 2. out/catalog.json + out/build_report.md
python3 -I tools/catalog/fetch_images.py      # 3. attribuzione + download (≤ 1/s, riprende)
python3 -I tools/catalog/process_images.py    # 4. scontorno Vision + targhe + WebP
python3 -I tools/catalog/export.py            # 5. snapshot dell'app, out/labels.csv, out/seed/*.sql
python3 -I tools/catalog/rarity.py            #    solo rarità: snapshot + out/rarity_review.csv + out/seed_rarity.sql
tools/catalog/upload-wizard.sh                # 6. dati (seed_data.py) + immagini nel bucket, con la chiave service role dell'utente
```

Schede dei modelli (`car_model_details`, testi e dati tecnici): vanno fatte prima di `export.py`, che le
mette nello snapshot senza `visual_cues_en` e `sources`.

```bash
python3 -I tools/catalog/fetch_details.py --top 500        # A. fatti Wikidata → out/details_facts.json (più curated/details_extra.txt)
python3 -I tools/catalog/build_details.py prepare          # B. lotti out/details_llm/in_NN.json
# C. un agente per lotto scrive out_NN.json seguendo tools/catalog/details_brief.md
python3 -I tools/catalog/build_details.py merge            # D. righe validate → out/details_rows.json
tools/catalog/upload-details.sh                            # E. upsert (chiave service role dagli appunti: copiala e premi solo Invio)
python3 -I tools/catalog/build_details.py checksum         # F. md5 da confrontare col DB
```

Catalogo ristretto (decisione utente 2026-11-09, ~1000 modelli con scheda completa): `curated/keep.csv`
(modelli tenuti), `curated/include.csv` (item forzati dentro: F40, Tonale, i10…), `curated/model_fixes.csv`
(nome europeo, carrozzeria, anni, popolarità; righe `manual` a mano, le altre rigenerate dal merge).
I numeri delle schede vengono dalle voci Wikipedia, con citazione verificata da script:

```bash
python3 -I tools/catalog/fetch_wiki.py                     # voci de/it/en → out/wiki_snippets.json (1 chiamata/3 s)
python3 -I tools/catalog/build_details.py prepare-wiki     # lotti out/details_wiki/in_NN.json con le righe di prova
python3 -I tools/catalog/build_details.py auto 25 29 …     # numeri citati senza LLM (anni, kW, km/h, 0-100)
python3 -I tools/catalog/build_details.py prepare-fill     # lotti piccoli per stime e testi (fill_brief.md, Haiku, 2-3 alla volta)
python3 -I tools/catalog/build_details.py merge            # citazioni controllate → details_rows.json + model_fixes.csv
python3 -I tools/catalog/build_catalog.py && python3 -I tools/catalog/export.py
tools/catalog/upload-catalog.sh                            # immagini + catalogo + schede (chiave service role dagli appunti)
```

Una citazione che non è nel testo di prova, o non contiene il numero, diventa stima. `sources` per campo:
`{"kind": "url", "url", "fields"}` (Wikipedia), `{"kind": "wikidata", "id"}`, `{"kind": "estimate", "fields"}`.
I modelli tolti dal catalogo restano nel DB con `deleted_at` (la sync dell'app li toglie).

I numeri di Wikidata vincono sulle stime; `verified` = almeno un numero di fonte e nessuno stimato. I testi
sono scritti da un LLM sui fatti raccolti, senza confronto con una fonte: `data_quality` non li copre.

- Correzioni a mano in `curated/`: `variants.csv` (versioni; `=Nome` = nome completo, es. `=GR Yaris`),
  `make_aliases.csv`, `make_merge.csv` (unisce o esclude marche, `to` vuoto = esclusa), `exclude.csv`
  (qid da scartare; se il qid è una serie, i suoi membri restano modelli col loro nome).
- Licenze ammesse: pubblico dominio, CC0, CC BY, CC BY-SA. Le immagini sono modificate (scontorno, targhe
  sfocate): l'attribuzione nell'app lo dice.
- Il seed SQL si applica su Supabase dopo la migration 0010; `out/labels.csv` è la lista di etichette per il
  riconoscimento.
- Limiti noti: anni e carrozzerie da Wikidata sono incompleti (circa metà dei modelli senza anno); qualche
  targa piccola o storta sfugge all'OCR; nelle foto con più auto resta la più grande.

Rarità decisa per versione (decisione utente 2026-11-12, migration 0020): `car_variants.rarity`, campo
`rarity` dello snapshot. La calcola `rarity.py` con le regole di `RarityEngine` (elenchi letti dal sorgente
Swift); `curated/rarity_overrides.csv` (`variant_id,rarity,note`) vince sempre. App e server la leggono.
Cambiate regole o correzioni: `rarity.py`, poi `out/seed_rarity.sql` sul DB (le versioni toccate cambiano
`updated_at` e l'app le riscarica).
