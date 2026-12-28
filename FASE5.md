# Fase 5 — Asistente y panel Admin

Rediseño visual del **Asistente del cliente** y del **panel de administración** con la identidad cálida de DLV Food (Outfit, crema, naranja y tarjetas suaves), manteniendo la lógica, los IDs y las RPC existentes. Publicado en producción en el commit `510212c`; `sw.js` en `dlv-v10` y `manifest.json` del admin con fondo `#FFF7ED`.

## Resultado

| Prueba | Resultado |
|---|---|
| Admin local (login real, 7 secciones, filtros, modales, reportes, responsive, logout) | **52/52** |
| Asistente local (bienvenida, pasos, carrito, cierre, escapado, 430 y 375 px) | **28/28** |
| Interfaz en producción (Asistente + Admin con login real) | **15/15** |
| Smoke test de producción (incluye comparación byte a byte) | **22/22** |
| Regresión Fase 2 (cliente) | **68/68** |
| Regresión Fase 3 (cliente) | **50/50** |
| Sintaxis de scripts inline | 8 scripts, 0 errores |

Las pruebas se ejecutaron en Chrome headless con perfiles temporales. Los accesos temporales usados se borraron del workspace.

## Asistente del cliente

- **Bienvenida nueva:** tarjeta de marca, logo, saludo, campo de nombre con validación y explicación de los tres pasos. El nombre se guarda igual que antes.
- **Flujo guiado con progreso:** pasos **Comida → Bebida → Postre**, con indicador de paso actual y pasos completados.
- **Categorías con foto real:** cada categoría muestra una imagen de uno de sus productos, su icono y el número de opciones disponibles. Se mantiene el botón `.cat-card` y la función `selectGuidedCategory`.
- **Productos:** se reutiliza el catálogo visual de DLV; al entrar a una categoría se muestra su cabecera, el número de opciones y el mismo flujo de agregar al carrito.
- **Cierre:** tarjeta «¡Pedido listo!» con resumen de artículos, subtotal y CTA para ir al carrito. Si el carrito está vacío, hay un estado vacío claro.
- **Ver todo:** sigue mostrando las 9 categorías y ahora indica «Explorando todas las categorías».
- **Escapado:** las tarjetas de categoría usan `data-cat` y escapan nombre/icono; no se interpolan datos en el `onclick`.

Archivos y funciones clave: `guidedCategoryCardHTML`, `guidedCategorySummaryHTML`, `renderGuidedProgress`, `renderGuided` y estilos `#dlv-fase5-assistant` en `index.html`.

## Panel Admin

- **Login:** nuevo diseño de dos paneles, con marca DLV, mensaje de error real y soporte. En móvil se convierte en una tarjeta con logo. Se mantiene `doLogin()` y el selector `#loginBox .btn-primary`.
- **Shell:** sidebar con iconos SVG, secciones agrupadas («Operación» y «Negocio»), pie completo, cabecera móvil con navegación horizontal. El saludo usa «Admin» y no muestra el correo de la sesión.
- **Inicio:** hero con saludo/fecha, 4 métricas, alerta de pendientes, checklist de configuración si falta algún paso, pedidos recientes, acciones rápidas y estado del negocio.
- **Productos:** tarjetas uniformes con categoría, estado disponible/agotado, buscador por nombre y filtro por categoría (en cliente, sin consultas nuevas a Supabase).
- **Categorías:** tarjetas con icono, número de productos y eliminación.
- **Pedidos:** tarjeta en dos columnas, estado, calificación numérica y estrellas, comprobante con URL firmada, selector de estado. Se conservaron `order-card`, `order-code`, `order-status` y el texto `COMPLETADO Y CONFIRMADO` que usa la regresión de Fase 4.
- **Repartidores:** tarjeta con iniciales, estado y acciones; se mantienen el editor, el alta/baja y el cambio de disponibilidad.
- **Reportes:** el reporte del mes se genera automáticamente, se ve el detalle de productos, el estado vacío cuando no hay pedidos y las exportaciones CSV/PDF.
- **Negocio:** formulario reorganizado en 5 tarjetas (datos, diseño, precios/horarios, delivery y pagos), conservando IDs, presets de color, subida de logo, días de atención y guardados independientes.
- **Móvil:** navegación horizontal, tarjetas apiladas y sin scroll horizontal a 390 px.
- **Detalles de infraestructura:** el pie del sidebar se ajusta a la altura del aviso de notificaciones; el aviso se oculta al cerrar sesión; el login aplica la marca desde la caché local; `reports` y `productos` usan los datos ya cargados.

Archivos: `admin.html`, `manifest.json` y `sw.js`.

## Integridad de datos

No se creó ningún pedido ni se modificó la configuración del negocio durante la Fase 5. La verificación final contra Supabase confirmó:

- **2 pedidos reales**, ambos entregados y confirmados, con 5★; sin pedidos de prueba.
- **2 calificaciones**, **45 productos**, **9 categorías**, **1 repartidor activo** y **2 administradores**.
- **3 suscripciones push** (2 admin + 1 repartidor) y **35 comprobantes históricos** en Storage.
- Los guardados del Admin se probaron con un doble de `dbSaveConfig` que no escribe en Supabase; los cambios de color/logo se revirtieron en la misma sesión.

## Publicación y verificación

- Commit de aplicación: `510212c` (`index.html`, `admin.html`, `sw.js`, `manifest.json`).
- Producción: https://dlvfood.vercel.app — `index.html`, `admin.html`, `sw.js` y `manifest.json` coinciden **byte a byte** con local; `sw.js` sirve `dlv-v10`.
- Smoke test: páginas, manifest, service worker, iconos, `/api/push` (405), CSP, HSTS, X-Frame-Options, Referrer-Policy, Permissions-Policy, Cache-Control, sin secretos en HTML y `supabase/schema.sql` no público.
- Verificación real en producción: Asistente con bienvenida, 7 categorías con foto y progreso; Admin con login real, las 7 secciones, editor de producto, cierre de sesión y sin errores JS.

## Límites

- No se repitió el pedido real completo de la Fase 4 (requería credenciales del repartidor); la sección de Pedidos se validó con los 2 pedidos reales existentes, el selector conserva los mismos valores y el comprobante se abrió con URL firmada.
- `repartidor.html` no se modificó en esta fase.
- No se probó la PWA instalada en un teléfono físico. Conviene recargar/actualizar la app en el móvil para tomar `dlv-v10`.
- Las capturas de la fase están en `review-tmp/fase5-shots` y `review-tmp/fase5-prod-shots` (fuera del repositorio). Las del Admin no se publican porque muestran pedidos reales.
