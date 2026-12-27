-- ============================================================
-- MIGRACIÓN 15 — Calificaciones por plato
--
-- Las calificaciones se guardan por pedido (orders.rating y
-- orders.review_text). Esta función expone SOLO el promedio y
-- la cantidad de pedidos calificados por producto, calculados
-- a partir de los pedidos que incluyen ese producto.
--
-- No devuelve códigos de pedido, datos de clientes ni comentarios.
-- Un pedido cuenta una sola vez por producto aunque el carrito
-- tenga ese producto en varias líneas (por distintos extras).
-- Idempotente: se puede ejecutar varias veces.
-- ============================================================

create or replace function public.get_product_ratings()
returns table (product_id uuid, rating_avg numeric, rating_count integer)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  with rated_items as (
    select o.code, o.rating, item
    from public.orders o
    cross join lateral jsonb_array_elements(
      case when jsonb_typeof(o.items) = 'array' then o.items else '[]'::jsonb end
    ) as item
    where o.rating between 1 and 5
      and coalesce(item->>'id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  per_order as (
    select distinct code, (item->>'id')::uuid as product_id, rating
    from rated_items
  )
  select product_id,
         round(avg(rating)::numeric, 2) as rating_avg,
         count(*)::integer as rating_count
  from per_order
  group by product_id;
$function$;

revoke all on function public.get_product_ratings() from public;
grant execute on function public.get_product_ratings() to anon, authenticated;

select proname, prosecdef, proconfig
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'get_product_ratings';
