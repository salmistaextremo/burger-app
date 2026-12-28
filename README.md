# DLV Food — Plantilla de pedidos (PWA)

Tres aplicaciones web sobre un mismo backend Supabase:

| App | Archivo | Para quién |
|---|---|---|
| Cliente | `index.html` | Quien pide: menú, carrito, checkout, rastreo, calificación |
| Admin | `admin.html` | El restaurante: productos, pedidos, repartidores, reportes, marca |
| Repartidor | `repartidor.html` | El motorizado: pedidos asignados y entregas |

Es una PWA instalable, sin build ni framework: HTML + CSS + JS y Supabase.

> **Instalación desde cero:** sigue la guía paso a paso en **`SETUP.md`** (Supabase, admin, VAPID, Vercel, push y verificación).

> **Interfaz:** las tres apps comparten la identidad visual DLV (Outfit, crema y naranja). El Asistente del cliente y el panel Admin se renovaron en la Fase 5; consulta **`FASE5.md`** para el detalle y las pruebas.

## Puesta en marcha

1. **Configura Supabase.** Crea un proyecto y copia `app-config.example.js` como `app-config.js`; rellena `supabaseUrl` y `supabaseAnonKey` (Settings → API).
2. **Importa la base de datos.** Ejecuta `supabase/schema.sql` en el SQL Editor. Incluye todas las tablas, RLS, RPCs, triggers, buckets y la publicación Realtime de DLV Food. Para una instalación nueva no ejecutes las migraciones 03–15 por separado: `schema.sql` ya las incorpora (la 15 crea `get_product_ratings`).
3. **Crea el admin y regístralo.** En Authentication → Users crea el usuario; luego ejecuta `insert into public.dlv_admins(user_id) select id from auth.users where email = 'tu-correo';`. Desactiva el registro público. El admin usa la allowlist `dlv_admins`, no el rol `authenticated` a secas.
   Mantén **Authentication → Sign In / Providers → Email** activado: el panel admin inicia sesión con correo y contraseña; si desactivas Email, ninguna contraseña funcionará. El registro público debe seguir desactivado.
4. **Entra al admin** (`/admin.html`) con ese usuario. La tarjeta **"Configura tu restaurante"** te guía: WhatsApp, marca, pagos, categorías y productos.
5. **Personaliza la marca** en *Negocio → Diseño y Colores*: color principal, color de fondo, logo y paletas rápidas. Se aplica al cliente y al repartidor al recargar.
6. **Despliega en Vercel**: importa el repo, framework "Other", sin build. Las cabeceras de seguridad y la CSP ya están en `vercel.json`.
7. **Configura el push** (VAPID, variables de Vercel y trigger pg_net): ver `SETUP.md`.
8. **Instala la PWA** desde el navegador (el service worker se registra solo).

## Qué se configura sin tocar código

- Nombre del negocio, logo (emoji o URL), colores y fondo.
- WhatsApp, teléfono, enlace de mapas, moneda, costo de delivery.
- Días y horarios de atención, tasa de cambio manual.
- Métodos de pago y sus datos (Pago Móvil, transferencia, Zelle, efectivo, tarjeta).
- Categorías, productos, extras, disponibilidad y repartidores.
- **Menú del cliente**: carrusel automático con una foto por categoría (tomada de los platos) y estrellas por plato, calculadas con las calificaciones de los pedidos que incluyen ese producto. En una instalación con pedidos existentes, aplica `supabase/15-product-ratings.sql`.
- **Carrito y checkout**: tarjetas con foto, extras, nota de cocina y stepper; resumen con delivery por zona; checkout con datos del cliente, Delivery/Retiro, ubicación GPS, Pago Móvil con datos copiables, comprobante, resumen y confirmación por WhatsApp. Se conservan las validaciones y el mensaje de WhatsApp.
- **Seguimiento y calificación**: estado del pedido, total y método de pago, línea de tiempo de las etapas y CTA para confirmar recepción y calificar. El modal de calificación usa el mismo estilo visual.
- **Repartidor**: login y panel rediseñados con tarjetas de pedido, llamada/WhatsApp al cliente, mapa, total y pago; conserva sesiones, RPCs, refresco cada 10 s y push.
- **Delivery por distancia**: tarifa Urbana hasta 4 km y Extra Urbana más lejos, calculada con el GPS del cliente. La ubicación de la tienda se configura en el admin.
- Reglas de pago: retiro acepta todos los métodos; delivery solo métodos anticipados (no efectivo/tarjeta) y exige comprobante.

