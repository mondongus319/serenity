# La lista de videos y el feed vertical

Fecha: 30 de septiembre / 1 de octubre de 2026.

Dos cambios del mismo día sobre la pantalla que ve el niño. Se documentan
juntos porque los dos esconden una trampa en la que es fácil volver a caer.

---

## 1. El orden de la lista, idéntico para padre e hijo

### Lo que se pedía

Que el padre viera en su vista previa **los videos exactos y en el orden
exacto** que tiene su hijo, como cuando Spotify comparte lo que estás
escuchando. Y que la lista se sintiera mezclada, no "primero toda la música
y después los deportes".

### Por qué no bastaba con copiar

Las dos pantallas ya usaban `mezclarConPrioridad`. La diferencia estaba un
paso antes: **el niño hacía `shuffle()` sobre cada origen y el padre no.**

De ahí salían los dos síntomas a la vez:

- Al padre le llegaba el catálogo agrupado, porque se consulta categoría por
  categoría y él nunca lo revolvía.
- Las listas no coincidían nunca.

Y lo que decidió el diseño: con `shuffle()` sin semilla **tampoco coincidían
dos sesiones del mismo niño**. No existía "la lista del niño" que enseñarle
al padre; existía una distinta cada vez que abría la app.

### La solución

`VideosNinoService.ordenDeReproduccion(datos)` — **la llaman las dos
pantallas y nadie más ordena nada**.

- **Semilla** = id del niño + fecha (hash FNV-1a, no `String.hashCode`, que
  Dart no garantiza estable entre ejecuciones). Dos teléfonos llegan al mismo
  orden sin hablarse. Nada que guardar, nada que sincronizar, funciona sin
  conexión.
- **Se rebaraja cada día.** Sin la fecha, el niño vería el mismo orden para
  siempre.
- **La alternancia entre categorías no se deja al azar.** Revolver mezcla
  *en promedio*, pero con 60 videos de música y 8 de deportes el resultado
  sigue pareciendo "casi todo música". El catálogo se reparte por categoría y
  se toma uno de cada una por turnos. Para eso cada video lleva `_cat_id`,
  marcado al construir la lista.

Simulado con un catálogo desbalanceado (60 música / 15 ciencia / 8 deportes):

```
ANTES:  padre música música you  padre música música you  padre música …
AHORA:  padre música ciencia you  padre deportes música you  padre ciencia …
```

Veinte turnos y antes no salía ni un video de deportes.

**Las tres pestañas del padre** (Catálogo, Canales, Youtubers) filtran sobre
la lista ya ordenada, así que enseñan los videos en el turno real y ninguna
puede contradecir a otra. El orden se memoriza por lista: `_filtrados` corre
en cada repintado y barajar 700 videos al cambiar de página se nota.

> Lo que NO cambió: la mezcla 25/50/25 y la prioridad de los canales que
> agrega el padre. Eso ya estaba bien.

---

## 2. El feed vertical, y la trampa del reproductor

Los botones "Siguiente", "Buscar", "Canales" y "Volver" pasaron a un riel de
iconos en el borde, y se navega deslizando. De regalo apareció algo que no
existía: **deslizar hacia abajo para volver al video anterior**.

### ⚠️ EL REPRODUCTOR NO PUEDE VIVIR DENTRO DEL PageView

El primer intento metió el `player` en la página que estaba en pantalla.
Parece lo natural y está mal: `PageView` **destruye las páginas que salen del
viewport**, así que cada deslizamiento desmontaba y volvía a montar el
reproductor. Con él se iba su WebView, y el controlador —que sigue vivo—
llamaba a `load()` contra un canal muerto:

```
MissingPluginException: No implementation found for method
evaluateJavascript on channel flutter_inappwebview_0
```

Un `try/catch` habría callado el mensaje sin arreglar nada: el WebView
seguiría recreándose en cada swipe.

### Cómo quedó

- El reproductor se monta **una vez**, en una capa fija del `Stack`, y nunca
  cambia de sitio en el árbol.
- Las páginas llevan solo **miniatura** (`img.youtube.com/vi/{id}/hqdefault.jpg`)
  y texto.
- Esa capa repite la **misma columna** que las páginas —16:9, hueco de 16 px,
  bloque de información— pero con el bloque vacío. Al ser geométricamente
  idénticas, el reproductor cae justo sobre la miniatura.
