-- ============================================================
-- DLV Food — Esquema completo para Supabase
-- ============================================================
-- Instalación nueva de DLV Food (un proyecto Supabase por restaurante).
-- Ejecutar completo en Supabase → SQL Editor (rol postgres).
--
-- Este archivo contiene SOLO el esquema de DLV Food:
--   tablas, RLS, RPCs, triggers, buckets y publicación Realtime.
-- No contiene tablas de otras apps (profiles, coupons, etc.).
--
-- DESPUÉS DE EJECUTARLO:
--   1. Authentication → Users → Add user (crear admin con email/contraseña).
--      Desactivar "Allow new users to sign up" y activar "Confirm email"
--      (mailer_autoconfirm=false), según SETUP.md.
--   2. Registrar el admin en la allowlist:
--        insert into public.dlv_admins(user_id)
--        select id from auth.users where email = 'TU-CORREO';
--   3. Configurar VAPID, variables de Vercel y el trigger de push (SETUP.md).
--      En private.notify_new_order reemplazar:
--        v_url    = 'https://TU-DOMINIO/api/push'
--        v_secret = 'TU_SECRETO' (igual que PUSH_WEBHOOK_SECRET en Vercel)
--   4. Configurar el restaurante en el admin (marca, pagos, menú, delivery).
--
-- Requisitos: proyecto Supabase (PostgreSQL 15+), extensiones pgcrypto y pg_net.
-- ============================================================

begin;

create schema if not exists extensions;
create schema if not exists private;

create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_net;

-- ------------------------------------------------------------
-- 1. TABLAS
-- ------------------------------------------------------------

create table if not exists public.config (
  id bigint primary key default 1,
  brand text not null default 'Mi Restaurante',
  logo text,
  whatsapp text,
  phonecall text,
  mapsurl text,
  currency text default '$',
  deliveryfee numeric default 2.00,
  freedeliveryfrom numeric default 25.00,
  hours jsonb default '{"open": "11:00", "close": "23:00"}'::jsonb,
  days jsonb default '[1, 2, 3, 4, 5, 6, 0]'::jsonb,
  helphourstext text default '11:00 a 23:00',
  payments jsonb default '[{"id": "efectivo", "icon": "💵", "type": "efectivo", "label": "Efectivo", "details": {}}]'::jsonb,
  manual_rate numeric default 0,
  primary_color text default '#FF5A1F',
  bg_color text default '#F7F8FA',
  delivery_config jsonb,
  constraint config_single_row check (id = 1)
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text unique,
  created_at timestamptz default now(),
  icon text default '📁'::text
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  category text,
  sizes text[] default '{}'::text[],
  price_bs numeric default 0,
  price_usdt numeric,
  stock integer default 0,
  image_url text,
  gallery text[] default '{}'::text[],
  badge text,
  is_active boolean default true,
  created_at timestamptz default now(),
  available boolean default true,
  emoji text default '🍔'::text,
  img text,
  extras jsonb default '[]'::jsonb,
  category_id uuid references public.categories(id) on delete set null,
  price numeric
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  status text default 'recibido',
  customer jsonb not null,
  items jsonb not null,
  total numeric not null,
  type text not null,
  payment_method text,
  notes text,
  proof_url text,
  rating integer,
  review_text text,
  created_at timestamptz default now(),
  client_confirmed boolean default false
);

create table if not exists public.drivers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text not null unique,
  password text,
  active boolean default true,
  created_at timestamptz default now(),
  password_hash text
);

