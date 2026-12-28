# Verificación Fase 4 — flujo real de pedido

Registro de la verificación de punta a punta de DLV Food (cliente, admin y repartidor) publicada en https://dlvfood.vercel.app. El objetivo de esta fase fue probar el flujo real con **delivery + Pago Móvil + comprobante** y corregir lo que apareciera.

## Resultado

- **Smoke test de producción:** 20/20.
- **Flujo real E2E:** **42/42** comprobaciones, incluyendo creación del pedido, comprobante, estados, seguimiento en vivo, push, entrega, confirmación, calificación y limpieza.
- **Regresión del cliente:** 68/68 y 50/50.
- **Repartidor:** 78/78.
- **Arreglos en local:** 9/9.

## Hallazgos corregidos

### 1. El login del admin estaba bloqueado

Supabase Auth tenía desactivado el proveedor Email (`email_provider_disabled`). El panel mostraba «Correo o contraseña incorrectos» aunque la contraseña fuera correcta. El repartidor no se veía afectado porque usa la RPC `verify_driver`.

Se activó **Authentication → Sign In / Providers → Email** en el proyecto de DLV Food, manteniendo:

- Registro público desactivado (`disable_signup = true`).
- Confirmación de correo activada (`mailer_autoconfirm = false`).
- Solo el proveedor Email activo.

`admin.html` ahora muestra el error real del login y `SETUP.md` / `README.md` documentan que el proveedor Email debe permanecer activo.

### 2. La vista previa del comprobante no aparecía

El contenedor `#proofPreviewWrap` conservaba la clase `hidden` (`display:none !important`) y el JavaScript solo cambiaba `style.display`. Ahora `handleProofUpload` quita `hidden` y `clearProof` lo vuelve a poner.

### 3. Título del menú dinámico

Sin filtros se muestra «Todo el menú» y se oculta «Ver todo»; con búsqueda se muestra «Resultados»; con una categoría seleccionada se muestra su nombre. Es una mejora de claridad; no cambia el filtrado ni el catálogo.

## Prueba real de punta a punta

- **Pedido de prueba:** `A-VVW7EG`, delivery, Pago Móvil, Agua Mineral ($3.00) + tarifa Urbana ($3.00) = **$6.00**. Se usó un comprobante PNG generado para la prueba, el nombre «Prueba Fase Cuatro», teléfono `04120000000`, referencia «Pedido de prueba Fase 4 — borrar» y geolocalización real (~2.68 km, tarifa Urbana).
- **Cliente:** creó el pedido desde producción. No se abrió WhatsApp; se capturó y verificó la URL `wa.me` generada, con el código y el resumen correctos.
- **Admin:** inició sesión con una cuenta real, vio el pedido y cambió **recibido → pagado → preparando → camino**. El cliente mostró «En camino» en vivo, sin recargar.
- **Repartidor:** inició sesión con el repartidor real, vio el pedido «En camino» y lo marcó **Entregado**. El cliente mostró «Entregado» en vivo y el pedido desapareció de su lista.
- **Confirmación y calificación:** el cliente confirmó la recepción, se abrió el modal de calificación, calificó **5★** con «Prueba Fase 4: todo el flujo OK», la calificación se guardó y el plato mostró `★5.0(1)`. El admin vio «COMPLETADO Y CONFIRMADO» con la calificación.
- **Push (`pg_net`):** admin `sent:2/total:2`, repartidor `sent:1/total:1`; todas las respuestas nuevas devolvieron HTTP 200. Los estados intermedios respondieron `skipped` como estaba previsto.
- **Limpieza:** el comprobante de prueba se borró del bucket privado, la política temporal usada para borrarlo se eliminó y el pedido `A-VVW7EG` se borró. La base quedó igual que al inicio: **2 pedidos reales** (ambos entregados y con 5★), **2 calificaciones** en `get_product_ratings()` y **3 suscripciones push** (2 admin + 1 repartidor). No se tocaron los 35 comprobantes históricos ni los pedidos reales.

## Publicación

- Commit `e28cd36`: arreglos de la vista previa, título del menú y mensaje de login; `sw.js` en `dlv-v9`.
- Commit `19caf88`: documentación del proveedor Email en `README.md` y `SETUP.md`.

Las capturas de la prueba no se incluyen en el repositorio porque las del panel admin muestran pedidos reales. No se verificó la PWA instalada en un teléfono físico; conviene recargar/actualizar la app en el móvil para que tome `dlv-v9`.