- Por eso **`_kAlturaInfo` es una constante** y no el alto natural del texto:
  si creciera con los títulos largos, el video quedaría a distinta altura en
  cada página y dejaría de coincidir. Si en algún teléfono se ve desalineado,
  ese número es el que se ajusta.
- Mientras el dedo arrastra, el reproductor se desvanece y se ve la
  miniatura. Sin eso el video se quedaría clavado mientras el resto desliza.

### Un solo camino carga video

Todo —fin del video, vigía de videos trabados, gesto del niño, búsqueda—
termina moviendo la página, y `onPageChanged` → `_alCambiarPagina` es quien
carga. Si el gesto cargara por su cuenta y `irAlSiguiente` también, un video
que termina justo mientras el niño desliza dispararía dos cargas.

Casos límite cubiertos:

- **Un solo video**: `animateToPage` al mismo índice no dispara
  `onPageChanged` y las banderas se quedarían trabadas. Se recarga en sitio.
- **Del último al primero**: `jumpToPage`, no `animateToPage` — animar
  recorrería las 600 páginas intermedias.
- **El padre cambia categorías**: el `PageView` no se entera de que la lista
  encogió. Se resincroniza con `jumpToPage(indice)`.
- **`videoActual`** recorta el índice con `clamp`: tras una recarga puede
  apuntar fuera de una lista que acaba de encoger.

### Por qué el video NO llena la pantalla

TikTok llena porque sus videos son verticales; los de YouTube son 16:9.
Recortarlos taparía parte del reproductor incrustado, y los términos de
YouTube exigen no taparlo ni modificarlo. Es el mismo tipo de riesgo por el
que en agosto se quitó el scraping. El video mantiene su forma y el espacio
de abajo lleva el título y el canal.

---

## Lo que se limpió

El animal decorativo rellenaba los 280 px bajo el reproductor del diseño
viejo. En el feed no hay ese hueco. Se quitó entero, no solo su dibujo:
llamaba a `precacheImage` en cada cambio de video para un asset que ya no se
muestra. También se fueron `BotonAccion`, `_PaginaEnEspera` y `dart:math`.

## Nota de método

`flutter analyze` **no se puede correr desde el contenedor de Claude** — no
hay SDK de Dart. La verificación llega hasta el balance de llaves y la
búsqueda de símbolos; un identificador que ya no existe solo lo caza el
analizador.

Al borrar los getters del diseño viejo quedaron dos usos de `videoActual` sin
destino, y eso costó un ciclo de ida y vuelta. **Correr
`flutter analyze <archivo>` antes de reconstruir** es lo que lo atrapa en
diez segundos.

## Qué probar

- Deslizar rápido varias páginas — el reproductor reaparece alineado con la
  miniatura, sin saltos.
- Dejar terminar un video — anima al siguiente solo.
- Pantalla completa y volver — es donde la capa fija más puede sufrir.
- Buscar un video y elegirlo — salta a **su** página, no lo reproduce fuera
  de la lista.
- Abrir la vista previa del padre y el perfil del niño a la vez: los primeros
  diez videos deben coincidir uno a uno, y el primero de cada cuatro debe ser
  de los canales que agregó el padre.

---

## 3. Feed a pantalla completa y gestos tipo TikTok (14 de octubre de 2026)

### Lo que se pedía

Video a todo el ancho, tres botones arriba (Salir · Canales · Buscar), que
al deslizar el video no se corte de golpe, tocar en cualquier parte para
pausar y mantener apretado para ir más rápido.

### Qué cambió

- **El reproductor pasó DEBAJO del feed.** Antes estaba encima y se tragaba
  los toques: deslizar o tocar sobre el video no hacía nada. Ahora el
  `PageView` está encima, con fondo transparente, y la página actual deja
  un hueco vacío justo donde está el video. El dedo funciona en toda la
  pantalla y no se dibuja nada sobre el video (salvo el ▶ de pausa).
- **El video sube con el dedo sin dejar de sonar.** La capa del reproductor
  se traslada `(indice - page) * alto`, lo mismo que la página. Es solo un
  `Transform`: el WebView no se recrea. La regla de que el reproductor no
  vive dentro del `PageView` sigue intacta.
- **Se carga al asentarse, no en `onPageChanged`.** `onPageChanged` dispara
  a mitad del arrastre y cortaba el video con el dedo encima. Ahora carga el
  `ScrollEndNotification`. Sigue habiendo un solo camino de carga.
