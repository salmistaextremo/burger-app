# Instalación de DLV Food (plantilla)

Esta guía deja una instalación nueva funcionando: **un proyecto Supabase por restaurante** y un proyecto Vercel. El esquema `supabase/schema.sql` es autónomo: contiene solo las tablas, RLS, RPCs, triggers, buckets y Realtime de DLV Food.

> Si ya tienes un proyecto DLV Food en producción, **no ejecutes `schema.sql` encima**: usa las migraciones `03` a `15` y `hardening-01/02`. `schema.sql` es para una instalación limpia.

## 1. Crear Supabase

1. Crea un proyecto nuevo en https://supabase.com/dashboard.
2. Anota:
   - **Project URL** (`https://xxxx.supabase.co`).
   - **anon/publishable key** → va en `app-config.js`.
   - **service_role/secret key** → solo en Vercel (`SUPABASE_SERVICE_ROLE_KEY`). Nunca en el frontend.
3. Supabase → **SQL Editor** → New query → pega todo `supabase/schema.sql` → **Run**.
4. Verifica:

```sql
select tablename, rowsecurity from pg_tables
where schemaname = 'public'
  and tablename in ('config','categories','products','orders','drivers','driver_sessions','login_attempts','push_subscriptions','dlv_admins');
```

Deben aparecer las 9 tablas con `rowsecurity = true`.

## 2. Auth y administrador

1. **Authentication → Users → Add user**: crea el admin con email y contraseña. Márcalo como confirmado (el dashboard lo hace).
2. **Authentication → Sign In / Providers → Email**:
   - Deja **Enable Email provider** ACTIVADO. Es lo que permite que el admin inicie sesión con correo y contraseña; si lo desactivas, el panel rechaza cualquier contraseña.
   - Desactiva **Allow new users to sign up**.
   - Activa **Confirm email** (deja `mailer_autoconfirm = false`).
   - Desactiva sign-in anónimo si aparece la opción.
3. Registra el admin en la allowlist (sustituye el correo):

```sql
insert into public.dlv_admins(user_id)
select id from auth.users where email = 'admin@turestaurante.com'
on conflict (user_id) do nothing;
```

4. Para añadir más administradores: crea el usuario en Auth y repite el `insert` con su correo. Todos los admins de DLV deben estar en `dlv_admins`.
5. Verifica que no hay registro público:

```text
GET https://TU-PROYECTO.supabase.co/auth/v1/settings
→ disable_signup = true
→ external.email = true
```

## 3. Configurar `app-config.js`

```bash
cp app-config.example.js app-config.js
```

Rellena:

```js
window.APP_CONFIG = {
  supabaseUrl: 'https://TU-PROYECTO.supabase.co',
  supabaseAnonKey: 'TU_ANON_KEY',
  rateApiUrl: 'https://ve.dolarapi.com/v1/dolares/oficial',
  vapidPublicKey: 'TU_VAPID_PUBLIC_KEY'
};
```

`app-config.js` se sirve al navegador: la anon key y la VAPID pública son públicas por diseño. **No pongas la service_role key aquí.**

## 4. Generar VAPID y secreto de webhook

Desde la carpeta del proyecto (con `npm install` hecho):

```bash
node -e "const w=require('web-push'); console.log(w.generateVAPIDKeys())"
node -e "console.log(require('crypto').randomBytes(24).toString('hex'))"
```

- Copia `publicKey` → `VAPID_PUBLIC_KEY` y `app-config.js`.
- Copia `privateKey` → `VAPID_PRIVATE_KEY` (solo Vercel).
- El segundo comando es `PUSH_WEBHOOK_SECRET`.
- `VAPID_SUBJECT`: `mailto:tu-correo@turestaurante.com` (debe ser una URL `mailto:` o `https://`).

## 5. Vercel

1. Importa el repositorio en Vercel; framework **Other**, sin build.
2. Settings → Environment Variables (**Production** y Preview si se usa):

| Variable | Valor |
|---|---|
| `VAPID_PUBLIC_KEY` | clave pública generada |
| `VAPID_PRIVATE_KEY` | clave privada generada |
| `VAPID_SUBJECT` | `mailto:tu-correo@turestaurante.com` |
| `SUPABASE_URL` | URL del proyecto Supabase |
| `SUPABASE_SERVICE_ROLE_KEY` | secret/service role de Supabase |
| `PUSH_WEBHOOK_SECRET` | secreto generado en el paso 4 |

3. Haz **Redeploy** después de guardar las variables.
4. El proyecto debe tener `api/push.js`, `package.json` con `web-push` y `api/` no debe estar en `.vercelignore`.
5. Comprueba que `/api/push` existe (GET debe responder `405 Method not allowed`) y que `/vendor/supabase-js.js` responde 200.

## 6. Configurar el trigger de push (pg_net)

En `supabase/schema.sql`, la función `private.notify_new_order()` se crea con placeholders para que el esquema se pueda ejecutar sin secretos. Después de tener dominio y secreto:

1. Abre `supabase/09-push-trigger-pg_net.sql`.
2. Reemplaza `TU_DOMINIO` por el dominio de producción (sin `https://`) y `TU_SECRETO` por `PUSH_WEBHOOK_SECRET`.
3. Ejecuta el archivo en SQL Editor. Recrea la función (timeout 10 s) y el trigger `trg_notify_new_order` (INSERT y UPDATE).
4. Verifica:

```sql
select tgname from pg_trigger where tgname = 'trg_notify_new_order';
select id, status_code, error_msg, created
from net._http_response order by id desc limit 5;
```

