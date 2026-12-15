# Bumerán

Programa de fidelidad para negocios locales: premia cada visita con sellos digitales por NFC, recupera por WhatsApp a
quien no vuelve y enseña al dueño quiénes son sus clientes. Web estática (GitHub Pages) + Supabase.

Cada negocio tiene su propio programa independiente: sus sellos, su recompensa, su PIN, su logo y su tema visual.
Ningún negocio puede ver clientes, sellos, canjes ni teléfonos de otro.

- Tarjeta: `https://bumeran.eu/?n=SLUG` (`SLUG` identifica al negocio)
- Privacidad: `https://bumeran.eu/privacidad/?n=SLUG`
- Panel del dueño: `https://bumeran.eu/admin/`

La dirección base se define en un solo sitio del código: `BASE_URL`, en `js/config.js`.

## 1. Supabase

1. Crea un proyecto en supabase.com (región de la UE).
2. En **SQL Editor**, abre una consulta nueva para cada archivo, pégalo entero y pulsa **Run**, en este orden:
   1. `sql/01_schema.sql`: tablas, seguridad y funciones. Solo una vez.
   2. `sql/02_seed.sql`: los primeros negocios, con PIN 1234. Debe devolver 2 filas.
   3. `sql/03_tests.sql`: comprobaciones. Debe decir "Success. No rows returned"; si algo falla, el error
      empieza por `FALLO:`. No deja datos ni toca negocios reales: puedes repetirlo cuando quieras.
3. **Authentication > Users > Add user > Create new user**: email y contraseña del dueño, con **Auto Confirm User** marcado.
4. Vuelve a **SQL Editor** con `sql/04_owner.sql`, cambiando `EMAIL_DEL_DUEÑO` y `SLUG_DEL_NEGOCIO`. Debe devolver 1 fila.
5. En los ajustes de **Authentication**, desactiva que se registren usuarios nuevos. Los clientes no usan Auth.

Supabase puede avisar de que una consulta es "destructiva". En estos archivos es normal: confirma.

**Si la base de datos ya está en uso, no ejecutes `01_schema.sql`**: ejecuta solo `sql/05_actualizacion.sql`, y hazlo
antes de subir la web nueva. Conserva todos los datos. En una instalación nueva el 05 no hace falta.

## 2. Configurar la web

En `js/config.js` pon la URL del proyecto y la clave pública (`anon` o `publishable`), que están en **Project Settings**.
Nunca la `service_role` ni una `secret key`.

Ahí mismo van el contacto y el aviso legal de la portada (`https://bumeran.eu/`, sin `?n=`). Lo que dejes vacío no aparece.

Para probar en el ordenador (no funciona abriendo el archivo con doble clic):

    npx http-server -p 8080 -c-1

y abre `http://localhost:8080/?n=peluqueria-demo`. Los enlaces de "Guardar mi tarjeta" y de baja apuntan siempre a
`BASE_URL`, así que abren la web publicada.

## 3. Publicar en GitHub Pages con bumeran.eu

**Configura el dominio antes de tener clientes reales.** El navegador guarda las tarjetas por dominio: si cambia,
los clientes tendrían que recuperarlas con su teléfono y el PIN.

1. En github.com crea un repositorio **público** llamado `bumeran`, vacío.
2. En esta carpeta, cambiando `TU-USUARIO`:

       git init -b main
       git add .
       git commit -m "Bumerán"
       git remote add origin https://github.com/TU-USUARIO/bumeran.git
       git push -u origin main

3. Verifica el dominio en GitHub: **Settings de tu cuenta > Pages > Add a domain** (te da un registro TXT para el DNS).
   Evita que otra persona lo use en su Pages.
4. En el repositorio: **Settings > Pages > Deploy from a branch > main / (root) > Save**. Después, en **Custom domain**,
   escribe `bumeran.eu` y pulsa **Save**. GitHub añade un archivo `CNAME`: haz `git pull` y no lo borres.
5. En el DNS de tu proveedor, quita los registros A/AAAA que traiga el dominio por defecto y crea:

   | Tipo  | Nombre | Valor |
   |-------|--------|-------|
   | A     | @      | 185.199.108.153 |
   | A     | @      | 185.199.109.153 |
   | A     | @      | 185.199.110.153 |
   | A     | @      | 185.199.111.153 |
   | CNAME | www    | TU-USUARIO.github.io |

6. Cuando GitHub dé el DNS por bueno (puede tardar hasta 24 horas), marca **Enforce HTTPS**.
7. Abre una tarjeta en el móvil y prueba un registro completo.
8. Entra en el panel y **cambia el PIN 1234** de cada negocio: el repositorio es público y cualquiera puede leerlo.

## 4. Grabar la pegatina NFC (NTAG215)

Con la app **NFC Tools**:

1. **Escribir > Añadir un registro > URL / URI**.
2. Escribe la dirección de la tarjeta de ese negocio, por ejemplo `https://bumeran.eu/?n=SLUG`.
3. **Escribir** y acerca la pegatina.
4. Pruébala con un iPhone y un Android, con la pantalla desbloqueada.
5. Cuando todo funcione, bloquéala contra escritura para que nadie la regrabe. Es irreversible.

