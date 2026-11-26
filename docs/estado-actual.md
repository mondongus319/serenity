# Estado actual de Serenity — dónde quedamos

Última actualización: 28 de octubre de 2026.

Este documento es para quien retome el proyecto sin haber visto la
conversación anterior. Resume qué se hizo entre el 14 y el 28 de octubre,
qué está desplegado y qué no, las decisiones que no son obvias, y qué sigue.
El detalle de cada tema vive en los documentos que se citan; aquí está el
mapa.

---

## 0. Lo primero que hay que saber

- **Hay 31 archivos sin commit.** El último commit es `5f25bc6` ("antes de
  los arreglos de las pruebas de seguridad"). Todo lo de las secciones 2.4
  en adelante está solo en el disco. **Lo primero es hacer commit** (y PR a
  `master`, la rama principal; se trabaja en `main`).
- **Varias cosas están desplegadas en producción pero la app que las usa no
  está publicada.** Ver la tabla de la sección 3.
- Comprobaciones al cierre: `flutter analyze` → **0 errores** (2 warnings
  viejos: `_navigatorKey` y `keyboardType` sin uso); `flutter test` →
  **17/17**; reglas en el emulador → **147/147**.

---

## 1. Cómo se verifica todo (léelo antes de tocar nada)

```powershell
flutter analyze                       # el número de referencia es 0 errores
flutter test                          # test/videos_nino_service_test.dart
npx firebase emulators:exec --only firestore --project serenity-test "node pruebas-reglas/pruebas.js"
cd functions; node clasificar-categorias.js   # autoprueba de la clasificación
```

- Las pruebas de reglas corren **solo contra el emulador**, nunca contra
  `serenity-bfead`. Si una corrida termina con ❌, `emulators:exec` deja el
  emulador vivo y la siguiente dice "port taken": se mata **por puerto**
  (8085), nunca `Stop-Process -Name java` (tumba Gradle). Ver
  `pruebas-reglas/LEEME.md`.
- **Trampa que nos dio dos falsos ❌:** probar que algo está prohibido
  escribiendo un valor que el documento YA tiene. Las reglas comparan antes
  y después; un cambio que no cambia nada pasa. Sembrar el valor contrario.
- Los archivos de este proyecto a veces quedan **bloqueados un instante**
  por el editor (`OSError: Invalid argument` al escribir). Reintentar.
- El proyecto usa **CRLF**: cualquier reescritura automática debe
  conservarlo.

---

## 2. Lo que se terminó (en orden)

### 2.1 Perfil del padre y youtubers por hijo
- El padre elige foto (`papa`, `mama` y `padre_<animal>` en `CatalogoAvatares.padres`), se
  guarda en `padres/{uid}.avatar`. Doc: `avatar-perfil-nino.md`.
- Interruptor de youtubers **por hijo** (`ninos/{id}.youtubers_habilitados`,
  por defecto activo). Apagado: sin botón Canales y sin videos de
  youtubers. Tarjeta en el detalle del hijo (`YoutubersNinoCard`).
- La lista de hijos del padre se refresca **deslizando hacia abajo**
  (no en vivo: escuchar costaría una lectura por minuto por hijo).

### 2.2 El feed del niño (pantalla de videos)
Doc principal: `lista-y-feed-de-videos.md` (secciones 3, 5, 7, 8, 9).
- Pantalla completa, botones arriba (Salir · Canales · Buscar), fondo
  desenfocado. Tocar = pausa, mantener = 2x.
- **El reproductor vive DEBAJO del `PageView`** (las páginas son
  transparentes donde va el video) y se desplaza con el dedo. Sigue valiendo
  la regla de oro: el reproductor nunca va dentro del `PageView`.
- **Dos reproductores que se turnan**: uno suena, el otro precarga el
  siguiente. Al deslizar entra el video, no una foto.
- **Reproductor más grande** (27-10): ocupa todo el hueco entre
  `_kAlturaBarra` y `_kAlturaInfo`; se le pasa el `aspectRatio` del hueco y
  YouTube encaja el video con franjas — **no se recorta** (lo prohíben sus
  términos). Los Shorts se ven grandes.
- Los cambios del padre llegan **sin cortar ni volver al inicio**
  (`fusionarEnCurso`): lo visto se queda, el video en pantalla termina, lo
  que sigue es la lista nueva.
- El aviso "Activar protección" sale **cada vez** que se entra al perfil
  (antes solo la primera); justo después sale el de Android para fijar.

### 2.3 La lista que ve el padre (vista previa)
- Se ordena como la fila de Spotify: arrastrar cualquier video a cualquier
  sitio, deslizar → "de primero", ← "quitar", pestaña "Quitados".
  Se guarda el **tramo de arriba** (`videos_fijados`); el resto se rebaraja
  cada día. Doc: sección 4 de `lista-y-feed-de-videos.md`.
- **Palabras bloqueadas por hijo** (`palabras_bloqueadas`, tarjeta en el
  detalle del hijo) y pestaña **"Filtrados"** donde el padre devuelve lo
  que sí quiere (`videos_permitidos`).
- **"Viendo ahora"**: el niño reporta `video_actual`; si el padre manda un
  video "de primero" mientras el niño ve, le sale **justo después** del
  actual.
- El orden 1-2-1 (1 canal del padre, 2 catálogo, 1 youtuber) se mantiene y
  padre e hijo ven la misma lista: cuidado por pruebas.

### 2.4 Categorías del catálogo (Cloud Function)
- Problema medido: los canales en varias categorías metían TODOS sus videos
  en todas (dibujos animados en Deportes). Ahora `functions/clasificar-
  categorias.js` decide por título para canales multi-categoría. Doc:
  sección 6 de `lista-y-feed-de-videos.md`.

### 2.5 Auditoría de seguridad y sus arreglos
Doc completo: **`auditoria-seguridad.md`**. Lo esencial:
- **La contraseña del perfil ya no vive en `ninos/{id}`** (el niño lee su
  perfil entero): vive en `ninos/{id}/privado/clave` y se valida con la
  Cloud Function `validarClaveNino` (tope 10 fallos / 15 min). Con una
  sola cuenta para la familia, si no hay red, se compara en el teléfono.
- El niño ya no puede: meterse canales propios, reiniciar su tiempo de
  pantalla, esconder su uso, leer su contraseña. El plan Premium se copia
  al perfil del hijo (`plan_premium`) para que los hijos con cuenta propia
  lo reciban.
- Topes: 20 vinculaciones/hora por cuenta, 60 canales nuevos/día en
  `videosDeCanal`.

### 2.6 Costos de Firestore
Medido: armar la lista de un niño costaba ~850 lecturas (≈210 por
categoría). Arreglos: **lista del día guardada en el teléfono**
(`CacheListaVideos`), videos de youtubers consultados solo los suyos (antes
leía los 622), catálogo **sin descripción** (era la mitad de cada video).
Estimado con 500 niños: de 30–65 USD/mes a ~6–15. Doc: sección 8.

### 2.7 Canales del catálogo actualizados (27-10)
`functions/canales.tsv` → `canales_admin` con `node importar-canales.js
--subir`: **185 → 204 canales**. Salieron ChuChuTV, Little Baby Bum, El
Reino Infantil, Toy Cantando, Cyberchase y Smile and Learn English. Se
corrigieron 5 filas que decían "Smile and Learn Español" pero tenían el
código del canal en inglés. Amefine no entró (su código lleva a otro
canal). "Quitar" en la tabla se aplicó **por fila** (edad + categoría), no
por canal.

---

## 3. Qué está desplegado y qué no

| Pieza | Estado |
|---|---|
| Cloud Functions (las 15, incluidas `validarClaveNino`, clasificación, sin descripción, `notificarVinculacion` en southamerica-east1) | ✅ Desplegadas y verificadas |
| `migrar-seguridad.js --plan` (copia del plan a 16 hijos) | ✅ Aplicado |
| Reglas de la auditoría | ✅ Desplegadas |
| **Reglas del 27-10** (`video_actual` en la lista blanca del niño) | ❌ **Sin desplegar** |
| Canales del catálogo (204) | ✅ En la base; los videos aparecen tras la corrida diaria de las 7 a. m. del 28-10 |
| **La app** (todo lo de las secciones 2.1–2.6 del lado del teléfono) | ❌ **Sin publicar**; sin commit |
| `migrar-seguridad.js --claves` (33 perfiles) | ⏳ **NO correr todavía** (ver sección 5) |

---

## 4. Decisiones que no son obvias (y por qué)

- **El video nunca se recorta ni se tapa.** Términos de YouTube. Por eso
  crece el hueco y no el zoom, y los botones van fuera del video.
- **El niño elige sus youtubers** (galería) salvo que el padre los apague.
  Antes las reglas lo impedían con cuentas separadas.
- **Si el padre quita algo mientras el niño ve, el video en pantalla
  termina** en vez de cortarse (se pidió explícitamente). Era la decisión
  contraria antes del 16-10.
- **La edición del padre (fijados, quitados, filtrados) se aplica después
  de barajar.** Si se hiciera antes, quitar un video rebarajaría la lista
  entera.
- **Contraseña validada en el servidor.** El precio: con cuenta propia del
  niño, sin internet no se sale del perfil. Con una sola cuenta sí.
- **Límite de tiempo: queda un día de margen.** El niño puede adelantar
  `limite_fecha` un día (el servidor va en UTC y un teléfono en otra zona
  ya está en "mañana"). Cerrarlo del todo exige reiniciar el consumo en el
  servidor.
- **Familia de una sola cuenta:** para las reglas, el niño ES el padre. No
  tiene arreglo en reglas; es la razón de ser de las cuentas separadas.
- **`serviceAccountKey.json` está en el `ignore` de `firebase.json`**: se
  estaba subiendo con cada despliegue de funciones. Las funciones no la
  usan; solo los scripts que se corren a mano.

---

## 5. Siguientes pasos concretos

1. **Commit + PR** de los 31 archivos (y revisar `functions/canales.tsv`
   y `functions/migrar-seguridad.js`, que son nuevos/cambiados).
2. `firebase deploy --only firestore:rules` (habilita "viendo ahora").
3. **Probar en dos teléfonos**, con cuentas separadas Y con una sola cuenta:
   - salir del perfil con contraseña (con red; y sin red con una cuenta);
   - Shorts y videos horizontales en el reproductor grande, y que el video
     caiga justo sobre su miniatura al deslizar;
   - palabras bloqueadas + pestaña Filtrados + devolver un video;
   - "viendo ahora" y mandar un video "de primero" mientras el niño ve;
   - galería de youtubers con cuenta propia; Premium en el hijo;
   - el aviso de fijar pantalla en cada entrada.
4. Publicar la app (`flutter build appbundle`).
5. Cuando la **versión mínima en Play** sea la nueva:
   `node functions/migrar-seguridad.js` (solo cuenta) y luego `--claves`.
   Antes NO: el APK viejo busca la contraseña en el perfil y esos niños no
   podrían salir.

### Pendientes abiertos (decidir)
- **968 Shorts** (videos de menos de 60 s) en el catálogo: la ruta de
  canales no aplica `MIN_DURACION_SEGUNDOS`. Con el reproductor grande se
  ven mejor, pero incluyen avisos tipo "visita nuestro perfil". Una línea de
  código si se decide quitarlos.
- App Check sin configurar (los topes son por cuenta, no por app).
- El resto de la lista de "Pendientes conocidos" de `CLAUDE.md` sigue
  vigente (ficha de Play, SHA-1, productos Premium, testers…).

---

## 6. Trampas que costaron tiempo esta vez

- **Una Cloud Function creada en un despliegue que falla queda sin permiso
  público** → la app recibe `UNAUTHENTICATED`. Se ve con `curl -X POST` a
  la función: 403 con HTML de Google (mal) vs 401 con nuestro JSON (bien).
  Arreglo: `firebase functions:delete` y volver a desplegar.
- **Desplegar las 15 funciones a la vez** falló con "container failed to
  start" sin error del código. Por tandas salió bien.
- `firebase functions:log` no funciona desde esta máquina ("Failed to
  retrieve log entries"); los logs se leen en la consola de Google Cloud
  (Explorador de registros, rango "Último día", gravedad Error).
- La consulta del catálogo por categoría trae ~210 documentos: cualquier
  pantalla que la repita multiplica lecturas. Usar `VideosNinoService.obtener`
  (que usa la lista del día) y nunca consultar el catálogo por fuera.
