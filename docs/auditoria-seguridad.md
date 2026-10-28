# Auditoría de seguridad y plan de pruebas — Serenity

Fecha: 22 de octubre de 2026.
Alcance: `firestore.rules`, `lib/`, `functions/`, y las pruebas existentes.

> **Estado (22-10-2026): funciones y reglas DESPLEGADAS, `--plan` aplicado
> (16 perfiles). Falta publicar la app y, después, `--claves` (33 perfiles
> con la contraseña todavía en el perfil).**
>
> El primer `firebase deploy --only functions` falló en 14 de 15 funciones
> con "container failed to start" y ningún error del código en los logs:
> el módulo cargaba en limpio en 0,6 s. Era Google levantando 15 a la vez.
> Por tandas salió a la primera. Si vuelve a pasar, no es el código.
>
> ⚠️ **Secuela: una función CREADA en un despliegue que falla queda sin
> permiso público.** `validarClaveNino` nació en ese despliegue fallido y
> la CLI nunca llegó a darle `allUsers → run.invoker`. La app recibía
> `[firebase_functions/unauthenticated]` aunque hubiera sesión. Cómo se ve:
> `curl -X POST .../validarClaveNino` devolvía **403 con una página HTML de
> Google**, mientras `vincularNino` devolvía **401 con nuestro JSON**
> ("Debes iniciar sesión"). Arreglo: `firebase functions:delete` y volver a
> desplegarla, para que se cree limpia (un despliegue de actualización no
> pone el permiso). El detalle de cada hallazgo, más abajo, describe el problema
> tal como se encontró; lo que se hizo está en esta primera sección.

## Estado de los arreglos

Resultado tras los arreglos, todo contra el emulador:

```
pruebas-reglas:  137 pasaron · 0 fallaron   (antes: 93 · 20)
flutter test:    9/9
flutter analyze: 0 errores (los 2 warnings de siempre)
functions:       cargan las 15; autoprueba de categorías OK
```

Además de los 60 ataques, el bloque F tiene ahora **24 casos "(legítimo)"**:
lo que tiene que seguir funcionando con las reglas nuevas (el reinicio de
medianoche del tiempo, crear perfil + contraseña en un lote, el padre que
agrega y apaga un canal, otra cuenta en el mismo teléfono, el mes nuevo de
uso…). Un arreglo que rompe el uso normal no es un arreglo.

| Hallazgo | Qué se hizo | Dónde |
|---|---|---|
| **C-1** canal propio | `canales.create` exige que el perfil sea de quien crea y que `uid_nino` coincida; `update` no cambia de niño. El cliente además descarta canales de otro padre | reglas · `videos_nino_service.dart` |
| **A-1** tiempo | Mismo día: el consumo solo sube y los avisos no se tocan. La fecha solo avanza, como mucho hasta mañana (UTC) | reglas |
| **A-2** contraseña | Vive en `ninos/{id}/privado/clave`, que solo lee el padre. Se valida en el servidor (`validarClaveNino`), con tope de 10 fallos cada 15 min | reglas · `index.js` · `firestore_service.dart` · tarjeta del padre · `migrar-seguridad.js` |
| **A-3** Premium | `recalcularAccesoHijos` copia `plan_premium` y su vencimiento al perfil; el niño lo lee de ahí (`esPremiumParaNino`). Solo el servidor lo escribe | `index.js` · `premium_service.dart` · reglas |
| **M-1** perfil sin vincular | Solo lo lee el teléfono que lo creó (queda abierto para los del APK viejo, sin `uid_nino`) | reglas |
| **M-2 / M-3** uso diario | `create` exige que coincida con el perfil: id del documento, `id_padre`, y que escriba su padre o su teléfono | reglas |
| **M-4** sesiones | El id lleva el uid (`{device}_{tipo}_{uid}`) y solo el dueño actualiza. `notificarAlPadre` manda a cada teléfono solo a su sesión más reciente | reglas · `firestore_service.dart` · `index.js` |
| **M-5** galería | El niño elige sus youtubers (hasta 50), salvo que el padre los apague | reglas |
| **M-6** `id_padre` guardado | Al reabrir se usa el `id_padre` que trae el perfil | `splash_screen.dart` |
| **M-7** lista vacía muda | El provider guarda el error y las dos pantallas lo muestran | `parent_provider.dart` · cuerpos |
| **M-8** cuota | 60 canales sin caché por cuenta y día | `index.js` |
| **B-1** valores al crear | El perfil nace sin categorías ni campos del plan | reglas |
| **B-2** `tiempo_uso` | Solo el uid propio; el niño dejó de escribir ahí (nadie lo lee) | reglas · `child_home_screen.dart` |
| **B-3** fuerza bruta | 20 intentos de vinculación por cuenta y hora | `index.js` |
| **B-4** notificaciones | `deviceId` y token se piden por separado | `role_selection_screen.dart` |
| **B-5** reporte | Cada mes se lee aislado | `uso_service.dart` |
| **B-6** log | El token FCM ya no se imprime | `notification_service.dart` |
| **Nuevo** | `serviceAccountKey.json` se subía con cada despliegue de funciones: ahora está en el `ignore` de `firebase.json` | `firebase.json` |
| B-7, B-8 | Sin cambios: B-7 es una decisión consciente; B-8 es un renombrado sin efecto en el comportamiento | — |

