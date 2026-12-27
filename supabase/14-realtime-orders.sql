-- ============================================================
-- MIGRACIÓN 14 — Realtime para orders
--
-- La app usa postgres_changes sobre orders (cliente y admin), pero
-- la publicación solo tenía categories y products. Se agregan las
-- tres tablas (idempotente).
-- ============================================================

do $realtime$
declare
  t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['categories', 'products', 'orders'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
      ) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end
$realtime$;

select pubname, schemaname, tablename
from pg_publication_tables
where pubname = 'supabase_realtime'
order by tablename;
