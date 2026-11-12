#!/bin/bash
# Cancella le cartelle di build (build, build-<sessione>) ferme da più di 2 ore:
# ognuna pesa ~7 GB e si ricrea da sola alla prossima build.
# Una build in corso scrive di continuo, quindi la sua cartella non viene toccata.
cd "$(dirname "$0")/.." || exit 0
for d in build build-*; do
  [ -d "$d" ] || continue
  if [ -z "$(find "$d" -mmin -120 -print -quit 2>/dev/null)" ]; then
    rm -rf "$d" && echo "clean-builds: tolta $d"
  fi
done
exit 0