### ⚠️ Orden de despliegue — importa

1. **`firebase deploy --only functions`** — primero: la app nueva valida
   la contraseña con `validarClaveNino`, y sin ella nadie sale de su perfil.
2. **`node functions/migrar-seguridad.js --plan`** — copia el plan a los
   hijos ya existentes. Sin esto, A-3 solo se arregla cuando el plan de cada
   padre cambie. (Sin bandera, el script solo cuenta.)
3. **`firebase deploy --only firestore:rules`** — compatible con el APK
   viejo: sigue leyendo la contraseña del perfil porque todavía está ahí.
   Lo único que el APK viejo pierde es crear una sesión **nueva** (las
   existentes siguen) y escribir en `tiempo_uso` desde el niño.
4. **Publicar la app.**
5. **`node functions/migrar-seguridad.js --claves`** — SOLO cuando la
   versión mínima en Play Console sea la nueva. Es lo que borra la
   contraseña del perfil; el APK viejo la busca ahí y, sin ella, sus niños
   no podrían salir del perfil. Hasta este paso, **A-2 sigue abierto para
   los perfiles que ya existían**.

### Lo que sigue abierto, a sabiendas

- **A-1, un día de margen.** El niño puede adelantar `limite_fecha` UN día
  para reiniciar antes de tiempo (como mucho, el doble de tiempo un día).
  Cerrarlo del todo exige que el reinicio de medianoche lo haga el
  servidor. El margen existe porque el servidor va en UTC y un teléfono en
  otra zona horaria ya puede estar en "mañana".
- **Familia de una sola cuenta.** Si el niño usa la cuenta del padre, para
  las reglas ES el padre: puede todo lo que puede el padre. No tiene
  arreglo en reglas; es la razón de ser de las cuentas separadas.
- **Sin conexión, el niño con CUENTA PROPIA no sale de su perfil con
  contraseña** (A-2): la comprobación es del servidor. Antes funcionaba sin
  red porque el teléfono tenía el hash — que era justo el problema.
  En la familia de **una sola cuenta** sí funciona sin red: ese teléfono es
  el padre y puede leer la contraseña, así que si el servidor no responde se
  compara en el teléfono con lo que haya en caché
  (`_validarEnEsteTelefono`). La caché se llena en la primera comprobación
  en línea. Probado en el emulador (bloque A, casos "una cuenta").
- **M-1 para perfiles sin `uid_nino`** (APK viejo) y para los **liberados**
  (`liberarPerfilesDelDispositivo` pone `uid_nino: null`): siguen legibles
  por quien conozca su id. Se cierra al quitar la rama transitoria.
- **App Check** sigue sin configurar. Los topes de B-3 y M-8 son por cuenta;
  con App Check serían además por app legítima.
- **`migrar-seguridad.js` no se probó.** Escribe en producción y la regla de
  esta auditoría prohíbe tocarla. Por defecto solo cuenta: correrlo sin
  bandera primero es la prueba.

## Método

