# VulcApp

Sistema por suscripción para talleres mecánicos y vulcanizaciones.

| Carpeta | Qué es |
| --- | --- |
| `app/` | El SaaS que usan los talleres |
| `central/` | El CRM interno del equipo |
| `servidor/` | Recibe las solicitudes de demo y avisa por correo |
| `supabase/` | Base de datos, permisos y cobros |

Los archivos comunes se editan en `app/`; después se ejecuta `./copiar.sh`.

Si `config.js` está vacío, la app abre como muestra: sin cuentas y con los datos solo en el navegador. Con `config.js` completo, funciona con cuentas, talleres separados y suscripción.

## Puesta en marcha

1. **Supabase.** Crea un proyecto en supabase.com. En *SQL Editor*, ejecuta en orden los archivos de `supabase/migrations/`, una sola vez cada uno.
2. **Correo.** En *Authentication*, deja activada la confirmación de correo. En *URL Configuration*, pon la dirección de tu app como *Site URL* y agrégala en *Redirect URLs*. Antes de vender, conecta un SMTP propio.
3. **Conexión.** En `app/config.js` pega la *Project URL* y la clave pública (*anon* o *publishable*). Luego ejecuta `./copiar.sh`. Nunca pongas la clave *service_role* ni *secret* en estos archivos.
4. **Tu acceso a la central.** Crea tu cuenta en la app y ejecuta en *SQL Editor*, con tu correo:
   `insert into admins select id from auth.users where email='tu@correo.cl';`
   Luego entra a la central y define los precios.
5. **Funciones.** Con la CLI de Supabase: `supabase functions deploy activar --no-verify-jwt`.
6. **Pruebas.** Antes de publicar: `pruebas/base.sh` (permisos y reglas) y `python3 pruebas/pantallas.py` (app y CRM). Necesitan Postgres, Playwright y psycopg2.

## Roles

| | Dueño | Encargado de cotizar | Trabajador |
| --- | --- | --- | --- |
| Ventas de vulcanización | Sí | Sí | Solo las suyas, de hoy y ayer |
| Anular ventas | Sí | Sí | Solo las suyas, de hoy y ayer |
| Anular trabajos cobrados | Sí | Sí | No |
| Nombre, teléfono y notas de clientes | Sí | Sí | No |
| Rango interno y cotizaciones | Sí | Sí | No |
| Trabajos aprobados | Sí | Sí | Sin precios, no entrega |
| Fila del taller | Sí | Sí | Recibe, toma y marca listo; sin precios, no cobra |
| Informes y registro de cambios | Sí | No | No |
| Precios, equipo y plan | Sí | No | No |

Los permisos se aplican en la base de datos, no solo en la pantalla.

## Ventas y cobros

Una venta no se edita ni se borra. Se registra con la función `venta` y, si hay un error, se anula con un motivo y se registra otra que apunta a la anulada (`ree`). Los trabajos mecánicos y cambios de aceite cobrados siguen la misma regla con `anular_trabajo`: se corrigen las observaciones, no el monto, la fecha, la patente ni el medio de pago. Lo anulado queda a la vista, no suma y aparece en el *Registro de cambios* (tabla `cambios`), que también guarda cambios de precios, fichas, cotizaciones y equipo.

## Trabajo sin conexión

La app anota primero en el equipo y envía en orden (`envia` en `app/app.js`). Si falla la red, reintenta sola; si la base rechaza el cambio, lo quita y dice por qué. La fila del taller necesita conexión.

## Sucursales

Una sucursal es una fila de `empresas` con `matriz`. Usa la suscripción de la matriz y tiene datos y equipo aparte. Se crea desde la ficha del cliente en el CRM. El local elegido viaja en el encabezado `x-taller` y la base comprueba que sea de esa persona.

## Carga del historial

Al abrir se leen los últimos 4 meses, las cotizaciones abiertas y los recordatorios entre 180 días atrás y 60 adelante. Lo anterior se pide por patente, por fecha (Informes) o con *Buscar también en las antiguas*.

## Contraseñas

No se envían correos. El dueño crea el enlace para su equipo en *Precios y ajustes*, y un administrador lo crea para un dueño desde la ficha del CRM. Sirve una vez y vence en 1 día. El CRM tiene verificación en dos pasos en *Equipo y ajustes*.