- **Sin destello negro.** La página nueva enseña su miniatura hasta que el
  reproductor reporta `playing` (`_videoVisible`).
- **Toque = pausa, mantener = 2x.** Los controles del paquete se ocultan
  (`hideControls: true`); la barra fina de progreso se conserva.
- **Botones arriba.** Sin el riel, `_kFranjaRiel` desapareció y el video usa
  todo el ancho. El botón "Saltar" se quitó: deslizar ya funciona sobre el
  video, así que un video trabado se pasa igual que cualquier otro.
- **El fondo desenfocado bajó de capa.** Dentro de la página quedaría pintado
  encima del reproductor, así que ahora es la capa más baja del `Stack`
  (debajo del reproductor) y se funde al cambiar de video. La sombra del
  video también vive en la capa del reproductor, detrás de él.
- `recargarVideosYoutubersSinReset` ahora mueve la página con `jumpToPage`.
  Antes la dejaba desfasada de `indice`, y con el reproductor desplazándose
  según la página ese desfase lo habría sacado de la pantalla.

### Youtubers por niño

`ninos/{id}.youtubers_habilitados` (sin el campo = `true`). Lo cambia el
padre desde el detalle del hijo (`YoutubersNinoCard`). Apagado:

- `obtenerYoutubersNino()` devuelve vacío → no salen en la lista del niño ni
  en la vista previa del padre (siguen coincidiendo).
- El botón Canales no se dibuja.
- El campo entra en la huella del feed: el cambio se aplica en vivo.
- `youtubers_seleccionados` no se toca: al reactivarlo vuelven los mismos.

No necesita reglas nuevas: el padre ya escribe su hijo y el campo no está en
`soloCamposDelNino()`, así que el dispositivo del niño no puede cambiarlo.

### Qué probar en el teléfono

- Deslizar despacio: el video sube sonando y la miniatura del siguiente
  entra por debajo, sin negro.
- Soltar a medias: vuelve al mismo video sin recargarlo.
- Tocar sobre el video y fuera de él: pausa / reanuda.
- Mantener apretado: aparece "2x"; al soltar, vuelve a 1x.
- Apagar youtubers desde el padre con el niño viendo un video de youtuber:
  se corta y desaparece el botón Canales.

---

## 4. El padre edita la lista, como una playlist (14 de octubre de 2026)

En la vista previa del padre, como la fila de reproducción de Spotify:

- **Mantener presionado (o tomar el ≡) y arrastrar** → el video va donde se
  suelte, en cualquier punto de la lista. La paginación se quitó porque
  impedía arrastrar entre páginas; la lista sigue siendo perezosa (builder +
  `cacheWidth` en las miniaturas).
- **Deslizar a la derecha** → sale de primero.
- **Deslizar a la izquierda** → se quita, con "Deshacer". Los quitados tienen
  su pestaña y se devuelven con un toque.
- **"Orden automático"** → borra lo acomodado (con "Deshacer").

### Cómo se guarda un arrastre

El orden se rebaraja cada día, así que "el video X en el puesto 40" no
sobreviviría a mañana. Se guarda el **tramo de arriba** tal como lo dejó el
padre: desde el primero hasta donde soltó el último video
(`max(acomodados, destino + 1)`). Ese tramo queda fijo; debajo sigue el
orden automático, y lo nuevo del catálogo cae ahí.

Se guarda en `ninos/{id}.videos_fijados` (ids en orden) y
`ninos/{id}.videos_ocultos`. Lo escribe solo el padre: ninguno de los dos
está en `soloCamposDelNino()`.

### ⚠️ La edición se aplica DESPUÉS de barajar

`VideosNinoService.aplicarEdicionDelPadre` corre sobre el orden ya
calculado. Si los quitados salieran del conjunto ANTES de barajar, borrar un
video cambiaría la semilla efectiva y la lista entera se rebarajaría: al
padre le saltarían todos los videos de sitio por quitar uno. Por eso
`VideosDelNino.catalogo/youtubers/canalesPadre` **siguen trayendo** los
quitados, y por eso el reproductor recibe `datos.todos` como base de
rearmado (con la lista filtrada, el niño barajaría otro conjunto al volver
de la galería). Lo cuida `test/videos_nino_service_test.dart`.