- **Fase 1 — Reglas.** 60 casos de ataque nuevos (bloque **F** de
  `pruebas-reglas/pruebas.js`), ejecutados **solo contra el emulador de
  Firestore** (proyecto `serenity-test`, nunca `serenity-bfead`). Cada caso
  afirma el comportamiento seguro: un ❌ es un ataque que funcionó.
- **Fase 2 — Código.** Lectura sin ejecutar.
- **Fase 3 — Funcionamiento.** `flutter analyze`, `flutter test`, y la
  comprobación del orden de la lista.

Cada hallazgo dice **cómo se verificó**: el caso de prueba que lo demuestra
(su etiqueta entre corchetes, p. ej. `[C2]`), o "solo lectura de código, sin
verificar".

### Resultado de la fase 1

```
npx firebase emulators:exec --only firestore --project serenity-test "node pruebas-reglas/pruebas.js"
93 pasaron · 20 fallaron
```

- Bloques A–E (los 53 de antes): **53/53 en verde**. Nada se rompió.
- Bloque F (ataques): **40 bloqueados, 20 funcionaron**. Los 20 son los
  hallazgos de abajo; 19 son de seguridad y 1 es funcional (`[I]`).
- Dos ❌ de la primera corrida eran **falsos positivos** de la propia prueba
  (escribir `dentro_del_plan: true` sobre un documento que ya lo tenía en
  `true` no cambia nada y la regla, que compara antes y después, lo deja
  pasar). Se corrigió la semilla; esos casos ahora pasan.

---

## Hallazgos

### CRÍTICA

#### C-1. El niño puede meterse cualquier canal de YouTube en su propio feed

- **Qué puede hacer un atacante:** desde el teléfono del niño, con su propia
  sesión, crear un documento en `canales` con `id_padre` = su propio uid y
  `uid_nino` = su uid; su consulta normal de canales lo recoge y la app le
  sirve los videos de ese canal — cualquier canal de YouTube, sin que el
  padre lo autorice ni lo vea en su vista previa.
- **Por qué pasa:** la regla de creación de `canales` solo exige
  `id_padre == miUid()`. No comprueba que quien crea sea el padre **del
  niño** al que apunta el canal (`id_nino`). El niño cumple la condición
  poniéndose a sí mismo como padre.
- **Cómo se verificó:** `[C2]` en el emulador — la creación pasa, y la
  consulta exacta que usa la app (`firestore_service.dart:1481`:
  `id_nino` + `activo` + `uid_nino`) devuelve ese canal. El último tramo
  (que `videosDeCanal` sirva los videos y el reproductor los muestre) es
  **lectura de código, sin verificar**: `_traerCanalesDelPadre` solo filtra
  por `id_categoria`, que el niño elige.
- **Requisito del atacante:** su propia sesión de Firebase y una herramienta
  que hable con Firestore fuera de la app (REST o un APK modificado). Es lo
  que hace un adolescente curioso, no un experto.
- **Arreglo propuesto:** en `canales`, `allow create` exige además que el
  perfil del niño sea del que crea:
  `get(/databases/$(database)/documents/ninos/$(request.resource.data.id_nino)).data.get('id_padre', null) == miUid()`
  y que `uid_nino` coincida con el del perfil. Cuesta una lectura por
  creación de canal (rara). Además, en el cliente, descartar canales cuyo
  `id_padre` no sea el `id_padre` del perfil.

### ALTA

#### A-1. El niño puede reiniciar su tiempo de pantalla y silenciar los avisos

- **Qué puede hacer un atacante:** el niño pone `consumido_segundos: 0` (o
  mueve `limite_fecha` a ayer, y la app reinicia el consumo) y vuelve a
  tener todo el límite del día, cuantas veces quiera. Además puede poner
  `aviso_5min_enviado` / `aviso_fin_enviado` en `true` para que el padre no
  reciba las notificaciones.
- **Por qué pasa:** los cuatro campos están en la lista blanca
  `soloCamposDelNino()`, sin ninguna condición sobre el valor.
- **Cómo se verificó:** `[5]` en el emulador — las tres escrituras pasan.
  (`limite_activo` y `limite_minutos` sí están protegidos: esos casos
  pasan.)
