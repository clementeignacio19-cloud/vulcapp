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

1. **Supabase.** Crea un proyecto en supabase.com. En *SQL Editor*, pega y ejecuta `supabase/migrations/001_vulcapp.sql` una sola vez.
2. **Correo.** En *Authentication*, deja activada la confirmación de correo. En *URL Configuration*, pon la dirección de tu app como *Site URL* y agrégala en *Redirect URLs*. Antes de vender, conecta un SMTP propio.
3. **Conexión.** En `app/config.js` pega la *Project URL* y la clave pública (*anon* o *publishable*). Luego ejecuta `./copiar.sh`. Nunca pongas la clave *service_role* ni *secret* en estos archivos.
4. **Tu acceso a la central.** Crea tu cuenta en la app y ejecuta en *SQL Editor*, con tu correo:
   `insert into admins select id from auth.users where email='tu@correo.cl';`
   Luego entra a la central y define los precios.
5. **Mercado Pago.** Crea una aplicación en Mercado Pago Developers. Parte con las credenciales de prueba.
6. **Funciones.** Con la CLI de Supabase:
   ```
   supabase link --project-ref TU_PROYECTO
   supabase secrets set MP_ACCESS_TOKEN=... MP_WEBHOOK_SECRET=... APP_URL=https://tu-app/
   supabase functions deploy suscripcion
   supabase functions deploy mp-webhook --no-verify-jwt
   ```
7. **Webhook.** En Mercado Pago, agrega `https://TU_PROYECTO.supabase.co/functions/v1/mp-webhook` y marca *Planes y suscripciones*. La clave secreta que te entrega es `MP_WEBHOOK_SECRET`.
8. **Prueba.** Haz una suscripción completa con un comprador de prueba antes de usar credenciales reales.

## Roles

| | Dueño | Encargado de cotizar | Trabajador |
| --- | --- | --- | --- |
| Ventas de vulcanización | Sí | Sí | Sí |
| Rango interno y cotizaciones | Sí | Sí | No |
| Trabajos aprobados | Sí | Sí | Sin precios, no entrega |
| Fila del taller | Sí | Sí | Recibe, toma y marca listo; sin precios, no cobra |
| Informes | Sí | No | No |
| Precios, equipo y suscripción | Sí | No | No |

Los permisos se aplican en la base de datos, no solo en la pantalla.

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

El dueño puede descargar los datos del taller en *Precios y ajustes*, y descargar o eliminar los de un cliente en la ficha de su patente. Al eliminar, se borran la ficha y el historial; las ventas y cotizaciones conservan los montos sin datos personales.

La política está en `app/privacidad.html` (`/privacidad`). Si cambian los datos que se piden, los proveedores o la razón social, actualízala junto con su versión y fecha.

## Demos y cuentas

No hay registro abierto. La gente llena "Solicitar demo" (enlace directo: `/#demo`), la solicitud llega a la central como lead y `servidor/index.js` (`/api/demo`) avisa por correo a la dirección del secreto `DEMO_CORREO` del Worker `vulcapp`. Esa dirección debe estar verificada en Cloudflare Email Routing, que también reenvía `contacto@vulcapp.cl`. Antes de guardar, el servidor comprueba el captcha gratuito de Cloudflare (Turnstile): la clave pública está en `app/config.js` y la secreta es el secreto `TURNSTILE_SECRETO` del Worker. La base solo acepta solicitudes del servidor, que se identifica con el secreto `DEMO_CLAVE`; la migración 008 guarda su huella. Si el correo falla, la solicitud igual queda en la central. Un lead se convierte en oportunidad, y desde ahí se crea la cuenta de prueba, la cotización y el link de pago (`supabase/functions/link-pago`). Al crear la cuenta de prueba, el CRM genera un PDF (`central/bienvenida.js`) con el correo y una clave de prueba que sirve una vez y vence en 7 días; al entrar con ella, la app pide crear una clave propia. La base solo guarda su huella. Lo procesa `supabase/functions/activar`.

Cuando el cliente paga por adelantado, *Activar plan* en su ficha (o moverlo a *Ganada*) deja la cuenta activa por los meses elegidos.

## Marca

Logos en `app/marca/`, ícono en `app/icono.svg`. Colores: azul noche `#17212b`, naranja `#ff591f`, blanco. Letra: Inter. Las vistas clara, mixta y oscura están en `app/tema.js` y al inicio de `app/app.css`.

## Áreas del CRM

`admins.rol`: `admin` (todo), `ventas` (comercial) y `soporte` (producto, sin precios ni pagos). Las cuentas se crean en Equipo y ajustes.