## Avisos de falla

Las fallas de la app llegan solas a *Errores y mejoras* (`avisar_falla`). El Worker revisa cada hora que la base responda y avisa por correo si no.

## Fila del taller

*Taller ahora* muestra los autos que están adentro: esperando, en trabajo y por cobrar. Cada paso pasa por la función `fila_mover` (migración 009), que bloquea el auto para que dos personas no se pisen y no guarda precios. Al cobrar, el trabajo queda en el historial y el auto sale de la fila. **La migración 009 se aplica antes de publicar la app.** En la muestra sin cuentas, `filaMover` en `app/app.js` sigue las mismas reglas.

Los nombres que aparecen como botones se anotan en *Precios y ajustes*, *Personas del taller*.

## Informes

Solo los ve el dueño. Los ingresos suman las ventas de vulcanización y el historial; una venta con patente está en los dos y se cuenta una vez. Una cotización cuenta como hecha, aceptada o perdida en la fecha en que pasó cada cosa.

## Guía y Academia

La primera vez que alguien entra en un equipo, la app ofrece un recorrido corto. El signo de pregunta abre la ayuda de la pantalla y *Academia* reúne un video por módulo. Los textos y recorridos están en `app/guia.js` y los videos en `app/academia/`. Si cambia una pantalla, corrige sus pasos y vuelve a grabar su video. Se grabaron con los datos inventados de la muestra. La voz es sintética (Kokoro, licencia Apache 2.0).

## Página de inicio

La landing está al comienzo de `app/index.html`, con sus estilos en `app/landing.css`. `app/landing.js` la muestra solo a quien no tiene la sesión iniciada; `/#entrar` abre el ingreso. El precio del plan está escrito en esa página: si cambia, corrige también el total con IVA. Las capturas de `app/landing/` usan los datos inventados de la versión de muestra.

## Datos personales

El dueño puede descargar los datos del taller en *Precios y ajustes*, y descargar o eliminar los de un cliente en la ficha de su patente. Al eliminar, se borra la ficha y los trabajos, ventas y cotizaciones conservan solo fechas y montos.

La política está en `app/privacidad.html` (`/privacidad`). Si cambian los datos que se piden, los proveedores o la razón social, actualízala junto con su versión y fecha.

## Demos y cuentas

No hay registro abierto. La gente llena "Solicitar demo" (enlace directo: `/#demo`), la solicitud llega a la central como lead y `servidor/index.js` (`/api/demo`) avisa por correo a la dirección del secreto `DEMO_CORREO` del Worker `vulcapp`. Esa dirección debe estar verificada en Cloudflare Email Routing, que también reenvía `contacto@vulcapp.cl`. Antes de guardar, el servidor comprueba el captcha gratuito de Cloudflare (Turnstile): la clave pública está en `app/config.js` y la secreta es el secreto `TURNSTILE_SECRETO` del Worker. La base solo acepta solicitudes del servidor, que se identifica con el secreto `DEMO_CLAVE`; la migración 008 guarda su huella. Si el correo falla, la solicitud igual queda en la central. Un lead se convierte en oportunidad, y desde ahí se crean la cuenta de prueba y la cotización del plan anual. Al crear la cuenta de prueba, el CRM genera un PDF (`central/bienvenida.js`) con el correo y una clave de prueba que sirve una vez y vence en 7 días; al entrar con ella, la app pide crear una clave propia. La base solo guarda su huella. Lo procesa `supabase/functions/activar`.

Cuando el cliente paga, *Activar plan* en su ficha (o moverlo a *Ganada*) deja la cuenta activa por los meses elegidos.

## Cuentas de cortesía

Un administrador la activa desde la ficha del cliente en el CRM (`activar_cortesia`). El taller queda activo sin cobro y no suma en ventas ni en la tasa de cierre. Al activar un plan pagado deja de ser cortesía.

## Marca

Logos en `app/marca/`, ícono en `app/icono.svg`. Colores: azul noche `#17212b`, naranja `#ff591f`, blanco. Letra: Inter. Las vistas clara, mixta y oscura están en `app/tema.js` y al inicio de `app/app.css`.

## Áreas del CRM

`admins.rol`: `admin` (todo), `ventas` (comercial) y `soporte` (producto, sin precios ni pagos). Las cuentas se crean en Equipo y ajustes.