- **Arreglo propuesto, con una trampa:** la app del niño escribe
  **legítimamente** `consumido_segundos: 0`, `limite_fecha` y
  `aviso_*: false` al empezar un día nuevo (`reiniciarConsumoDiario`, en
  `firestore_service.dart`). La regla no puede prohibir bajar el consumo sin
  más. Lo que sí puede exigir:
  - con la **misma** `limite_fecha`, `consumido_segundos` no baja y los
    `aviso_*` no cambian;
  - `limite_fecha` solo **avanza** (las fechas `yyyy-MM-dd` se comparan bien
    como texto).
  - ⚠️ No comparar con `request.time` a secas: va en UTC, y en Colombia
    (UTC-5) el "día nuevo" del servidor empieza a las 7 p. m. Sin ese
    detalle, la regla bloquearía el reinicio legítimo cinco horas al día.
  - Aun así queda un hueco: adelantar `limite_fecha` a mañana para
    reiniciar hoy. Cerrarlo del todo exige mover el reinicio al servidor
    (que la Cloud Function, no el niño, ponga el consumo a cero), y es una
    decisión de diseño más grande.

#### A-2. El niño puede leer la contraseña de su propio perfil

- **Qué puede hacer un atacante:** leer `password_visible` (la contraseña en
  texto plano) y `password_hash` de su propio documento. Con eso sale del
  perfil, entra al modo de gestión del dispositivo o se pasa a otro perfil.
