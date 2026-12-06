# RutaRadar

Vigila si tus servicios se ven desde fuera de tu red y, cuando dejan de verse, deja pruebas.

RutaRadar nació para un problema concreto: en España, durante los partidos de fútbol, los operadores bloquean por orden judicial direcciones IP de Cloudflare que comparten miles de webs legales. Si publicas algo en casa con un túnel de Cloudflare, tu servicio deja de responder aunque el túnel diga «HEALTHY». RutaRadar lo detecta, distingue un bloqueo de una caída, te avisa por Telegram o correo y genera informes con sello de tiempo para reclamar.

Sirve igual para cualquier servicio web o puerto TCP que quieras vigilar desde una red concreta.

## Qué hace

- **Estado en tiempo real** de cada servicio, con un mapa de rutas: qué IP responde, cuál no y dónde se corta.
- **Diagnóstico**: accesible, bloqueo parcial, ruta bloqueada, inaccesible, servicio caído, DNS bloqueado o sin conexión a Internet.
- **Avisos** por Telegram (bot propio, con enlace de vinculación único por usuario) y por correo, al confirmarse un incidente, al resolverse, cuando vuelve tu conexión y cuando un certificado está a punto de caducar. También notificaciones del navegador.
- **Incidentes** con duración, IP afectadas, IP que sí respondían y una traza de red (`tracepath`) tomada al empezar.
- **Informes con pruebas**: un ZIP con el informe legible (HTML imprimible), todas las comprobaciones en bruto encadenadas por SHA-256, un script de verificación y un sello de tiempo RFC 3161 de una autoridad externa.
- **Coincidencia con hayahora.futbol**: marca las IP de tus servicios que aparecen en su lista de bloqueos activos.
- **Historial**: tira de 24 horas, tira de 7 días y mapa de calor por día y hora de los últimos 90 días.
- **Varios usuarios**: cada persona tiene sus servicios, avisos e informes. Se entra por invitación; el administrador gestiona cuentas y ajustes del servidor.
- **Acceso** con contraseña o passkeys.
- **Página de estado pública** opcional por usuario, solo con nombre y estado.
- **Exportación** CSV de las comprobaciones y **métricas para Prometheus** (`/metrics`, con token).
- **Bot de Telegram** con `/estado`, `/incidentes`, `/comprobar` e `/informe 7` (te manda el ZIP).
- Seis temas (Autovía, Carretera, Noche, Papel, Alto contraste y Sistema) y tres niveles de movimiento.

## Cómo prueba las rutas

Una «ruta» es el camino desde tu red hasta una dirección IP concreta que sirve tu servicio. Un mismo nombre puede llegar por varias, y un operador puede cortar unas y dejar otras. Por eso cada comprobación hace esto:

1. **Conexión de referencia.** Abre una conexión TCP con 1.1.1.1, 8.8.8.8 y 9.9.9.9. Si ninguna responde, el problema es tu Internet: se registra como «sin conexión» y no se evalúa nada más. Así un corte de tu línea nunca se confunde con un bloqueo.
2. **DNS por tres vías.** Resuelve el nombre con el DNS de tu red y con dos DNS cifrados (DoH de Cloudflare y Google). Si tu DNS falla o devuelve una dirección privada y los cifrados no, es un bloqueo por DNS.
3. **Cada IP por separado.** Para cada dirección que da el DNS: conexión TCP, negociación TLS validando el certificado para tu nombre (SNI) y una petición HTTP. Se guarda el tiempo de cada fase, el código HTTP, el nodo de Cloudflare (`cf-ray`) y el error exacto. Así se distingue si falla la red hasta esa IP, el cifrado (filtrado por SNI) o el propio servicio.
4. **Rutas de control.** Además se prueba el mismo nombre contra direcciones fijas de otros rangos de Cloudflare (que sirven cualquier dominio suyo). Si tu servicio responde por ellas y no por las del DNS, el servicio funciona y lo que está cortado es el camino: eso es exactamente lo que demuestra un bloqueo.

### Qué rutas fijas usar

Las rutas de control solo sirven si están en **rangos distintos** de los que te da el DNS, y conviene cubrir varios, porque los bloqueos van por rangos. Las de fábrica son una por rango, comprobadas contra servicios reales:

| IP | Rango |
|---|---|
| 104.16.0.1 | 104.16.0.0/13 |
| 104.21.0.1 | 104.21.x (mismo /13, otro bloque habitual de los DNS) |
| 172.67.128.1 | 172.64.0.0/13 |
| 162.159.128.1 | 162.159.0.0/16 |
| 188.114.96.1 | 188.114.96.0/20 (el que se ve bloqueado en los partidos) |
| 188.114.97.1 | 188.114.97.x |

No todas las IP de un rango responden (por ejemplo, 172.67.0.1 no), así que si cambias la lista, prueba antes la nueva dirección con `curl --resolve tu.dominio:443:IP https://tu.dominio/`. Si tu servicio no está detrás de Cloudflare, desactiva las rutas de control en ese servicio: no aportan nada.