## Qué sí requiere editar archivos

- **Iconos PWA**: `icon-192.png`, `icon-512.png`, `icon-maskable-512.png`, `icon-180.png` y `favicon.ico`. Vienen con el monograma **DLV.**; reemplázalos por el logo del restaurante conservando nombres y tamaños.
- **Textos legales** (`LEGAL_TEXTS` en `index.html`) y textos de bienvenida.
- **Nombre por defecto** en `manifest*.json` y en los `DEFAULT_CONFIG`/`CONFIG` si no usas el admin.

## Estructura

```
SETUP.md                  Guía de instalación completa (Supabase, VAPID, Vercel)
index.html                App cliente
admin.html                Panel administrador
repartidor.html           App repartidor
app-config.js             Credenciales de Supabase (editar por instalación)
app-config.example.js     Plantilla de configuración
sw.js                     Service worker (offline + notificaciones)
vendor/supabase-js.js     Librería Supabase local (sin depender de CDN)
manifest*.json            Manifests PWA (cliente, admin, repartidor)
supabase/schema.sql       Esquema completo para una instalación nueva
vercel.json               CSP y cabeceras de seguridad
icon-*.png, favicon.ico   Iconos
```

## Seguridad P0 — administrador aislado

En una **instalación nueva** usa `supabase/schema.sql`: ya incluye `dlv_admins`, `is_dlv_admin()`, políticas, hardening y Realtime. No ejecutes además los archivos de esta sección.

Esta sección es para el proyecto DLV existente o un proyecto compartido. El proyecto Supabase puede compartirse con otras apps. DLV Food no usa el rol `authenticated` a secas: usa una allowlist de administradores.

1. Ejecuta `supabase/hardening-01.sql` (corregido: mantiene el `INSERT` de `orders` para `anon`) y `supabase/hardening-02.sql`.
2. Ejecuta `supabase/12-p0-aislamiento-admin.sql`: crea `public.dlv_admins` y `private.is_dlv_admin()`, y cambia las políticas de DLV (pedidos, repartidores, configuración, push y comprobantes) para usar esa allowlist.
3. Para agregar un administrador de DLV:

```sql
insert into public.dlv_admins(user_id)
select id from auth.users where email = 'tu-correo@ejemplo.com'
on conflict do nothing;
```

4. El registro público de Supabase debe estar cerrado (`Authentication → Email → Allow new users to sign up` desactivado) y `mailer_autoconfirm` en `false`.
5. `public.dlv_admins` no es accesible por la API; solo la función `private.is_dlv_admin()` lo consulta.
6. El bucket `tickets` ya no se usa. Si queda vacío, bórralo desde Storage.

La migración 12 incluye el UID del admin actual de DLV Food; para otra instalación, reemplázalo o inserta el usuario por correo.

## Notas

- La `anon key` de Supabase es pública por diseño. **La seguridad depende de las políticas RLS**: no pongas la tabla `drivers` ni `orders` en lectura abierta.
- El service worker no cachea datos de Supabase (solo el shell y estáticos), así que los pedidos siempre se leen en vivo.
- La librería `@supabase/supabase-js` se sirve localmente desde `vendor/supabase-js.js` (v2.121.0), no desde jsDelivr, para evitar bloqueos del CDN. Para actualizarla, reinstala el paquete y copia `node_modules/@supabase/supabase-js/dist/umd/supabase.js`.
- El `theme_color` del manifest es estático (se usa al instalar); el color de la barra del navegador sí cambia en runtime con el color configurado.
- Seguridad: aplica `supabase/03-driver-auth.sql` para migrar las contraseñas de repartidores a bcrypt con sesiones por token. Las RPC de consulta de pedidos siguen validando solo por código; revisa el checklist de seguridad antes de vender la plantilla.
- Antes de publicar en producción, ejecuta `supabase/diagnostico-seguridad.sql` (solo lectura) y activa RLS según el resultado. El diagnóstico lista RLS, políticas, permisos de `anon` y el estado de la tabla `drivers`.