### Por qué se guarda con 1,2 s de espera

El teléfono del niño escucha estos campos (entran en la huella) y rearma la
lista con cada cambio, lo que consulta la API de YouTube por cada canal del
padre. Reordenar diez videos seguidos serían diez recargas; con la espera es
una. Al salir de la pantalla o recargar, lo pendiente se guarda antes.

---

## 5. La lista del niño se actualiza sin que lo note (16 de octubre de 2026)

### El síntoma

Al cambiar un youtuber (el niño desde la galería, o el padre), la lista del
niño "se devolvía al inicio".

### Las dos causas

1. **Había dos caminos de recarga.** Al volver de la galería,
   `recargarVideosYoutubersSinReset` rebarajaba la lista entera; a la vez,
   el listener de Firestore recargaba por su cuenta. Se borró el primero (y
   con él `_baseSinYoutubers` y el parámetro `catalogoBusqueda`): la galería
   guarda en Firestore y el listener es el único que recarga.
2. **Reemplazar la lista es moverlo de sitio.** Cambiar el conjunto cambia
   todo el barajado del día, y si el video en pantalla ya no valía se
   saltaba al video 0 — y se cargaba aunque el niño siguiera en la galería.

### Cómo quedó: `VideosNinoService.fusionarEnCurso`

- Lo ya visto se queda (sin lo que ya no vale).
- **El video en pantalla no se toca, aunque ya no valga: termina.** En
  cuanto el niño pasa a otro, `_podarRetirado` lo saca para que no pueda
  volver a él deslizando hacia atrás.
- Lo que sigue es la lista nueva en su orden, sin repetir lo visto: sus
  próximos videos son los mismos que ve el padre.
- Ya no hay aviso "¡Tienes videos nuevos!": la idea es que no se note.

