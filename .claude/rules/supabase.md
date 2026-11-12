---
paths:
  - "supabase/**"
  - "tools/catalog/**"
  - "CarSpot/Services/Sync/**"
  - "CarSpot/Services/Backend/**"
---
# Supabase

- Progetto ref `rdezjqbxqekteextolvh`, via MCP (la CLI non è installata).
- Utenti = **Clerk** third-party auth: id `text` = `auth.jwt()->>'sub'`, mai `auth.uid()`,
  nessuna FK verso `auth.users`. Policy `to authenticated` con `((select auth.jwt()) ->> 'sub')`,
  nessuna policy `anon`.
- Le colonne di gioco (xp, livello, valuta, `is_repeat` a true) le decide il server con trigger.
- PostGIS nello schema `extensions`.
- Dopo ogni DDL: `get_advisors` security + performance. Migration in
  `supabase/migrations/<versione>_<nome>.sql`, allineate alla cronologia remota.
- Regole gemelle client/server: `CardCopies` ↔ `private.award_card` / `private.mark_repeat`.