create table if not exists public.driver_sessions (
  token text primary key default (gen_random_uuid())::text,
  driver_id uuid not null references public.drivers(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_used_at timestamptz
);

create table if not exists public.login_attempts (
  id bigserial primary key,
  email text not null,
  success boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.push_subscriptions (
  id bigserial primary key,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  user_agent text,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz,
  role text not null default 'admin',
  driver_id uuid references public.drivers(id) on delete cascade
);

create table if not exists public.dlv_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create index if not exists driver_sessions_driver_id_idx on public.driver_sessions using btree (driver_id);
create index if not exists login_attempts_email_time_idx on public.login_attempts using btree (lower(email), created_at);
create index if not exists push_subscriptions_created_idx on public.push_subscriptions using btree (created_at desc);
create index if not exists push_subscriptions_role_idx on public.push_subscriptions using btree (role);

-- Fila única de configuración (el admin la edita después)
insert into public.config (id) values (1) on conflict (id) do nothing;

-- ------------------------------------------------------------
-- 2. FUNCIONES (RPC y triggers)
-- ------------------------------------------------------------
-- private.hash_driver_password
CREATE OR REPLACE FUNCTION private.hash_driver_password()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if new.password is not null and new.password <> '' then
    new.password_hash := crypt(new.password, gen_salt('bf', 10));
  elsif tg_op = 'UPDATE' then
    new.password_hash := old.password_hash;
  end if;
  new.password := null;
  return new;
end;
$function$;

-- private.is_dlv_admin
CREATE OR REPLACE FUNCTION private.is_dlv_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (
    select 1 from public.dlv_admins where user_id = auth.uid()
  );
$function$;

-- private.validate_order_insert
CREATE OR REPLACE FUNCTION private.validate_order_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_name   text;
  v_phone  text;
  v_digits text;
  v_ref    text;
begin
  if new.code is null or new.code !~ '^A-[A-Z0-9]{4,8}$' then
    raise exception 'Código de pedido inválido (formato A-XXXX o A-XXXXXX)'
      using errcode = '23514';
  end if;

  if new.type is null or new.type not in ('delivery', 'pickup') then
    raise exception 'Tipo de pedido inválido'
      using errcode = '23514';
  end if;

  if new.status is distinct from 'recibido' then
    raise exception 'Un pedido nuevo debe iniciar en estado "recibido"'
      using errcode = '23514';
  end if;

  if new.total is null or new.total < 0 then
    raise exception 'Total del pedido inválido'
      using errcode = '23514';
  end if;

  if new.customer is null then
    raise exception 'Faltan los datos del cliente'
      using errcode = '23514';
  end if;

  v_name := btrim(regexp_replace(coalesce(new.customer->>'name', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_name) < 2 or length(v_name) > 60
     or v_name !~ '^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ'' .-]+$' then
    raise exception 'Nombre del cliente inválido'
      using errcode = '23514';
  end if;

  v_phone := coalesce(new.customer->>'phone', '');
  if v_phone !~ '^[0-9+() .-]+$' then
    raise exception 'El teléfono contiene caracteres inválidos'
      using errcode = '23514';
  end if;

  v_digits := regexp_replace(v_phone, '[^0-9]', '', 'g');
  if length(v_digits) < 10 or length(v_digits) > 12 then
    raise exception 'Teléfono inválido: deben ser entre 10 y 12 dígitos'
      using errcode = '23514';
  end if;
  if length(v_digits) = 12 and left(v_digits, 2) <> '58' then
    raise exception 'Teléfono inválido: con código de país debe empezar por 58'
      using errcode = '23514';
  end if;
  if length(v_digits) = 11 and left(v_digits, 1) <> '0' then
    raise exception 'Teléfono inválido: con 11 dígitos debe empezar por 0'
      using errcode = '23514';
  end if;

  v_ref := btrim(coalesce(new.customer->>'ref', ''));
  if length(v_ref) > 120 then
    raise exception 'El punto de referencia no puede pasar de 120 caracteres'
      using errcode = '23514';
  end if;

  if new.type = 'delivery' then
    if nullif(btrim(coalesce(new.proof_url, '')), '') is null then
      raise exception 'El delivery requiere comprobante de pago'
        using errcode = '23514';
    end if;
    if nullif(btrim(coalesce(new.customer->>'zone', '')), '') is null then
      raise exception 'El delivery requiere la zona calculada'
        using errcode = '23514';
    end if;
  end if;

  if new.items is null or new.items::text in ('[]', 'null') then
    raise exception 'El pedido no tiene productos'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;

-- private.notify_new_order
CREATE OR REPLACE FUNCTION private.notify_new_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'net', 'extensions'
AS $function$
declare
  v_url    text := 'https://TU-DOMINIO/api/push';
  v_secret text := 'TU_SECRETO';
begin
  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object(
        'type', tg_op, 'table', 'orders', 'schema', 'public',
        'record', to_jsonb(new),
        'old_record', case when tg_op = 'UPDATE' then to_jsonb(old) else null end
      ),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-webhook-secret', v_secret
      ),
      timeout_milliseconds := 10000
    );
  exception when others then
    raise warning 'No se pudo encolar la notificación push: %', sqlerrm;
  end;
  return new;
end;
$function$;

-- public.verify_driver
CREATE OR REPLACE FUNCTION public.verify_driver(driver_email text, driver_password text)
 RETURNS TABLE(id uuid, name text, email text, active boolean, token text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  d public.drivers%rowtype;
  v_token text;
  v_fails int;
  v_ok boolean := false;
begin
  if driver_email is null or driver_password is null then
    return;
  end if;

  select count(*) into v_fails
  from public.login_attempts la
  where lower(la.email) = lower(driver_email)
    and la.success = false
    and la.created_at > now() - interval '15 minutes';

  if v_fails >= 8 then
    return;
  end if;

  select * into d
  from public.drivers dr
  where lower(dr.email) = lower(driver_email)
  limit 1;

  if found
     and d.active = true
     and d.password_hash is not null
     and d.password_hash = crypt(driver_password, d.password_hash) then
    v_ok := true;
  end if;

  insert into public.login_attempts(email, success)
  values (lower(driver_email), v_ok);

  if not v_ok then
    return;
  end if;

  insert into public.driver_sessions as ds (driver_id, expires_at)
  values (d.id, now() + interval '7 days')
  returning ds.token into v_token;

  return query select d.id, d.name, d.email, d.active, v_token;
end;
$function$;

-- public.driver_logout
CREATE OR REPLACE FUNCTION public.driver_logout(driver_token text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.driver_sessions where token = driver_token;
  return found;
end;
$function$;

-- public.get_driver_orders
CREATE OR REPLACE FUNCTION public.get_driver_orders(driver_email text, driver_password text)
 RETURNS SETOF orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if exists (
    select 1
    from public.driver_sessions s
    join public.drivers d on d.id = s.driver_id
    where lower(d.email) = lower(driver_email)
      and s.token = driver_password
      and s.expires_at > now()
      and d.active = true
  ) then
    update public.driver_sessions
    set last_used_at = now()
    where token = driver_password;

    return query
    select * from public.orders
    where status in ('camino', 'listo')
    order by created_at;
  end if;
end;
$function$;

-- public.mark_order_delivered
CREATE OR REPLACE FUNCTION public.mark_order_delivered(driver_email text, driver_password text, order_uuid uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if not exists (
    select 1
    from public.driver_sessions s
    join public.drivers d on d.id = s.driver_id
    where lower(d.email) = lower(driver_email)
      and s.token = driver_password
      and s.expires_at > now()
      and d.active = true
  ) then
    return false;
  end if;

  update public.orders set status = 'entregado' where id = order_uuid;
  return found;
end;
$function$;

-- public.get_order_by_code
CREATE OR REPLACE FUNCTION public.get_order_by_code(order_code text)
 RETURNS SETOF orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN QUERY SELECT * FROM public.orders WHERE upper(code) = upper(order_code) LIMIT 1;
END; $function$;

-- public.confirm_order_received
CREATE OR REPLACE FUNCTION public.confirm_order_received(order_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  update public.orders
  set client_confirmed = true
  where upper(code) = upper(order_code)
    and status = 'entregado';
  return found;
end;
$function$;

-- public.rate_order
CREATE OR REPLACE FUNCTION public.rate_order(order_code text, order_rating integer, order_review text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if order_rating is null or order_rating < 1 or order_rating > 5 then
    return false;
  end if;

  update public.orders
  set rating = order_rating, review_text = order_review
  where upper(code) = upper(order_code)
    and status = 'entregado';
  return found;
end;
$function$;

-- public.get_product_ratings
-- Promedio y cantidad de pedidos calificados por producto. Solo agregados:
-- no expone clientes, códigos de pedido ni comentarios.
CREATE OR REPLACE FUNCTION public.get_product_ratings()
 RETURNS TABLE(product_id uuid, rating_avg numeric, rating_count integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

-- public.register_driver_push
CREATE OR REPLACE FUNCTION public.register_driver_push(driver_token text, sub_endpoint text, sub_p256dh text, sub_auth text, sub_user_agent text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_driver uuid;
begin
  if driver_token is null or sub_endpoint is null or sub_p256dh is null or sub_auth is null then return false; end if;
  select ds.driver_id into v_driver
  from public.driver_sessions ds
  where ds.token = driver_token and ds.expires_at > now()
  limit 1;
  if v_driver is null then return false; end if;

  insert into public.push_subscriptions(endpoint, p256dh, auth, user_agent, role, driver_id, last_seen_at)
  values (sub_endpoint, sub_p256dh, sub_auth, left(coalesce(sub_user_agent,''),250), 'repartidor', v_driver, now())
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh, auth = excluded.auth, user_agent = excluded.user_agent,
        role = 'repartidor', driver_id = excluded.driver_id, last_seen_at = now();
  return true;
end;
$function$;

-- public.unregister_driver_push
CREATE OR REPLACE FUNCTION public.unregister_driver_push(driver_token text, sub_endpoint text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_driver uuid;
begin
  select ds.driver_id into v_driver
  from public.driver_sessions ds
  where ds.token = driver_token and ds.expires_at > now()
  limit 1;
  if v_driver is null or sub_endpoint is null then return false; end if;
  delete from public.push_subscriptions
  where endpoint = sub_endpoint and role = 'repartidor' and driver_id = v_driver;
  return found;
end;
$function$;

-- ------------------------------------------------------------
-- 3. TRIGGERS
-- ------------------------------------------------------------

drop trigger if exists trg_hash_driver_password on public.drivers;
create trigger trg_hash_driver_password
  before insert or update on public.drivers
  for each row execute function private.hash_driver_password();

drop trigger if exists trg_validate_order_insert on public.orders;
create trigger trg_validate_order_insert
  before insert on public.orders
  for each row execute function private.validate_order_insert();

drop trigger if exists trg_notify_new_order on public.orders;
create trigger trg_notify_new_order
  after insert or update on public.orders
  for each row execute function private.notify_new_order();

-- ------------------------------------------------------------
-- 4. RLS
-- ------------------------------------------------------------

alter table public.config enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.drivers enable row level security;
alter table public.driver_sessions enable row level security;
alter table public.login_attempts enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.dlv_admins enable row level security;

-- config
drop policy if exists "Config lectura publica" on public.config;
create policy "Config lectura publica" on public.config
  for select to public using (true);
drop policy if exists "Config escritura admin" on public.config;
create policy "Config escritura admin" on public.config
  for all to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());

-- categories
drop policy if exists "Categorias lectura publica" on public.categories;
create policy "Categorias lectura publica" on public.categories
  for select to public using (true);
drop policy if exists "Categorias escritura admin" on public.categories;
create policy "Categorias escritura admin" on public.categories
  for all to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());

-- products
drop policy if exists "Productos lectura publica" on public.products;
create policy "Productos lectura publica" on public.products
  for select to public using (true);
drop policy if exists "Productos escritura admin" on public.products;
create policy "Productos escritura admin" on public.products
  for all to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());

-- drivers
drop policy if exists "Admin gestiona repartidores" on public.drivers;
create policy "Admin gestiona repartidores" on public.drivers
  for all to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());

-- orders
drop policy if exists "Pedidos insercion publica" on public.orders;
create policy "Pedidos insercion publica" on public.orders
  for insert to anon, authenticated
  with check (
    status = 'recibido'
    and type in ('delivery', 'pickup')
    and total >= 0
    and code ~ '^A-[A-Z0-9]{4,8}$'
    and customer is not null
  );
drop policy if exists "Admin lectura total" on public.orders;
create policy "Admin lectura total" on public.orders
  for select to authenticated using (private.is_dlv_admin());
drop policy if exists "Pedidos actualizacion admin" on public.orders;
create policy "Pedidos actualizacion admin" on public.orders
  for update to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());
drop policy if exists "Pedidos borrado admin" on public.orders;
create policy "Pedidos borrado admin" on public.orders
  for delete to authenticated using (private.is_dlv_admin());

-- push_subscriptions
drop policy if exists "Push admin all" on public.push_subscriptions;
create policy "Push admin all" on public.push_subscriptions
  for all to authenticated
  using (private.is_dlv_admin()) with check (private.is_dlv_admin());

-- driver_sessions, login_attempts y dlv_admins: sin políticas (solo RPC/security definer)
-- El acceso directo de anon/authenticated se revoca en los GRANT de abajo.

-- ------------------------------------------------------------
-- 5. STORAGE (buckets y políticas)
-- ------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('productos', 'productos', true)
on conflict (id) do update set public = excluded.public;

insert into storage.buckets (id, name, public)
values ('comprobantes', 'comprobantes', false)
on conflict (id) do update set public = excluded.public;

drop policy if exists "Productos lectura publica" on storage.objects;
create policy "Productos lectura publica" on storage.objects
  for select to public using (bucket_id = 'productos');

drop policy if exists "Productos subida admin" on storage.objects;
create policy "Productos subida admin" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'productos' and private.is_dlv_admin());

drop policy if exists "Comprobantes lectura admin" on storage.objects;
create policy "Comprobantes lectura admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'comprobantes' and private.is_dlv_admin());

drop policy if exists "Comprobantes subida publica" on storage.objects;
create policy "Comprobantes subida publica" on storage.objects
  for insert to anon, authenticated
  with check (bucket_id = 'comprobantes');

-- ------------------------------------------------------------
-- 6. REALTIME (pedidos, productos y categorías)
-- ------------------------------------------------------------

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

-- ------------------------------------------------------------
-- 7. GRANTS Y PERMISOS
-- ------------------------------------------------------------

grant usage on schema public to anon, authenticated, service_role;
-- Las políticas llaman private.is_dlv_admin(); se necesita USAGE del esquema.
grant usage on schema private to anon, authenticated;

-- Limpiar permisos por defecto antes de conceder lo mínimo necesario
revoke all on public.config, public.categories, public.products, public.orders,
  public.drivers, public.driver_sessions, public.login_attempts,
  public.push_subscriptions, public.dlv_admins from anon, authenticated;

-- Cliente público: solo lectura del catálogo/config y creación de pedidos
grant select on public.config, public.categories, public.products to anon;
grant insert on public.orders to anon;

-- Admin autenticado: DML sobre tablas de negocio (RLS lo restringe a is_dlv_admin)
grant select, insert, update, delete on public.config, public.categories,
  public.products, public.orders, public.drivers, public.push_subscriptions to authenticated;
grant usage, select on sequence public.push_subscriptions_id_seq to authenticated;

-- service_role (funciones Vercel / API): acceso total a DLV
grant all on public.config, public.categories, public.products, public.orders,
  public.drivers, public.driver_sessions, public.login_attempts,
  public.push_subscriptions, public.dlv_admins to service_role;
grant all on sequence public.push_subscriptions_id_seq, public.login_attempts_id_seq to service_role;

-- RPCs: limpiar EXECUTE por defecto y conceder solo a los roles de la app
revoke all on function public.verify_driver(text, text) from public;
revoke all on function public.driver_logout(text) from public;
revoke all on function public.get_driver_orders(text, text) from public;
revoke all on function public.mark_order_delivered(text, text, uuid) from public;
revoke all on function public.get_order_by_code(text) from public;
revoke all on function public.confirm_order_received(text) from public;
revoke all on function public.rate_order(text, integer, text) from public;
revoke all on function public.get_product_ratings() from public;
revoke all on function public.register_driver_push(text, text, text, text, text) from public;
revoke all on function public.unregister_driver_push(text, text) from public;

grant execute on function public.verify_driver(text, text) to anon, authenticated;
grant execute on function public.driver_logout(text) to anon, authenticated;
grant execute on function public.get_driver_orders(text, text) to anon, authenticated;
grant execute on function public.mark_order_delivered(text, text, uuid) to anon, authenticated;
grant execute on function public.get_order_by_code(text) to anon, authenticated;
grant execute on function public.confirm_order_received(text) to anon, authenticated;
grant execute on function public.rate_order(text, integer, text) to anon, authenticated;
grant execute on function public.get_product_ratings() to anon, authenticated;
grant execute on function public.register_driver_push(text, text, text, text, text) to anon, authenticated;
grant execute on function public.unregister_driver_push(text, text) to anon, authenticated;

revoke all on function private.is_dlv_admin() from public;
grant execute on function private.is_dlv_admin() to authenticated;

commit;

-- ============================================================
-- 8. VERIFICACIÓN Y PASOS MANUALES
-- ============================================================
-- Verificación rápida:
--   select tablename, rowsecurity from pg_tables where schemaname='public';
--   select proname, proconfig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
--     where n.nspname='public' and proname in ('verify_driver','get_driver_orders','mark_order_delivered','get_order_by_code','confirm_order_received','rate_order','get_product_ratings');
--
-- Crear el primer administrador:
--   1) Authentication → Users → Add user (email + contraseña).
--   2) Ejecutar:
--        insert into public.dlv_admins(user_id)
--        select id from auth.users where email = 'tu-correo@ejemplo.com';
--
-- Configurar el trigger de push (private.notify_new_order):
--   Reemplazar en la función:
--     'https://TU-DOMINIO/api/push' → tu dominio de producción
--     'TU_SECRETO' → el valor de PUSH_WEBHOOK_SECRET de Vercel
--   (la función se puede recrear ejecutando de nuevo solo esa función; ver SETUP.md).
--   Con los placeholders, los pedidos siguen funcionando pero el push falla hasta configurarlo.
--
-- Para añadir más administradores:
--   insert into public.dlv_admins(user_id)
--   select id from auth.users where email = 'otro-correo@ejemplo.com'
--   on conflict (user_id) do nothing;
--
-- Este esquema NO incluye: perfiles de otras apps, coupons, gift_cards, order_items,
-- reviews, site_config, shipping_rates, receipts, etc. DLV Food es autónomo.
