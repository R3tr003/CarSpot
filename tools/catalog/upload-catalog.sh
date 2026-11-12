#!/usr/bin/env bash
# Carica il catalogo ristretto: immagini nuove nel bucket, marche/modelli/versioni e schede dei modelli.
# La chiave service role si legge dagli appunti e non viene mai mostrata né scritta su disco.
# Dopo: le righe non toccate da questo caricamento si marcano tolte (deleted_at) dalla conversazione.
set -euo pipefail
cd "$(dirname "$0")"
echo
echo "1. Apri Supabase > Project Settings > API Keys e copia la chiave service_role (secret)."
echo "2. NON incollarla qui: premi solo Invio. La chiave si legge da sola dagli appunti."
read -r -s -p "   Invio... " _
echo
KEY="$(pbpaste | tr -d '[:space:]')"
echo "Ricevuti ${#KEY} caratteri."
if [[ ${#KEY} -lt 30 ]]; then echo "Non sembra una chiave: copiala di nuovo e rilancia."; exit 1; fi
export SUPABASE_URL="https://rdezjqbxqekteextolvh.supabase.co" SUPABASE_SERVICE_ROLE_KEY="$KEY"
echo "Immagini (salta quelle già caricate)…"; python3 -I upload_images.py
echo "Catalogo…"; python3 -I seed_data.py
echo "Schede…"; python3 -I build_details.py upload
echo
echo "Fatto. Torna nella conversazione e scrivi: fatto. (Copia qualcos'altro per togliere la chiave dagli appunti.)"