**Cuál es mejor:** la combinación. Las IP del DNS dicen si *tú* llegas como llegaría cualquiera; las rutas de control dicen *por qué* no llegas. Con solo las primeras no se puede distinguir un bloqueo de una caída; con solo las segundas no se mide lo que ven tus usuarios.

## Pruebas e informes

Cada comprobación se guarda con la huella de la anterior:

```
hash = SHA-256( hash_anterior | fecha_ISO8601 | estado | datos_JSON )
```

Cambiar, borrar o insertar una comprobación rompe la cadena desde ese punto. Al generar un informe se calcula la huella de cada fichero, se escribe un manifiesto y se pide un sello de tiempo RFC 3161 (por defecto a FreeTSA; solo se envía la huella, nunca el contenido). Dentro del ZIP van las instrucciones y un `verificar.py` que comprueba todo sin depender de RutaRadar:

```
python3 verificar.py
openssl ts -verify -data manifiesto.json -in manifiesto.tsr -CAfile cacert.pem -untrusted tsa.crt
```

Es un registro técnico. Para un procedimiento judicial conviene reforzarlo con un prestador de servicios de confianza o un acta notarial.

## Otros usos

- **Monitor de disponibilidad** de servicios propios (web o puerto TCP) con avisos, historial y página de estado pública.
- **Pruebas para reclamar al operador**: los cortes de tu propia conexión quedan registrados con inicio, fin y duración, útiles para pedir la compensación por interrupción del servicio.
- **Detección de censura por DNS** (bloqueos de webs por orden judicial que se hacen en el resolvedor del operador).
- **Diagnóstico de CDN**: qué nodo te sirve (`colo`), latencias por fase y qué rangos responden peor.
- **Avisos de certificados** a punto de caducar.
- **Integración con Grafana** a través de `/metrics`.
- **Comparar redes**: instalado en dos sitios (casa y una segunda línea), cada uno muestra cómo ve tus servicios su operador.

## Instalación

Necesitas Docker. La imagen ocupa unos 90 MB y en reposo usa unos 80 MB de RAM.

```
mkdir ruta-radar && cd ruta-radar
curl -O https://raw.githubusercontent.com/mateof/RutaRadar/main/docker-compose.yml
curl -o .env https://raw.githubusercontent.com/mateof/RutaRadar/main/.env.example
docker compose up -d
```

Abre `http://tu-servidor:4100`. Si no definiste `ADMIN_USERNAME` y `ADMIN_PASSWORD`, la primera visita te pide crear la cuenta de administración. Después, invita a más personas desde **Ajustes → Usuarios**.

La carpeta de datos (`DATA_DIR`) tiene que poder escribirla el usuario `PUID:PGID` del contenedor. Ahí se guardan la base de datos SQLite, los informes y las claves generadas.

El contenedor funciona con el sistema de ficheros en solo lectura, sin capacidades de Linux y sin privilegios nuevos; `tracepath` traza sin permisos especiales.

### Variables principales

| Variable | Para qué |
|---|---|
| `PUBLIC_URL` | Dirección pública con https. Necesaria para passkeys, invitaciones y botones de los avisos. |
| `CHECK_INTERVAL_SECONDS` | Cada cuánto se comprueba todo (60 a 3600; por defecto 120). |
| `RETENTION_DAYS` | Días que se guardan las comprobaciones (los incidentes y los informes no caducan). |
| `ISP` | Tu operador, para la lista de hayahora.futbol: `any`, `movistar`, `digi`, `vodafone`, `orange`, `masmovil`. |
| `TSA_URL` | Autoridad de sellado de tiempo. |
| `METRICS_TOKEN` | Activa `/metrics` con `Authorization: Bearer <token>`. |
| `TELEGRAM_BOT_TOKEN`, `SMTP_*` | Avisos. También se configuran desde la web. |

El resto está comentado en [`.env.example`](.env.example).

### Telegram

1. Crea un bot con @BotFather y copia el token.
2. Pégalo en **Ajustes → Servidor → Telegram** (o en `TELEGRAM_BOT_TOKEN`).
3. Cada usuario pulsa **Vincular Telegram** en sus ajustes. Se abre el bot con un código de un solo uso que caduca en diez minutos y que liga ese chat a su cuenta, y solo a la suya.

### Detrás de un proxy o un túnel

Pon la dirección https en `PUBLIC_URL`. Si publicas RutaRadar con el mismo túnel de Cloudflare que vigila, durante un bloqueo tampoco podrás abrirlo desde fuera de casa: los avisos de Telegram seguirán llegando porque salen de tu red hacia Telegram.

## Desarrollo

Elixir 1.19, Phoenix 1.8 con LiveView, SQLite, Tailwind 4 y daisyUI 5.

```
mix setup
mix phx.server
mix test
```

`mix precommit` compila con avisos como errores, formatea y pasa los tests.

## Créditos

- Tipografía [Overpass](https://github.com/RedHatOfficial/Overpass), con licencia SIL Open Font License (`priv/static/fonts/OFL.txt`).
- Lista de bloqueos de [hayahora.futbol](https://hayahora.futbol). Sus datos reflejan sus propias observaciones y no son una lista oficial.