Si el llavero es metálico hace falta una pegatina NFC "anti-metal". Los iPhone anteriores al XS no leen NFC
sin abrir antes el lector; ten un QR con la misma URL como alternativa.

## 5. Añadir un negocio

    insert into public.businesses (slug, name, pin_hash)
    values ('mi-negocio', 'Mi Negocio', extensions.crypt('4821', extensions.gen_salt('bf')));

Después crea el usuario del dueño y ejecuta `sql/04_owner.sql` con su email y `mi-negocio`. Empieza con el tema de
Bumerán y la recompensa "Recompensa"; el dueño lo personaliza en el panel.

El pie "con Bumerán" solo se cambia desde Supabase:

    update public.businesses set show_powered_by = false where slug = 'mi-negocio';

Modo de ofertas, también solo desde Supabase (`consent` o `existing_customer`, art. 21.2 LSSI; consulta antes a un asesor):

    update public.businesses set offers_mode = 'existing_customer' where slug = 'mi-negocio';

Entra una vez en el panel del negocio para que se cree el icono de su app.

## Cómo funciona

**Sellos y visitas.** El personal elige cuántos sellos dar en cada visita, hasta el máximo del negocio. La espera cuenta
por visita. El canje gasta los sellos más antiguos; los que sobran siguen activos, hasta el doble de los necesarios.

**Marca y animaciones.** El logo de palabra y la forma del bumerán están en `js/logo.js`, y la animación de la portada
(adaptada de la de Carla), en `js/hero.js`. Al sellar, los sellos nuevos rebotan con el color y el icono del negocio
(`playStamps` en `js/card.js`). El rojo (`--accent`) es solo de la marca: en el pie de las tarjetas la tilde va en el
color del negocio.

**Pantalla de inicio.** En Android el manifest lo genera Supabase (`get_manifest`). En iPhone el icono guarda el enlace
personal de la tarjeta, porque allí la app no comparte datos con Safari.

**Registro.** El cliente escribe nombre y teléfono, y el personal pone el PIN. Si el teléfono es nuevo en ese negocio,
se crea la tarjeta con su primer sello; si ya tenía tarjeta, se recupera. Antes del PIN la respuesta es siempre la
misma, así que no se puede averiguar quién es cliente.

**Recuperación.** Con teléfono + PIN, o con el enlace de "Guardar mi tarjeta". Al recuperar con PIN, el móvil anterior
y su enlace dejan de funcionar.

**Un teléfono = un cliente**, pero con una tarjeta y una credencial por negocio: la de uno no abre la de otro.

**Ofertas por WhatsApp**
- El consentimiento es por negocio. Se guardan la fecha de alta, la de baja, la versión y el texto exacto aceptado.
- La casilla solo aparece si el negocio ha rellenado nombre legal, CIF y email.
- Si cambias el texto de la casilla (`private.offers_text`), sube también la versión en `private.grant_offers`.
- Cada mensaje termina con un enlace de baja que funciona sin tarjeta ni PIN.
- El botón abre WhatsApp con el mensaje escrito; enviarlo es cosa del negocio.

**Eliminar cliente** borra la tarjeta de ese negocio con sus sellos, canjes, consentimientos y mensajes. Si no le queda
tarjeta en ningún otro, borra también su teléfono. Las copias de seguridad de Supabase, si las tienes, lo conservan
hasta que caducan.

**Temas.** `js/theme.js` convierte los datos de cada negocio en variables CSS.
- Para añadir una fuente o un icono: lista de `js/theme.js` **y** restricción de la tabla `businesses`. La fuente necesita
  además sus archivos en `fonts/` y su declaración en `css/fonts.css`. El icono necesita
  además su archivo en `img/icons/` y su nombre en `js/i18n.js`.
- El tema por defecto está en `css/base.css` (`:root`) **y** en los `default` de `businesses`: cambia los dos.

## Reglas de seguridad

- Nadie accede a las tablas directamente: solo a las funciones RPC.
- El negocio solo ve el teléfono de clientes que han sellado allí y reciben sus ofertas.
- Por tarjeta: 5 PIN fallidos en 10 minutos, o 15 en 24 horas, la bloquean.
- Por negocio: con 40 fallos en una hora o 100 en 24 horas se paran los registros, las recuperaciones y las tarjetas
  sin sellos. Los clientes habituales siguen sellando.
- Cambiar el PIN borra los fallos del negocio y levanta todos los bloqueos, también el diario.
- El panel avisa a partir de 15 fallos en 24 horas (`PIN_ALERT_FROM` en `js/admin.js`) y siempre que hay bloqueo.

## Antes de abrir al público

- Cada negocio debe revisar su texto de privacidad: el de `js/legal.js` es una plantilla, no asesoramiento legal.
- Como plataforma, previsiblemente serás encargado del tratamiento y necesitarás un contrato con cada negocio.
