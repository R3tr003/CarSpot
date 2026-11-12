#!/usr/bin/env bash
# Carica le schede dei modelli in car_model_details. La chiave service role si legge dagli appunti
# e non viene mai mostrata né scritta su disco.
set -euo pipefail
cd "$(dirname "$0")"
echo
echo "1. Apri Supabase > Project Settings > API Keys e copia la chiave service_role (secret)."
echo "2. NON incollarla qui: premi solo Invio. La chiave si legge da sola dagli appunti."
# -s: se viene incollata lo stesso non compare a schermo (il 2026-11-06 è finita nel terminale).
read -r -s -p "   Invio... " _
echo
KEY="$(pbpaste | tr -d '[:space:]')"
echo "Ricevuti ${#KEY} caratteri."
if [[ ${#KEY} -lt 30 ]]; then echo "Non sembra una chiave: copiala di nuovo e rilancia."; exit 1; fi
SUPABASE_URL="https://rdezjqbxqekteextolvh.supabase.co" SUPABASE_SERVICE_ROLE_KEY="$KEY" python3 -I build_details.py upload
echo
echo "Fatto. Torna nella conversazione e scrivi: fatto. (Puoi copiare qualcos'altro per togliere la chiave dagli appunti.)"
