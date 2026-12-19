-- CarSpot — 0023: eliminare l'account cancella tutto.
--
-- `recognition_feedback` (vettore della foto) e `private.recognition_usage` non avevano la chiave
-- verso `profiles`: alla cancellazione del profilo le righe restavano. Ora seguono in cascata,
-- come ogni altra tabella con un id utente. Nessun flusso scrive prima che esista il profilo:
-- l'app lo crea al login, `verify-card` parte da una riga di `card_reviews` (che ha già la chiave).
-- Senza profilo `consume_recognition_quota` ora va in errore: la function risponde 500 (fail closed).

-- Righe di prova senza profilo (id non di Clerk). Un utente vero orfano farebbe fallire la chiave.
delete from private.recognition_usage u
 where u.user_id !~ '^user_'
   and not exists (select 1 from public.profiles p where p.id = u.user_id);

-- L'indice serve alla cascata; per `recognition_usage` basta la chiave primaria (user_id, day).
create index recognition_feedback_owner_idx on public.recognition_feedback (owner_id);

alter table public.recognition_feedback
    add constraint recognition_feedback_owner_id_fkey
    foreign key (owner_id) references public.profiles (id) on delete cascade;
alter table private.recognition_usage
    add constraint recognition_usage_user_id_fkey
    foreign key (user_id) references public.profiles (id) on delete cascade;