⚠️ **Esto invierte una decisión anterior.** Antes, si el padre quitaba la
categoría del video que sonaba, se cortaba en el acto ("dejar terminar
'solo este' convertiría el control parental en una sugerencia"). Se cambió
a pedido: un corte brusco era peor experiencia. El video retirado sigue
como máximo hasta su final.

Lo cuidan las pruebas de `fusionarEnCurso` en
`test/videos_nino_service_test.dart`.

---

## 6. Videos fuera de su categoría (16 de octubre de 2026)

### Lo que NO era

- **La consulta de la app** pide bien: `categorias_rango arrayContains
  "cat_X__edad"`, una por categoría elegida, filtradas por plan, y los
  canales del padre se filtran por `id_categoria`.
- **El cambio de categorías** llega bien: `categorias_permitidas` está en la
  huella del reproductor → `obtener` → `fusionarEnCurso`. La vista previa del
  padre lee lo mismo al abrirse.
- **La búsqueda por palabra clave**: 170 de 4.323 videos, y casi todos
  encajan.
- **Etiquetas viejas**: `limpiarCatalogo` borra todo cada día.

### Lo que SÍ era: categorías por canal

`canales_admin` asigna categorías por **canal**, y cada video heredaba todas.
Medido con un script de solo lectura: **49 de 185 canales están en varias
categorías**, y el 26 % del catálogo estaba en más de una. En Deportes salían
episodios de Caillou y "Latte o Cortado?"; en Música, "The Water Cycle".

### La regla: `functions/clasificar-categorias.js`

- Canal en **una** categoría → como siempre (se confía en la curaduría).
- Canal en **varias** → el video va a las categorías **estrictas** (Música,
  Deportes, Familia, Motivación, Experimentos) solo si su **título** las
  nombra, y a las **amplias** (Educación, Ciencia, Documentales, Trivias,
  Cultura) sin condición.
- Sin ninguna → no entra. Mejor un video menos que uno fuera de lugar.
- Solo el título: la descripción trae el texto fijo del canal y haría que
  todo pareciera de todo.

Simulado sobre el catálogo real antes de desplegar:

```
Música 711→671 · Deportes 605→518 · Experimentos 566→417
Familia 573→381 · Motivación 844→608 · amplias sin cambio
31 videos quedan fuera (clases de inglés, canciones de cuna en canales
que no son de Música)
```

`node clasificar-categorias.js` corre la autoprueba con títulos reales.
Para añadir señales a una categoría, se edita `SENALES`; una categoría nueva
sin señales no se filtra.

⚠️ Aplica a partir de la siguiente corrida de `fetchVideosScheduled` después
de `firebase deploy --only functions`.

### Pendiente que se vio de paso

- ~~**968 de 4.153 videos de canal duran menos de 60 s** (Shorts): la ruta de
  canales no aplica `MIN_DURACION_SEGUNDOS`, que sí aplica la de búsqueda.~~
  **Arreglado el 28-10-2026** en las dos rutas de canales (catálogo y
  youtubers). Medido antes: 1.126 de 4.780 en el catálogo y 245 de 619 en
  youtubers. Entre 60 y 180 s quedan algunos Shorts (YouTube los acepta hasta
  3 min), pero ahí también hay videos buenos (El Mundo de Luna, Pocoyó), así
  que el corte se quedó en 60 s.
- `Smile and Learn - English` está en el catálogo con videos en inglés.

---

## 7. Pasar de video sin pausa: dos reproductores (16 de octubre de 2026)

### Lo que se veía

Al deslizar: pausa, la miniatura **del video anterior**, y el nuevo aparecía
de golpe.

### Las tres causas

1. **La miniatura del paquete.** Con `hideThumbnail: false`,
   `youtube_player_flutter` pinta su propia miniatura con
   `metadata.videoId`, que es el del ÚLTIMO video que sonó. Mientras el nuevo
   cargaba, enseñaba la del anterior; al pausar, tapaba el cuadro congelado.
   Ahora `hideThumbnail: true`: la miniatura buena la pone la página.
2. **Destapar antes de tiempo.** Tras `load()` el controlador sigue
   reportando `playing` con los datos del anterior. Ahora el hueco solo se
   destapa si `metaData.videoId == _idActivo` (el paquete manda `VideoData`
   al pasar a `playing`), y la miniatura se **funde** (220 ms).
3. **Un solo reproductor.** El siguiente empezaba a bajar al soltar el dedo.

### Cómo quedó

Dos controladores fijos que se turnan: el **activo** suena y la **reserva**
carga muda el siguiente, se pausa en su primer cuadro (`_reservaLista`) y se
pega a la página siguiente. Al deslizar entra el video, no una foto; al
soltar, `_alCambiarPagina` intercambia papeles (`unMute` + `play`) y la que
quedó libre prepara el próximo.

- Hacia atrás no hay reserva: carga como antes, con miniatura.
- Tras una recarga o una poda, `_prepararReserva(indice + 1)` la reapunta.
- Si la reserva falla (código 100, etc.) se deja de contar con ella y el
  activo carga por el camino normal, que ya sabe saltar videos rotos.
- `YoutubePlayerBuilder` se quitó (solo servía para pantalla completa, que
  no tiene botón); la pantalla se fija en vertical en `initState`.
- La barra fina de progreso la dibuja `_BarraProgreso`: con
  `hideControls: true` el paquete no la mostraba (se había dicho que sí).

⚠️ Son dos WebViews en vez de uno. Probar en un Android de gama baja con
`flutter run --release`: memoria y que el deslizamiento no se trabe.

---

## 8. Bajar el gasto de Firestore (23 de octubre de 2026)

Medido en producción: cada categoría tiene ~210 videos por edad, y cada
video es una lectura. Armar la lista de un niño con 4 categorías costaba
~850 lecturas, y se armaba varias veces al día. Estimado con 500 niños:
30–65 USD/mes. Tres arreglos:

1. **La lista del día, guardada en el teléfono** (`CacheListaVideos`,
   SharedPreferences). La llave es: día, edad, categorías, youtubers y
   canales del padre (`claveDeCache`). Si no cambió, no se baja nada:
   saber la llave cuesta ~5 lecturas. El orden y los quitados del padre
   NO entran en la llave: se aplican encima con lo que trae el perfil, así
   que reordenar o quitar ya no rebaja el catálogo. Una lista a la que le
   faltó algo (canal caído, categoría fallida) no se guarda. El botón de
   recargar de la vista previa del padre la fuerza (`forzar: true`).
2. **Los videos de youtubers, solo los suyos.** `obtenerVideosYoutubers`
   leía la colección ENTERA (622) y filtraba en el teléfono; ahora consulta
   por `canal_youtuber_id` de a 30. Verificado antes: los 622 tienen el
   campo y `activo` + `in` no pide índice.
3. **Sin descripción en el catálogo ni en youtubers.** Era 880 de 1.556
   bytes por video y la app nunca la muestra. Aplica tras desplegar
   funciones, en la siguiente corrida diaria.

Estimado después, con 500 niños: ~6–15 USD/mes. Lo cuidan las pruebas de
"lista del día" en `test/videos_nino_service_test.dart`.

---

## 9. Reproductor más grande, filtro de palabras y "viendo ahora" (27-10-2026)

- **Reproductor:** ya no es una franja 16:9: ocupa todo el hueco entre la
  barra de botones (`_kAlturaBarra`) y el bloque de información
  (`_kAlturaInfo`). Se le pasa a `YoutubePlayer` el `aspectRatio` del hueco
  y YouTube encaja el video con franjas negras: **no se recorta nada**. Un
  Short vertical llena el alto. La miniatura de la página va con
  `BoxFit.contain` para coincidir. El paquete lee `aspectRatio` una sola
  vez: sirve porque la pantalla está fija en vertical.
- **Palabras bloqueadas** (por niño, `palabras_bloqueadas`): se aplican al
  ordenar, como los quitados, así que padre e hijo ven lo mismo y filtrar
  no rebaraja el resto. "Parecido" = palabras del título que empiezan por
  la raíz (sin tildes; "guerra" → guerr…). Lo filtrado aparece en la
  pestaña "Filtrados" de la vista previa; "Dejar que lo vea" lo apunta en
  `videos_permitidos`, que gana al filtro. La tarjeta está en el detalle
  del hijo (`PalabrasBloqueadasCard`).
- **Viendo ahora:** el feed escribe `video_actual` en cada cambio de video
  (está en `soloCamposDelNino()`). La vista previa lo escucha y lo muestra
  solo si `sesion_activa` y el último latido tiene menos de 3 minutos.
- **"De primero" mientras ve:** el feed compara los fijados nuevos con los
  anteriores y los pasa a `fusionarEnCurso(subirTrasActual:)`: salen justo
  después del video en pantalla, aunque ya los hubiera visto hoy.
- El aviso "Activar protección" sale ahora en cada entrada al perfil (antes,
  solo la primera vez), antes del de Android.

---

## 10. El padre ve los videos en el mismo feed (28-10-2026)

Tocar un video en la vista previa abre `YoutubeAutoPlayScreen` con
`esPadre: true`, la lista de `ordenDeReproduccion` y el video tocado como
`indiceInicial`: deslizar le enseña al padre lo que le saldrá al niño después.
Un quitado o filtrado se ve de primero y luego sigue la lista.

En modo padre el feed **no escribe `video_actual`** (el "viendo ahora"
mentiría), no escucha el perfil del niño y no muestra Canales (la galería
cambia los youtubers del niño). `YoutubePlayerScreen` se borró: era su único
uso.

---

## 11. Pantalla completa (28-10-2026)

Botón "Completa" en la barra de arriba, para el niño y para el padre. Gira a
horizontal y oculta las barras del sistema; se sale con el botón de la franja
derecha o con Atrás. Al salir, el niño vuelve a `immersiveSticky` (kiosco) y
el padre a `edgeToEdge`.

- **El reproductor no se mueve en el árbol.** Solo pasan a 0 los huecos de
  `_kAlturaBarra` y `_kAlturaInfo`: mismos widgets, otras medidas. Así no se
  recrea el WebView ni se corta el video.
- El `aspectRatio` fijado al crearse no estorba: el `AspectRatio` del paquete
  recibe restricciones exactas y en ese caso las respeta.
- El botón de salir va en una franja de `_kFranjaCompleta` px a la derecha,
  fuera del video: no lo tapa.
- Dentro no se desliza (las páginas están pensadas para vertical). Al
  terminar un video pasa solo al siguiente, que sigue en pantalla completa.

---

## 12. Sin búsqueda por palabras clave (7-11-2026)

El catálogo sale **solo de los canales curados** (`canales_admin`). Se quitó
la búsqueda en YouTube por palabras clave (`keywords.js`,
`buscarVideosYoutube` y su ciclo en `ejecutarFetch`).

Medido antes de quitarla: funcionaba (7 de 7 corridas, 0 errores), pero
aportaba **161 de 3.705 videos (4 %)** y gastaba **~4.040 de las 10.000
unidades diarias de cuota (40 %)**. Era además lo único del catálogo que
nadie curó: entraba cualquier canal que YouTube encontrara. Sin ella ninguna
categoría queda vacía; la más corta (cat_7, 3-5 años) se queda en 64 videos.

- La app no leía nada propio de esa ruta (`fuente: "auto"`, `palabra_clave`).
- `esDirectoOPremiere` se fue con ella sin dejar hueco: un directo en curso
  o un estreno tiene duración 0 y `MIN_DURACION_SEGUNDOS` ya los saca de las
  rutas de canales.
- La cuota liberada queda para los canales del padre (`videosDeCanal`) y los
  youtubers.
- Los 161 videos desaparecen solos en la siguiente corrida, que borra y
  rearma el catálogo.

Para agregar contenido ahora: un canal más en `canales_admin`
(`importar-canales.js`).

---

## 13. Pausa, adelantar, buscador del padre y lista más rápida (20-11-2026)

- **El ▶ se quedaba puesto con el video sonando.** Salía de una bandera
  (`_pausadoPorNino`) que solo cambiaba al tocar la pantalla, y el reproductor
  arranca también por su cuenta (al cargar, al cambiar de video, al cerrar el
  buscador, al volver de otra app). Ahora es `_enPausa`, copiado del estado
  real del reproductor activo en `escucharEstado`; tocar decide por ese
  estado, no por el último toque.
- **Adelantar con la barra.** `_BarraBuscar`: una franja táctil invisible
  encima del feed, alineada con `_BarraProgreso` (que vive en la capa del
  reproductor y no recibe toques). Al arrastrar dibuja la barra gruesa, el
  punto y el tiempo; al soltar, `seekTo`. Se quita mientras se desliza la
  página. Funciona igual en pantalla completa.
- **Buscador en la vista previa del padre** (`_Buscador`). Filtra la pestaña
  actual por título o canal, sin tildes (`VideosNinoService.normalizar`, la
  misma que usa el filtro de palabras). Con texto escrito, "Todos" deja de
  ser arrastrable: reordenar una lista filtrada movería los videos a otro
  sitio. Deslizar para quitar o poner de primero sigue funcionando.
- **La lista, en un viaje y no en tres.** En `obtener`, los youtubers y los
  canales del padre esperaban en fila detrás del perfil antes de poder leer
  siquiera la lista guardada del día. Ahora se lanzan a la vez que el perfil;
  los canales se filtran por categoría al llegar. Se mantiene el patrón de
  lanzar y después esperar (no `Future.wait`, que disfraza un
  `permission-denied`).

### Lo que queda de espera, y por qué no es de la lista

Con la lista ya en el teléfono, lo que tarda es arrancar el reproductor de
YouTube (un WebView que baja el código del reproductor y luego el video).
Ese tiempo no lo controla la app. Lo que sí se puede probar, midiendo en un
teléfono modesto con `flutter run --release`: montar la reserva solo cuando
el primer video ya suena, para que los dos WebViews no compitan al arrancar.

---

## 14. El orden, revisado con datos reales; youtubers con más videos y Shorts (01-12-2026)

**El orden se cumple.** Probado con el mismo código de la app sobre los datos
reales de tres niños: `PccY` con canales del padre (sara), `cccY` sin ellos
(nicol), lo fijado primero (Mariana1). Las categorías del catálogo se turnan
y el padre y el hijo obtienen la lista idéntica aunque la armen en otro orden.

**Lo que no se veía:** los youtubers se agotaban al principio. Cada ciclo de
4 gasta uno, y con 25 videos por canal menos los Shorts a varios les quedaban
4 o 5: a sara el último le salía en el puesto 16 de 511.

Arreglo en `ejecutarFetchCanalesYoutubers`:

- `MAX_VIDEOS_POR_YOUTUBER = 100` (antes 25, el mismo tope que los canales
  del catálogo). ~4 unidades de cuota por youtuber al día.
- **Shorts permitidos solo en youtubers.** Duración `> 0` (un directo en
  curso o un estreno tiene 0) y `esTituloExcluido(..., { permitirShorts:
  true })`, que deja pasar "#shorts" pero sigue sacando "en vivo" y
  "podcast". En el catálogo nada cambia.

Aplica tras `firebase deploy --only functions`, en la siguiente corrida de
`fetchYoutubersScheduled` (6:30 a. m.).