- `200` → Vercel recibió el aviso.
- `401` → el secreto no coincide.
- `404` → dominio/ruta incorrectos.
- `500` → faltan variables de Vercel.

Si no usas `pg_net`, puedes usar Integrations → Webhooks (eventos Insert y Update, POST a `https://TU-DOMINIO/api/push` con header `x-webhook-secret`). Usa **una sola** de las dos vías.

## 7. Primeros pasos en el admin

Entra a `https://TU-DOMINIO/admin.html` con el usuario administrador. La tarjeta **Configura tu restaurante** guía el resto:

- Nombre, logo (emoji o URL), colores.
- WhatsApp, teléfono, enlace de Google Maps (`mapsurl`), moneda.
- Horario: `hours` y `helphourstext` deben coincidir.
- Métodos de pago y datos (Pago Móvil, transferencia, Zelle, etc.).
- Categorías y productos (fotos, extras, disponibilidad).
- **Delivery por distancia:** en Configuración de delivery:
  - coordenadas de la tienda (`store_lat`, `store_lng`),
  - umbral (`threshold_km`, por defecto 4),
  - tarifa urbana (`urban_fee`) y extra urbana (`extra_fee`).
- Repartidores: crea al menos uno; su contraseña se guarda con bcrypt (trigger `hash_driver_password`).
- Reglas de negocio: retiro acepta todos los métodos; delivery solo métodos anticipados (no efectivo/tarjeta) y exige comprobante.

## 8. Activar Web Push

- **Admin:** abre `admin.html` en el teléfono/PC, toca el banner **Activar avisos**, acepta notificaciones.
- **Repartidor:** abre `repartidor.html`, inicia sesión, toca el banner **Activa los avisos**.
- Verifica:

```sql
select role, count(*), max(created_at)
from public.push_subscriptions group by role;
```

Debe haber filas `admin` y `repartidor`. Cada dispositivo se suscribe una vez.
- **iPhone:** requiere iOS 16.4+ y la PWA **instalada** en la pantalla de inicio. Safari en pestaña no recibe Web Push.
- **Android:** Chrome; si no suena, revisa el canal de notificaciones del sitio, No molestar y ahorro de batería.
- Para probar: pedido nuevo → admin; admin cambia el pedido a **En camino/Listo** → repartidor. Revisa `net._http_response` y que `sent` sea 1.
- No funciona Web Push dentro del APK (WebView); el APK es opcional (`ANDROID.md`) y el push sigue en la PWA.

## 9. PWA, iconos y textos legales

- Reemplaza `icon-192.png`, `icon-512.png`, `icon-maskable-512.png`, `icon-180.png` y `favicon.ico` manteniendo nombres/tamaños.
- Revisa `manifest*.json` (nombre, colores) y los textos legales de `index.html` (`LEGAL_TEXTS`, Términos, Privacidad, Cookies).
- La librería Supabase es local (`vendor/supabase-js.js`); no hay dependencia de jsDelivr. Para actualizarla, sigue `vendor/README.md`.
- Si cambias archivos estáticos y quieres forzar actualización del service worker, sube `VERSION` en `sw.js` (actual `dlv-v5`).

## 10. Verificación final

- [ ] `https://TU-DOMINIO/` carga sin error de configuración ni de CDN.
- [ ] Admin entra con su usuario; el otro admin/admin de prueba no existe por defecto.
- [ ] Pedido de retiro y pedido delivery (con comprobante) se guardan; el admin los ve y puede cambiar estado.
- [ ] Repartidor entra y ve pedidos; `verify_driver` no da error.
- [ ] Push nuevo pedido → admin; cambio a En camino → repartidor.
- [ ] `/api/push` existe; `/api/push-health` y `/api/ticket` **no** existen (404).
- [ ] `comprobantes` es privado; el admin puede abrir uno firmado.
- [ ] `/supabase/schema.sql` no es accesible desde Vercel (`.vercelignore`).
- [ ] Registro público desactivado y `mailer_autoconfirm = false`.
- [ ] Backups/PITR activados en Supabase y alertas revisadas.

## Seguridad (resumen)

- Los admins de DLV se definen por `public.dlv_admins`; `private.is_dlv_admin()` es la función que usan las políticas. **No cambies las políticas a `authenticated` a secas.**
- El cliente público solo puede: leer `config`, `categories`, `products`; insertar `orders` (validado por trigger + RLS); subir a `comprobantes`; y ejecutar las RPC necesarias.
- Los comprobantes son privados (`comprobantes`), las imágenes de productos públicas (`productos`).
- `driver_sessions`, `login_attempts` y `dlv_admins` no son accesibles por la API; solo las RPC/security definer.
- No compartas `SUPABASE_SERVICE_ROLE_KEY`, `VAPID_PRIVATE_KEY` ni `PUSH_WEBHOOK_SECRET`; revócalos si se filtran.
- `schema.sql` **no** incluye las tablas de otras apps; si reutilizas un proyecto compartido, las tablas/políticas existentes de la otra app no se borran. Para una venta limpia, usa un proyecto dedicado.

## Notas de la plantilla

- Sin build: HTML/CSS/JS + Supabase; se puede alojar en cualquier hosting estático, pero Vercel ya trae `vercel.json` y `/api/push`.
- WhatsApp envía el pedido completo como **texto** con `wa.me`; no se adjunta imagen/PDF.
- La tasa de cambio usa `ve.dolarapi.com` y tiene fallback manual (`manual_rate`).
- El APK con Capacitor es opcional y no recibe Web Push; ver `ANDROID.md`.
