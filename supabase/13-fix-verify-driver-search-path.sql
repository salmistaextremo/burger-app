-- ============================================================
-- MIGRACIÓN 13 — verify_driver necesita pgcrypto
--
-- hardening-01 fijó el search_path de verify_driver en
-- `public, pg_temp`, dejando fuera `extensions`, donde está
-- crypt()/gen_salt() de pgcrypto. El login del repartidor fallaba
-- con: function crypt(text, text) does not exist.
--
-- Se vuelve a incluir `extensions` (esquema confiable de Supabase)
-- manteniendo pg_temp al final.
-- ============================================================

alter function public.verify_driver(text, text)
  set search_path = public, extensions, pg_temp;

-- Verificación
select proname, proconfig
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'verify_driver';
