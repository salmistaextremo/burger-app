-- ============================================================
-- MIGRACIÓN 12 — Aislamiento del admin de DLV Food (P0)
--
-- El proyecto Supabase es compartido con otra app. Las políticas de DLV
-- usaban el rol `authenticated`, así que cualquier usuario autenticado de
-- la otra app podía leer/editar pedidos, repartidores, configuración y
-- suscripciones push.
--
-- Esta migración:
--   1. Corrige hardening-01: `anon` necesita INSERT en orders (cliente).
--   2. Crea public.dlv_admins + private.is_dlv_admin().
--   3. Restringe las políticas de DLV a los administradores de DLV.
--
-- No modifica tablas ni políticas de la otra app. Las políticas de staff
-- sobre categories/products (private.is_staff()) se dejan intactas.
-- ============================================================

begin;

-- 1) El cliente público crea pedidos como `anon`; debe conservar INSERT.
grant insert on public.orders to anon;
revoke select, update, delete, truncate, references, trigger on public.orders from anon;

-- 2) Allowlist de administradores de DLV Food
create table if not exists public.dlv_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.dlv_admins enable row level security;
revoke all on public.dlv_admins from anon, authenticated;

-- Admin actual de DLV Food (salmistaextremo@gmail.com)
insert into public.dlv_admins(user_id)
values ('64590611-728f-48b9-818c-ce01a111bede')
on conflict (user_id) do nothing;

create or replace function private.is_dlv_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.dlv_admins where user_id = auth.uid()
  );
$$;

revoke all on function private.is_dlv_admin() from public;
grant execute on function private.is_dlv_admin() to authenticated;

-- Las políticas usan private.is_dlv_admin(); los roles de PostgREST necesitan
-- USAGE en el esquema private para poder evaluarlas.
grant usage on schema private to anon, authenticated;

-- search_path fijo también para las funciones de staff de la otra app
alter function private.is_staff() set search_path = public, pg_temp;
alter function private.is_super_admin() set search_path = public, pg_temp;
alter function private.current_user_role() set search_path = public, pg_temp;

-- 3) Políticas de DLV atadas al admin de DLV
drop policy if exists "Categorias escritura admin" on public.categories;
create policy "Categorias escritura admin"
  on public.categories for all to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

drop policy if exists "Productos escritura admin" on public.products;
create policy "Productos escritura admin"
  on public.products for all to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

drop policy if exists "Config escritura admin" on public.config;
create policy "Config escritura admin"
  on public.config for all to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

drop policy if exists "Admin gestiona repartidores" on public.drivers;
create policy "Admin gestiona repartidores"
  on public.drivers for all to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

drop policy if exists "Admin lectura total" on public.orders;
create policy "Admin lectura total"
  on public.orders for select to authenticated
  using (private.is_dlv_admin());

drop policy if exists "Pedidos actualizacion admin" on public.orders;
create policy "Pedidos actualizacion admin"
  on public.orders for update to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

drop policy if exists "Pedidos borrado admin" on public.orders;
create policy "Pedidos borrado admin"
  on public.orders for delete to authenticated
  using (private.is_dlv_admin());

drop policy if exists "Push admin all" on public.push_subscriptions;
create policy "Push admin all"
  on public.push_subscriptions for all to authenticated
  using (private.is_dlv_admin())
  with check (private.is_dlv_admin());

-- Storage: comprobantes solo los firma el admin de DLV
drop policy if exists "Comprobantes lectura admin" on storage.objects;
create policy "Comprobantes lectura admin"
  on storage.objects for select to authenticated
  using (bucket_id = 'comprobantes' and private.is_dlv_admin());

-- Storage: subida de imágenes de productos solo admin de DLV
drop policy if exists "Productos subida admin" on storage.objects;
create policy "Productos subida admin"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'productos' and private.is_dlv_admin());

commit;

-- Verificación
select user_id from public.dlv_admins;
select tablename, policyname, roles, cmd, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename in ('orders', 'drivers', 'config', 'push_subscriptions')
order by tablename, policyname;