- **Por qué pasa:** el dispositivo del niño tiene permiso de `get` sobre su
  perfil (lo necesita para funcionar), y en Firestore **no existen las
  lecturas por campo**: quien lee el documento lee todos sus campos. El
  comentario de `firestore_service.dart` ("las reglas solo dejan leer el
  documento al padre dueño") es falso desde que existe `uid_nino`.
- **Cómo se verificó:** `[6]` en el emulador — lee `"1234"` y el hash.
  Además, el hash es SHA-256 **sin sal** de una clave corta: aunque no
  existiera la copia legible, se rompe por fuerza bruta en segundos (solo
  lectura de código).
- **Arreglo propuesto:** mover `password_hash` y `password_visible` a un
  documento que el niño no pueda leer — p. ej. `ninos/{id}/privado/clave`
  con `allow read, write: if` solo el padre — y validar la contraseña en el
  servidor (callable) o, como mínimo, desde el documento privado. La clave
  de eliminación ya se hace así (vive en `padres/`) y por eso `[6]` la da
  por protegida.

### MEDIA

#### M-1. Un perfil sin vincular lo lee cualquiera que conozca su id

- **Qué puede hacer un atacante:** con el id de un perfil todavía sin
  vincular, leer nombre, fecha de nacimiento, **contraseña** y **código de
  vinculación**; con el código, llamar a `vincularNino` antes que el padre
  real y quedarse con ese perfil.
- **Por qué pasa:** `allow get` admite `id_padre == null` para que el
  teléfono del niño siga el perfil mientras espera. La regla no exige que
  quien lee sea `uid_nino`. Lo mismo vale para un perfil al que **le falte**
  el campo `id_padre`: `.get('id_padre', null)` lo trata como sin vincular.
- **Cómo se verificó:** `[A]` y `[H]` (campo ausente) en el emulador.
- **Atenuante:** los ids son aleatorios de 20 caracteres (`add()`), y la
  consulta por código sí está cerrada (`[8]` pasa). Hay que conocer el id.
- **Arreglo propuesto:** la rama sin dueño, solo para
  `resource.data.get('uid_nino', null) == miUid()`. Los perfiles del APK
  viejo sin `uid_nino` perderían esa vía; convive con la rama transitoria
  de `create` y se puede quitar a la vez.

#### M-2. Cualquiera puede escribir en el uso diario de un niño ajeno… del mes que viene

- **Qué puede hacer un atacante:** crear `uso_diario/{ninoId}_{mes futuro}`
  con `id_padre` = la víctima y `uid_nino` = él mismo. Desde ese momento,
  el niño real **no puede registrar su uso** ese mes (la regla de `update`
  no le reconoce) y el atacante puede escribir horas falsas que el padre
  víctima verá en su reporte.
- **Por qué pasa:** `allow create` acepta si `id_padre` **o** `uid_nino` es
  quien escribe; basta con ponerse a sí mismo en uno de los dos.
- **Cómo se verificó:** `[D]` en el emulador — la creación pasa y la
  escritura legítima del niño se rechaza después.
- **Atenuante:** hay que conocer el id del niño.
- **Arreglo propuesto:** en `create`, comprobar contra el perfil:
  `get(.../ninos/$(request.resource.data.id_nino))` y exigir que
  `id_padre` y `uid_nino` coincidan con los del perfil, y que el id del
  documento empiece por ese `id_nino`.

#### M-3. El niño puede esconder su uso a su padre

- **Qué puede hacer un atacante:** el niño crea el documento de un mes nuevo
  con `id_padre` = otro uid (su propio uid u otra familia). El padre ya no
  lo puede leer — el reporte semanal sale vacío — y la regla de `update`
  impide corregirlo después; solo `reparar-duenos.js` lo destraba.
- **Cómo se verificó:** `[7]` en el emulador (dos casos).
- **Arreglo propuesto:** el mismo de M-2.

#### M-4. Cualquiera con cuenta puede secuestrar la sesión de otro dispositivo

- **Qué puede hacer un atacante:** sobrescribir `sesiones/{device_id}_{tipo}`
  de otro usuario con su propio `id_usuario` y otro `device_token`: el
  padre víctima **deja de recibir las notificaciones** (límite de tiempo,
  vinculación).
- **Por qué pasa:** `allow update` mira solo lo que se escribe
  (`request.resource.data.id_usuario == miUid()`), no de quién era el
  documento.
- **Cómo se verificó:** `[E]` en el emulador.
- **Atenuante:** hay que conocer el `device_id` de la víctima.
- **Arreglo propuesto:** separar `create` de `update`; en `update`, exigir
  además `resource.data.get('id_usuario', null) == miUid()`.

#### M-5. (Funcional) La galería del niño no puede guardar con cuenta propia

- **Qué pasa:** con cuentas separadas, el niño elige youtubers en la galería
  y al guardar recibe PERMISSION_DENIED: `youtubers_seleccionados` no está en
  `soloCamposDelNino()`. Con una sola cuenta funciona, por eso no salta.
- **Cómo se verificó:** `[I]` en el emulador.
- **No es un hueco:** la regla hace lo que dice (`[4]` confirma que el niño
  no se cambia la selección). Es una decisión pendiente: o el niño elige
  sus youtubers (y el campo entra en la lista blanca, idealmente acotado a
  ids de `canales_youtubers`), o la galería pasa a ser solo del padre.

### BAJA

#### B-1. El dispositivo crea su perfil con valores elegidos por él

- **Qué puede hacer un atacante:** al crear su perfil (paso normal antes de
  vincular), ponerse ya todas las `categorias_permitidas`, o
  `dentro_del_plan: true`.
- **Cómo se verificó:** `[B]` en el emulador.
- **Por qué es baja:** `vincularNino` sobrescribe `dentro_del_plan`, las
  categorías premium se filtran por plan al leer, y el padre ve las
  categorías marcadas al configurarlas. Pero si nunca entra a configurarlas,
  el niño se queda con las que se puso él.
- **Arreglo propuesto:** en `allow create`, exigir
  `request.resource.data.get('categorias_permitidas', []).size() == 0` y la
  ausencia de `dentro_del_plan`.

#### B-2. `tiempo_uso` acepta cualquier escritura de cualquier usuario

- **Qué puede hacer un atacante:** llenar la colección de basura (costo de
  almacenamiento). Nadie la lee.
- **Cómo se verificó:** `[G]` en el emulador.
- **Arreglo propuesto:** si ya nada escribe ahí, `allow create: if false`.

#### B-3. `vincularNino` no limita los intentos

- **Qué puede hacer un atacante:** probar códigos en bucle. Con 36⁶ ≈ 2.176
  millones de combinaciones y pocos perfiles esperando a la vez, acertar es
  improbable, pero nada lo frena y App Check no está activado.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** App Check (ya está en pendientes) y un contador de
  intentos fallidos por uid en la función.

### Lo que la fase 1 confirmó que SÍ está bien

Los 40 ataques bloqueados, en resumen: el niño no lee ni lista perfiles de
otra familia, ni con filtros maliciosos (`id_padre == null`,
`codigo_vinculacion`); no lee ni escribe documentos de padres; no escribe
`uid_nino`, `dentro_del_plan` ni `es_dispositivo_nino`; no cambia
categorías, youtubers, `youtubers_habilitados` ni `videos_ocultos`; no
apaga `limite_activo` ni sube `limite_minutos`; no lee la clave de
eliminación ni se quita `requiere_clave_eliminacion`; no se vincula
escribiendo `id_padre`; no borra nada. Un padre no lee ni lista niños o uso
de otra familia (tampoco con `list` sin filtro: la rama `resource == null`
de `uso_diario` **no** abre el `list`), y no se pone Premium ni
`dentro_del_plan`.

**Trampa de `resource.data.campo` directo:** el único uso sin `.get()` está
en `sesiones` (`request.resource.data.id_usuario`). Con el campo ausente
deniega (`[H]`), que es el fallo seguro; la escritura legítima funciona.
El caso del campo ausente en `ninos.id_padre` es M-1.

---

## Hallazgos de la fase 2 (código) y la fase 3 (funcionamiento)

Misma escala. Ninguno se probó en un dispositivo.

### ALTA

#### A-3. (Funcional) Con cuentas separadas, el hijo de una familia Premium recibe el plan gratis

- **Qué pasa:** en el teléfono del niño, `PremiumService.esPremium(padreId)`
  lee `padres/{padre}`, que las reglas le prohíben. El `catch` responde
  `false` —fallar hacia gratis, a propósito—, así que
  `obtenerCategoriasNino` quita las categorías Premium y
  `obtenerYoutubersNino` recorta a 3 youtubers. **El padre paga y su hijo no
  recibe lo pagado.** Y la vista previa del padre, que sí lee su documento,
  muestra una lista que no coincide con la del hijo.
- **Cómo se verificó:** la mitad de reglas con `[2]` en el emulador (el
  niño no lee `padres/{padre}`); la cadena del cliente
  (`videos_nino_service.dart` → `obtenerCategoriasNino` →
  `PremiumService.esPremium` → `catch (_) return false`) por lectura de
  código, sin verificar en dispositivo.
- **Arreglo propuesto:** el patrón que ya existe para el acceso al perfil:
  que el servidor copie el estado del plan al documento del niño (p. ej.
  `plan_premium`, escrito por `recalcularAccesoHijos`, solo servidor) y que
  el teléfono del niño lo lea de ahí. No abrir `padres/`.

### MEDIA

#### M-6. Al reabrir la app, el niño usa un `id_padre` guardado en el teléfono

- **Qué pasa:** `splash_screen.dart:261` entra con
  `ninoGuardado['idPadre']` (SharedPreferences) aunque acaba de leer el
  documento del niño, que trae el `id_padre` real. Si el perfil cambió de
  padre (liberado y vuelto a vincular), `UsoService.registrar` crea el
  `uso_diario` del mes con el padre viejo —la regla de `create` lo acepta
  (M-2)— y el padre real no ve ese mes. Es la misma familia de bug que
  `bug-padreid-ambiguo.md`.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** usar `nino['id_padre']` cuando la lectura tuvo
  éxito, y actualizar lo guardado.

#### M-7. La lista de niños sigue tragándose los errores

- **Qué pasa:** `parent_provider.dart:43` y `:76` (`cargarNinos`,
  `cargarNinosDelDispositivo`) tienen `catch (_) {}`. Un permiso denegado o
  un fallo de red deja la lista vacía —"No hay niños vinculados"— sin una
  línea en el log. Es el `catch` que `bug-padreid-ambiguo.md` señala como
  la mitad de aquel bug: las consultas de abajo se aislaron, pero este
  quedó.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** guardar el error en el provider y mostrarlo con
  `MensajesError.para(e)`, como ya hace la pantalla de videos.

#### M-8. Cualquier cuenta puede gastar la cuota diaria de YouTube

- **Qué puede hacer un atacante:** llamar a `videosDeCanal` en bucle con
  canales distintos. Solo pide sesión; la caché es por canal, así que cada
  canal nuevo cuesta cuota. Agotada la cuota (10.000 unidades), ese día
  falla la carga del catálogo y de los canales del padre **para todos**.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** App Check (`enforceAppCheck: true`) y un límite de
  llamadas por uid y por día.

### BAJA

#### B-4. Fallo silencioso de notificaciones si no hay token FCM

- **Qué pasa:** en `role_selection_screen.dart:298`, si
  `NotificationService.getToken()` falla, el `catchError` descarta **las
  dos** respuestas —también el `deviceId`, que sí llegó— y `guardarSesion`
  sale sin guardar porque el id viene vacío. El padre no recibe
  notificaciones y nada lo dice.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** pedir los dos por separado y guardar la sesión
  aunque el token venga vacío.

#### B-5. Un mes ilegible tumba el reporte semanal entero

- **Qué pasa:** `UsoService.semanaDe` lee hasta dos meses con un
  `Future.wait` sin aislar. Si uno es ilegible (M-3), falla todo y la
  tarjeta dice "No pudimos cargar el reporte", sin causa. Amplifica M-3.
- **Cómo se verificó:** solo lectura de código, sin verificar.
- **Arreglo propuesto:** aislar cada lectura, como en
  `ninosAbriblesEnEsteDispositivo`.

#### B-6. El token FCM se imprime completo en el log

- **Qué pasa:** `notification_service.dart:73` y `:150`. `debugPrint`
  **sí** imprime en release (va a logcat). Otras apps no leen logcat desde
  Android 4.1, así que el riesgo real es bajo (depuración USB, informes de
  error).
- **Cómo se verificó:** solo lectura de código. No hay otros datos
  sensibles en logs: ni correos, ni hashes, ni contraseñas.
- **Arreglo propuesto:** quitar esas dos líneas o envolverlas en
  `if (kDebugMode)`.

#### B-7. Con la red caída, la pantalla de roles muestra "Padres" a una cuenta de niño

- **Qué pasa:** `role_selection_screen.dart:214` muestra todo si la consulta
  falla y no hay caché. Es una decisión consciente (está comentada) y no
  abre nada: `vincularNino` rechaza en el servidor a las cuentas marcadas.
- **Cómo se verificó:** solo lectura de código.
- **Arreglo propuesto:** ninguno obligatorio; se deja anotado.

#### B-8. `ChildrenListScreen.padreId` sigue significando dos cosas

- **Qué pasa:** se arregló por dentro (`_uidCuenta`, `_padreDe`), pero el
  parámetro conserva el nombre y recibe la cuenta desde
  `role_selection`/`splash` y el dueño del perfil desde `child_home`. El
  próximo que use `widget.padreId` ahí repite el bug.
- **Cómo se verificó:** solo lectura de código.
- **Arreglo propuesto:** renombrarlo, o quitarlo y leer `FirebaseAuth`
  directamente.

### Secretos en el APK

No hay claves de servidor en `lib/` ni en `android/`: la de YouTube vive
como secreto de Cloud Functions (`YOUTUBE_API_KEY`). En el repositorio está
`android/app/google-services.json`, cuya API key **es pública por diseño**
en Firebase; la protegen las reglas y, cuando exista, App Check.
`serviceAccountKey.json` y `key.properties` no están en el control de
versiones (comprobado con `git ls-files`).

### Reglas que conceden por ausencia de condición

`canales.create` (C-1), `uso_diario.create` (M-2, M-3), `sesiones.update`
(M-4), `ninos.get` con `id_padre` nulo o ausente (M-1), `ninos.create` sin
límites de contenido (B-1) y `tiempo_uso.create` (B-2). Fuera de eso, no
hay ningún `allow` sin condición salvo las colecciones del catálogo, que
solo piden sesión y son de solo lectura.

### Fase 3 — funcionamiento

- **`flutter analyze`: 0 errores.** 2 warnings anteriores a esta auditoría
  (`_navigatorKey` y `keyboardType` sin uso) y 585 infos.
- **`flutter test`: 9/9 en verde.** Se agregaron 3 pruebas en
  `test/videos_nino_service_test.dart`:
  - **ciclo 1-2-1**: seis vueltas seguidas dan exactamente canal del padre ·
    catálogo · catálogo · youtuber. ✅ Intacto.
  - **padre = hijo**: las mismas listas en distinto orden de entrada dan el
    mismo orden de reproducción. ✅
  - **rebarajado diario**: otro día da otro orden. ✅
- **Matices del ciclo**, por diseño y ya documentados: los videos que el
  padre fija van primero y rompen el ciclo en ese tramo; los que quita dejan
  huecos; y durante una sesión `fusionarEnCurso` conserva lo ya visto. Padre
  e hijo solo coinciden si los dos teléfonos ven el mismo conjunto de videos
  — **con cuentas separadas y Premium no es así (A-3)**.
- **Qué cubren las pruebas de Dart:** solo las funciones puras de
  `VideosNinoService` y un `widget_test` que es un marcador vacío. **No
  cubren:** pantallas, providers, `FirestoreService`, autenticación ni
  `limite_tiempo_service.dart`, que es lógica pura y se podría probar sin
  Firestore (las "32 comprobaciones" de `limite-tiempo-serenity.md` fueron
  una simulación, no una prueba que viva en `test/`).

---

## Resumen

| Gravedad | Hallazgos |
|---|---|
| Crítica | C-1 canal propio del niño |
| Alta | A-1 tiempo de pantalla · A-2 contraseña legible · A-3 Premium no llega al niño (funcional) |
| Media | M-1 perfil sin vincular · M-2 uso ajeno · M-3 esconder uso · M-4 sesiones · M-5 galería (funcional) · M-6 `id_padre` guardado · M-7 lista vacía muda · M-8 cuota |
| Baja | B-1 a B-8 |

Orden sugerido: **C-1, A-1 y A-2** (los tres los explota el propio niño con
su sesión), luego **A-3** (afecta a clientes que pagan), y después M-2 y
M-3 juntos, que comparten arreglo.

## Lo que NO probé

- **Nada contra el proyecto real `serenity-bfead`**, por regla de la
  auditoría. En particular, **no sé cuántos documentos reales** están hoy
  en el estado de M-1 (perfiles sin `id_padre` o sin vincular), M-3 (meses
  de `uso_diario` con un `id_padre` ajeno) o B-1. Contarlos exige leer
  producción; `functions/auditoria-datos.js` podría hacerlo en modo lectura
  cuando lo autorices.
- **Las Cloud Functions no corrieron.** Solo se usó el emulador de
  Firestore. `vincularNino`, `videosDeCanal`, `avisarLimiteTiempo` y
  `recalcularAccesoHijos` se revisaron leyendo código. Por eso C-1 está
  verificado hasta la consulta de canales y no hasta "el video se
  reproduce", y B-3 y M-8 no tienen prueba. Probarlas exige el emulador de
  Functions + Auth, con las dependencias de `functions/` y sin la clave
  real de YouTube.
- **La fuerza bruta de códigos (B-3)** no se ejecutó: sin la función
  corriendo no tiene sentido en el emulador, y contra producción está
  prohibido.
- **Nada en un dispositivo.** A-3, M-6, M-7, B-4, B-5 y B-7 son lectura de
  código: el camino está trazado, pero el síntoma en pantalla no se vio.
- **App Check, Play Integrity y la consola de Google Cloud** (restricciones
  de la API key, cuotas, alertas de facturación): no hay acceso desde aquí.
- **El APK compilado.** Los secretos se buscaron en el código fuente; no se
  descompiló un AAB. Una clave inyectada al compilar (p. ej.
  `--dart-define`) no aparecería en esta búsqueda.
- **Firebase Auth**: verificación de correo, recuperación de contraseña,
  enumeración de correos y política de contraseñas. Fuera del alcance de
  las reglas, y sin emulador de Auth.
- **El modo kiosco y la salida del perfil del niño** (lock task, botón
  atrás, notificaciones del sistema): son de Android y no se pueden probar
  sin dispositivo.
- **Las reglas desplegadas.** Las pruebas validan el `firestore.rules` del
  repositorio; no se comprobó que sea idéntico al publicado.
- **Costos y abuso de volumen** (lecturas masivas, escrituras de 1 por
  minuto por niño): no se midieron.
