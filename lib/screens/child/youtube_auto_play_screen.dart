import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';
import '../../servicces/firestore_service.dart';
import '../../servicces/videos_nino_service.dart';
import '../../utils/app_colors.dart';
import 'child_youtubers_gallery_screen.dart';
import '../../widgets/common/tocable.dart';

class YoutubeAutoPlayScreen extends StatefulWidget {
  final List<Map<String, dynamic>> videos;

  final String nombreNino;
  final String ninoId;

  /// Lo abre el padre desde su vista previa: el mismo feed, pero sin tocar
  /// el perfil del niño. Si reportara `video_actual`, el "viendo ahora" de
  /// la vista previa diría que el niño ve lo que en realidad ve el padre.
  final bool esPadre;

  /// El video que el padre tocó en la lista.
  final int indiceInicial;

  const YoutubeAutoPlayScreen({
    super.key,
    required this.videos,
    required this.nombreNino,
    required this.ninoId,
    this.esPadre = false,
    this.indiceInicial = 0,
  });

  @override
  State<YoutubeAutoPlayScreen> createState() => _YoutubeAutoPlayScreenState();
}

class _YoutubeAutoPlayScreenState extends State<YoutubeAutoPlayScreen> {
  // ═══════════════════════════════════════════════════════════════════════
  // DOS REPRODUCTORES QUE SE TURNAN
  //
  // Con uno solo, el video siguiente empezaba a descargarse cuando el dedo
  // soltaba la página: el niño veía la miniatura, una pausa, y el video
  // aparecía de golpe. Eso era el "no se siente fluido".
  //
  // Ahora hay dos. Mientras uno suena (el ACTIVO), el otro (la RESERVA)
  // carga en silencio el video siguiente, lo deja pausado en su primer
  // cuadro y espera debajo de la página siguiente. Al deslizar, lo que entra
  // por abajo ya es el video —no una foto— y al soltar arranca al instante:
  // solo se intercambian los papeles.
  //
  // Dos y no más: cada uno es un WebView, y la nota de abajo explica por qué
  // uno por página ahogaría a un teléfono modesto. Deslizar HACIA ATRÁS no
  // tiene reserva: carga como antes, con la miniatura mientras tanto.
  //
  // Cada controlador vive en su propia capa fija del `Stack` y nunca cambia
  // de sitio en el árbol (la trampa de `MissingPluginException` de abajo
  // sigue valiendo para los dos).
  // ═══════════════════════════════════════════════════════════════════════
  late final List<YoutubePlayerController> _ctrls;
  int _activo = 0;

  /// El que suena. Todo lo que pausa, reanuda o acelera habla con este.
  YoutubePlayerController get controller => _ctrls[_activo];
  YoutubePlayerController get _reserva => _ctrls[1 - _activo];

  /// El video que se le pidió al activo. Sirve para no destapar el hueco con
  /// el video viejo: tras `load()` el controlador sigue diciendo `playing`
  /// unos instantes con los datos del anterior.
  String _idActivo = '';

  /// Qué página espera la reserva, con qué video, y si ya lo tiene listo
  /// (cargado y pausado en su primer cuadro).
  int? _indiceReserva;
  String? _idReserva;
  bool _reservaLista = false;

  late List<Map<String, dynamic>> _videos;

  int indice = 0;
  bool avanzando = false;
  bool mostrarSiguiente = false;
  bool yaInicio = false;


  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocus = FocusNode();

  /// Foco del feed en sí, para el control remoto. Ver [_teclaDelFeed].
  final FocusNode _focoFeed = FocusNode(debugLabel: 'feed');
  bool mostrarBuscador = false;
  List<Map<String, dynamic>> resultados = [];
  bool buscandoActivo = false;
  Map<String, dynamic>? videoBuscado;
  bool reproducirVideoBuscado = false;

  // ═════════════════════════════════════════════════════════════════════
  // ESCUCHA DE CAMBIOS DEL PADRE
  //
  // Cuando el padre cambia las categorías desde su teléfono, la lista del
  // niño se rehace sola, sin cerrar ni reiniciar nada.
  //
  // ⚠️ EL DETALLE QUE HACE QUE ESTO NO SEA UN DESASTRE
  //
  // El documento del niño se escribe MUCHO por su cuenta: el consumo de
  // tiempo cada minuto, la ubicación cada 10, los latidos de sesión. Si se
  // recargara en cada notificación del stream, la lista se rearmaría cada
  // minuto —y como armarla consulta la API de YouTube por cada canal que el
  // padre agregó, en una tarde se quemaría la cuota diaria entera.
  //
  // Por eso NO se reacciona al stream: se reacciona al CAMBIO de dos campos
  // concretos. Todo lo demás que se escriba en ese documento se ignora.
  // ═════════════════════════════════════════════════════════════════════

  StreamSubscription<DocumentSnapshot>? _suscripcionNino;
  Timer? _debounce;

  /// Huella de lo último que se cargó: categorías y youtubers.
  String? _huellaCargada;

  bool _recargandoPorCambio = false;

  /// Lo decide el padre por niño (`youtubers_habilitados`). Apagado, el botón
  /// de Canales desaparece y los videos de youtubers salen de la lista.
  bool _youtubersHabilitados = true;

  /// Los fijados de la última vez. Al llegar una lista nueva, los que no
  /// estaban son los que el padre acaba de mandar "de primero": van justo
  /// después del video en pantalla (`fusionarEnCurso`, `subirTrasActual`).
  Set<String> _fijadosPrevios = const {};

  /// El video que sonaba cuando dejó de estar permitido. Se le dejó
  /// terminar (ver `fusionarEnCurso`); en cuanto el niño pasa a otro, se
  /// saca de la lista para que no pueda volver a él deslizando hacia atrás.
  String? _retirado;

  // ── GESTOS ESTILO TIKTOK ───────────────────────────────────────────────
  /// El reproductor activo está en pausa: es lo que enseña el ▶.
  ///
  /// ⚠️ Sale del ESTADO REAL del reproductor, no de los toques. Antes era
  /// una bandera que solo cambiaba al tocar la pantalla, y el reproductor
  /// arranca también por su cuenta (al cargar, al cambiar de video, al
  /// cerrar el buscador, al volver de otra app): el ▶ se quedaba puesto con
  /// el video sonando. Se copia aquí solo cuando cambia, para no reconstruir
  /// la pantalla en cada tic de posición.
  bool _enPausa = false;

  /// Mantiene el dedo apretado: el video va a 2x mientras no lo suelte.
  bool _rapido = false;

  /// El video de la página actual ya está sonando. Hasta entonces la página
  /// enseña su miniatura encima del reproductor, que está cargando debajo:
  /// así no hay un destello negro entre un video y el siguiente. Al
  /// destaparse, la miniatura se funde en vez de desaparecer de golpe.
  bool _videoVisible = false;

  /// Video en horizontal ocupando toda la pantalla. Ver `_alternarPantallaCompleta`.
  bool _pantallaCompleta = false;

  // ═══════════════════════════════════════════════════════════════════════
  // EL FEED VERTICAL
  //
  // Antes esto era un reproductor fijo arriba y una columna de botones
  // abajo: "Siguiente video", "Buscar", "Canales", "Volver". Para pasar de
  // un video a otro había que apuntar a un botón.
  //
  // Ahora se desliza hacia arriba, como en TikTok. El gesto es el que un
  // niño ya conoce, y de paso aparece algo que antes no existía: deslizar
  // hacia abajo para volver al video anterior.
  //
  // ── NO UN REPRODUCTOR POR PÁGINA ─────────────────────────────────────
  //
  // `youtube_player_flutter` monta un WebView por reproductor. Un
  // `PageView` con un reproductor en cada página tendría tres o cuatro
  // WebViews vivos a la vez y ahogaría a un teléfono modesto.
  //
  // Por eso son dos fijos que se reapuntan con `load()` (ver "DOS
  // REPRODUCTORES QUE SE TURNAN"); las demás páginas enseñan la miniatura.
  //
  // `YoutubePlayerBuilder` se quitó: entrega UN solo widget `player` y solo
  // servía para la pantalla completa, que ya no tiene botón. Sin él, la
  // pantalla se fija en vertical en `initState`.
  // ═══════════════════════════════════════════════════════════════════════
  late final PageController _paginas;

  @override
  void initState() {
    super.initState();
    _videos = List<Map<String, dynamic>>.from(widget.videos);
    if (_videos.isNotEmpty) {
      indice = widget.indiceInicial.clamp(0, _videos.length - 1);
    }
    _paginas = PageController(initialPage: indice);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _iniciarControladores();
    _armarVigia();
    searchController.addListener(onSearchChanged);
    // El padre edita la lista en su vista previa, no aquí: no hay cambios
    // que escuchar, y cada recarga costaría lecturas de Firestore.
    if (widget.esPadre) return;
    FirestoreService.reportarVideoActual(widget.ninoId, _idActivo);
    _escucharCambiosDelPadre();
  }

  // ── ESCUCHA ────────────────────────────────────────────────────────────

  void _escucharCambiosDelPadre() {
    _suscripcionNino =
        FirestoreService.streamNino(widget.ninoId).listen((doc) {
      if (!doc.exists) return;
      final data = doc.data() as Map<String, dynamic>? ?? {};

      final habilitados = FirestoreService.youtubersHabilitados(data);
      if (habilitados != _youtubersHabilitados && mounted) {
        setState(() => _youtubersHabilitados = habilitados);
      }

      final huella = _huellaDe(data);

      // Primera notificación: solo se apunta lo que ya está cargado. No se
      // recarga, porque la lista que se está reproduciendo se armó con
      // exactamente estos datos hace un instante.
      if (_huellaCargada == null) {
        _huellaCargada = huella;
        _fijadosPrevios = VideosNinoService.idsDe(data['videos_fijados']).toSet();
        return;
      }

      if (huella == _huellaCargada) return; // un latido, no un cambio real

      _huellaCargada = huella;

      // Se espera un momento por si vienen varias escrituras seguidas: así
      // un padre que guarda categorías y youtubers casi a la vez provoca
      // una sola recarga y no dos.
      _debounce?.cancel();
      _debounce = Timer(
        const Duration(milliseconds: 900),
        () => _recargarPorCambio(data),
      );
    });
  }

  /// Resume en un texto los campos que SÍ deben provocar una recarga.
  ///
  /// Se ordenan antes de unirlos: Firestore no garantiza el orden de un
  /// array, y una lista reordenada sin cambiar de contenido no es un cambio.
  String _huellaDe(Map<String, dynamic> data) {
    List<String> lista(String campo) {
      final v = data[campo];
      if (v is! List) return const [];
      return v.map((e) => e.toString()).toList()..sort();
    }

    // El interruptor de youtubers entra en la huella: al apagarlo el padre,
    // los videos de youtubers tienen que salir de la lista en ese momento.
    return '${lista('categorias_permitidas').join(',')}'
        '|${lista('youtubers_seleccionados').join(',')}'
        '|${FirestoreService.youtubersHabilitados(data)}'
        // Los fijados en SU orden (sin ordenar): reordenar es un cambio.
        '|${VideosNinoService.idsDe(data['videos_fijados']).join(',')}'
        '|${lista('videos_ocultos').join(',')}'
        // El filtro de palabras del padre y los videos que dejó pasar.
        '|${lista('palabras_bloqueadas').join(',')}'
        '|${lista('videos_permitidos').join(',')}';
  }

  /// Rehace la lista con las categorías nuevas, sin cortar la reproducción.
  Future<void> _recargarPorCambio(Map<String, dynamic> datosNino) async {
    if (_recargandoPorCambio || !mounted) return;
    _recargandoPorCambio = true;

    final padreId = (datosNino['id_padre'] ?? '').toString();
    if (padreId.isEmpty) {
      _recargandoPorCambio = false;
      return;
    }

    try {
      final datos = await VideosNinoService.obtener(
        ninoId: widget.ninoId,
        padreId: padreId,
      );

      if (!mounted) return;

      // ⚠️ Esto llamaba a `mezclarConPrioridad` con `shuffle()` sin semilla.
      // El ciclo 1-2-1 seguía saliendo, así que no se veía roto, pero a
      // partir del primer cambio de categorías el teléfono del padre y el
      // del niño mostraban listas distintas, y el catálogo volvía a salir
      // agrupado por categoría. `ordenDeReproduccion` es el mismo orden que
      // se calculó al arrancar.
      final nuevos = VideosNinoService.ordenDeReproduccion(datos);

      // Sin videos: el padre quitó todas las categorías. Se sale a la
      // pantalla anterior, que ya sabe explicarlo con sus palabras.
      if (nuevos.isEmpty) {
        if (mounted) {
          controller.pause();
          Navigator.pop(context);
        }
        return;
      }

      // ── LA DECISIÓN QUE IMPORTA (cambió el 16 de octubre de 2026) ──────
      //
      // Antes, si el video en pantalla dejaba de estar permitido, se cortaba
      // y se saltaba al video 0. Para el niño eso era "la lista se devolvió
      // al inicio", y pasaba también cuando ÉL cambiaba sus youtubers.
      //
      // Ahora nada se corta: el video en pantalla termina, lo ya visto se
      // queda y solo cambia lo que viene después. El niño no nota que la
      // lista se actualizó. Detalle en `fusionarEnCurso`.
      final nuevosFijados = datos.fijados
          .where((f) => !_fijadosPrevios.contains(f))
          .toList();
      _fijadosPrevios = datos.fijados.toSet();

      final fusion = VideosNinoService.fusionarEnCurso(
        actual: _videos,
        indice: indice,
        nueva: nuevos,
        subirTrasActual: nuevosFijados,
      );
      final idEnPantalla = (videoActual['video_id'] ?? '').toString();
      final sigueValiendo = nuevos.any(
        (v) => (v['video_id'] ?? '').toString() == idEnPantalla,
      );

      setState(() {
        _videos = fusion.lista;
        indice = fusion.indice;
        _retirado = sigueValiendo ? null : idEnPantalla;
      });

      // El `PageView` no se entera de que la lista cambió. Se le dice en
      // qué página quedó el video en pantalla: es el mismo video, así que
      // el salto no se ve.
      if (_paginas.hasClients) {
        _paginas.jumpToPage(indice);
      }
      // Lo que sigue pudo cambiar: la reserva se reapunta si hace falta.
      _prepararReserva(indice + 1);
    } catch (e) {
      // Un fallo aquí NO puede cortarle los videos al niño: se queda con la
      // lista que ya tenía y se reintentará al siguiente cambio.
      debugPrint('recargarPorCambio error: $e');
    } finally {
      _recargandoPorCambio = false;
    }
  }

  /// Saca de la lista el video retirado, una vez que ya no está en pantalla.
  void _podarRetirado() {
    final id = _retirado;
    if (id == null) return;
    final i = _videos.indexWhere((v) => (v['video_id'] ?? '').toString() == id);
    if (i < 0) {
      _retirado = null;
      return;
    }
    if (i == indice) return; // sigue sonando
    setState(() {
      _videos.removeAt(i);
      if (i < indice) indice--;
      _retirado = null;
    });
    if (i < indice + 1 && _paginas.hasClients) _paginas.jumpToPage(indice);
    _prepararReserva(indice + 1);
  }

  @override
  void dispose() {
    _vigia?.cancel();
    _debounce?.cancel();
    _suscripcionNino?.cancel();
    searchController
      ..removeListener(onSearchChanged)
      ..dispose();
    searchFocus.dispose();
    _focoFeed.dispose();
    _paginas.dispose();
    for (final c in _ctrls) {
      c.dispose();
    }
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    if (_pantallaCompleta) SystemChrome.setEnabledSystemUIMode(_modoSistemaNormal);
    super.dispose();
  }

  // ═══════════════════════════════════════════════════════════════════════
  // PANTALLA COMPLETA
  //
  // La pantalla está fija en vertical, así que girar el teléfono no hace
  // nada: hace falta un botón. Al tocarlo se gira a horizontal y se ocultan
  // las barras del sistema.
  //
  // ⚠️ El reproductor NO se mueve a otra parte del árbol (eso es lo que hacía
  // `YoutubePlayerBuilder`, y es la trampa de `MissingPluginException`). Sigue
  // en su capa fija: solo se encogen a 0 los huecos de la barra y de la
  // información. El video sigue sonando, sin recargarse.
  //
  // El paquete fija `aspectRatio` al crearse, pero no estorba: su `AspectRatio`
  // recibe restricciones exactas (el `Expanded` y el ancho de pantalla) y en
  // ese caso las respeta e ignora la proporción. YouTube encaja el video con
  // franjas negras, sin recortar nada.
  // ═══════════════════════════════════════════════════════════════════════

  /// El niño ya vive en modo inmersivo (`child_home_screen`, modo kiosco); el
  /// padre, con sus barras normales.
  SystemUiMode get _modoSistemaNormal =>
      widget.esPadre ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky;

  void _alternarPantallaCompleta() {
    final completa = !_pantallaCompleta;
    setState(() => _pantallaCompleta = completa);
    SystemChrome.setPreferredOrientations(completa
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(
        completa ? SystemUiMode.immersiveSticky : _modoSistemaNormal);
  }

  // ── EL ANIMAL DECORATIVO SE FUE CON EL DISEÑO VIEJO ──────────────────
  //
  // Rellenaba los 280 px que quedaban bajo el reproductor en la pantalla
  // anterior. En el feed vertical no hay ese hueco —el video ocupa el
  // centro y debajo van el título y el canal— y ponerlo encima del video
  // sería taparlo.
  //
  // Se quitó entero, no solo su dibujo: cada cambio de video llamaba a
  // `precacheImage` para un asset que ya no se muestra. Trabajo y memoria
  // gastados en un teléfono infantil, a cambio de nada.

  static YoutubePlayerController _nuevoControlador(String id, {required bool mudo}) =>
      YoutubePlayerController(
        initialVideoId: id,
        flags: YoutubePlayerFlags(
          autoPlay: true,
          mute: mudo,
          // Los controles del paquete se dibujan en Flutter encima del video
          // (el iframe ya va con controls=0). Aquí no hacen falta: se pausa
          // tocando la pantalla y se acelera manteniéndola, como en TikTok, y
          // además el feed queda encima del reproductor y no les llegaría el
          // toque. La barra de progreso la dibuja `_BarraProgreso`: el
          // paquete la esconde junto con los controles.
          hideControls: true,
          disableDragSeek: true,
          // ⚠️ La miniatura del paquete usa `metadata.videoId`, que es el
          // del ÚLTIMO video que sonó: mientras el nuevo carga enseñaba la
          // del ANTERIOR, y al pausar tapaba el cuadro congelado con ella.
          // La miniatura buena ya la pone la página.
          hideThumbnail: true,
          enableCaption: false,
          loop: false,
          useHybridComposition: true,
          controlsVisibleAtStart: false,
        ),
      );

  void _iniciarControladores() {
    yaInicio = false;
    _idActivo = idDeIndice(indice);
    final hayReserva = _videos.length > 1;
    _indiceReserva = hayReserva ? (indice + 1) % _videos.length : null;
    _idReserva = hayReserva ? idDeIndice(_indiceReserva!) : null;

    _ctrls = [
      _nuevoControlador(_idActivo, mudo: false),
      // Sin lista que precargar, la reserva arranca con el mismo id: así
      // nunca recibe un id vacío, y queda muda y fuera de pantalla.
      _nuevoControlador(_idReserva ?? _idActivo, mudo: true),
    ];
    for (final c in _ctrls) {
      c.addListener(() => _escucharControlador(c));
    }
  }

  void _escucharControlador(YoutubePlayerController c) {
    if (!mounted) return;
    if (identical(c, controller)) {
      escucharEstado();
    } else {
      _escucharReserva(c);
    }
  }

  /// La reserva solo tiene un trabajo: cargar el siguiente y quedarse quieta.
  void _escucharReserva(YoutubePlayerController c) {
    final v = c.value;
    // Sin nada que preparar (lista de un video, o justo tras intercambiar)
    // no tiene por qué sonar, ni siquiera mudo y fuera de pantalla.
    if (_idReserva == null) {
      if (v.isPlaying) c.pause();
      return;
    }

    if (_erroresQueNoSeArreglan.contains(v.errorCode)) {
      // Que lo descubra el activo cuando le toque: el camino normal ya sabe
      // saltar un video roto. Aquí solo se deja de contar con la reserva.
      _idReserva = null;
      return;
    }

    if (v.playerState == PlayerState.playing &&
        v.metaData.videoId == _idReserva) {
      // Ya bajó lo suficiente para arrancar: se congela en el primer cuadro.
      c.pause();
      if (!_reservaLista) setState(() => _reservaLista = true);
    }
  }

  /// Le pide a la reserva el video de la página [j] (el siguiente).
  ///
  /// Si ya lo tiene, no lo vuelve a cargar: solo actualiza en qué página
  /// espera. La lista da la vuelta, así que en el último video la reserva
  /// prepara el primero.
  void _prepararReserva(int j) {
    if (!mounted) return;
    if (_videos.length < 2) {
      setState(() {
        _indiceReserva = null;
        _idReserva = null;
        _reservaLista = false;
      });
      return;
    }
    j %= _videos.length;
    final id = idDeIndice(j);
    if (id.isEmpty) return;
    if (id == _idReserva) {
      if (_indiceReserva != j) setState(() => _indiceReserva = j);
      return;
    }
    setState(() {
      _indiceReserva = j;
      _idReserva = id;
      _reservaLista = false;
    });
    _reserva
      ..mute()
      ..load(id);
  }

  /// Carga en el activo, sin reserva (deslizar hacia atrás, búsqueda, vigía).
  void _cargarEnActivo(String id) {
    _idActivo = id;
    controller.load(id);
  }

  // ═════════════════════════════════════════════════════════════════════
  // VIDEOS QUE SE QUEDAN PEGADOS
  //
  // Antes solo se atendían los códigos 101 y 150 (el dueño desactivó
  // insertar el video). Los demás dejaban al niño mirando una pantalla
  // negra para siempre, porque el reproductor nunca llega a `ended` y el
  // avance automático nunca se dispara:
  //
  //   2   → el ID del video no es válido
  //   5   → falló el reproductor HTML5
  //   100 → el video se borró, se hizo privado o no existe   ← el más común
  //   101 · 150 → el dueño no permite insertarlo
  //
  // El 100 es el que más se ve: el catálogo se llenó hace semanas y desde
  // entonces algunos videos se borraron de YouTube. Estaban en la lista,
  // pero ya no se pueden ver.
  //
  // Además hay fallos que NO reportan código: el reproductor se queda
  // cargando sin decir nada. Para esos está el vigía de abajo.
  // ═════════════════════════════════════════════════════════════════════

  static const Set<int> _erroresQueNoSeArreglan = {2, 5, 100, 101, 150};

  /// Cuánto se espera a que un video arranque antes de darlo por perdido.
  ///
  /// 15 segundos es generoso para una conexión lenta. Y si de verdad
  /// tardara más, saltarlo sigue siendo mejor: 15 segundos de pantalla
  /// negra para un niño ya es un video roto, aunque técnicamente fuera a
  /// cargar en el segundo 20.
  static const Duration _esperaMaxima = Duration(seconds: 15);

  Timer? _vigia;

  void _armarVigia() {
    _vigia?.cancel();
    _vigia = Timer(_esperaMaxima, () {
      if (!mounted || avanzando) return;
      debugPrint('Vigía: el video ${idDeIndice(indice)} no arrancó, se salta');
      avanzando = true;
      irAlSiguiente();
    });
  }

  void escucharEstado() {
    if (!mounted) return;
    final v = controller.value;

    if (v.isReady && !yaInicio) {
      yaInicio = true;
      Future.microtask(controller.play);
    }

    final enPausa = v.playerState == PlayerState.paused;
    if (enPausa != _enPausa) setState(() => _enPausa = enPausa);

    // Empezó a sonar: el vigía ya no hace falta.
    if (v.playerState == PlayerState.playing) {
      _vigia?.cancel();
      _vigia = null;
      // Solo si lo que suena es EL video pedido: justo después de `load()`
      // el controlador todavía reporta `playing` con los datos del anterior,
      // y destapar ahí enseñaba un instante el video viejo.
      if (!_videoVisible && v.metaData.videoId == _idActivo) {
        setState(() => _videoVisible = true);
      }
    }

    if (_erroresQueNoSeArreglan.contains(v.errorCode) && !avanzando) {
      avanzando = true;
      irAlSiguiente();
      return;
    }

    if (v.playerState == PlayerState.ended && !avanzando) {
      avanzando = true;
      irAlSiguiente();
    }
  }

  // ═══════════════════════════════════════════════════════════════════════
  // EL ÚNICO SITIO QUE CARGA UN VIDEO
  //
  // Todo lo que cambia de video —el final del anterior, el vigía, el gesto
  // del niño, la búsqueda— termina moviendo la página. Y al asentarse la
  // página, esto carga.
  //
  // "Asentarse" es el `ScrollEndNotification`, NO `onPageChanged`.
  // `onPageChanged` salta a mitad del arrastre, en cuanto se cruza la mitad
  // de la página: el video que el niño estaba viendo se cortaba con el dedo
  // todavía encima, que era el "se pausa bruscamente". Ahora el video sigue
  // sonando mientras se desliza y solo cambia cuando la página llega.
  //
  // Tener un solo camino importa: si el gesto cargara por su cuenta y
  // `irAlSiguiente` también, un video que termina justo mientras el niño
  // desliza dispararía dos cargas y el reproductor se quedaría en un estado
  // que ninguna de las dos espera.
  // ═══════════════════════════════════════════════════════════════════════
  void _alCambiarPagina(int nuevo) {
    if (!mounted || _videos.isEmpty) return;
    _vigia?.cancel();

    final id = idDeIndice(nuevo);
    // La reserva ya tiene este video: se intercambian los papeles y arranca
    // al instante, sin pasar por la miniatura si ya estaba lista.
    final usarReserva = _indiceReserva == nuevo && _idReserva == id;
    final reservaLista = _reservaLista;

    setState(() {
      indice = nuevo;
      // Al deslizar se abandona el video que vino de la búsqueda: el niño
      // volvió a su lista.
      reproducirVideoBuscado = false;
      videoBuscado = null;
      mostrarSiguiente = false;
      avanzando = false;
      // La reserva estaba congelada en pausa hasta su `play()`: sin esto
      // asomaría el ▶ un instante en la página nueva.
      _enPausa = false;
      if (usarReserva) {
        _activo = 1 - _activo;
        yaInicio = true;
        _videoVisible = reservaLista;
        // La que era reserva ahora suena; la otra queda libre para el
        // siguiente.
        _indiceReserva = null;
        _idReserva = null;
        _reservaLista = false;
      } else {
        yaInicio = false;
        _videoVisible = false;
      }
    });

    if (usarReserva) {
      _idActivo = id;
      _reserva.pause(); // el que sonaba, ya fuera de pantalla
      controller
        ..unMute()
        ..play();
    } else {
      _cargarEnActivo(id);
    }

    _armarVigia();
    _precargarVecinas(nuevo);
    _podarRetirado();
    // Para que el padre vea, desde su vista previa, en qué video va.
    if (!widget.esPadre) FirestoreService.reportarVideoActual(widget.ninoId, id);
    _prepararReserva(nuevo + 1);
  }

  /// Baja las miniaturas de las páginas de al lado antes de que se vean.
  ///
  /// Sin esto, cada deslizamiento empezaba con un rectángulo negro mientras
  /// la miniatura se descargaba. Es la mitad de la sensación de "no va
  /// fluido": no es que la animación vaya a tirones, es que al llegar no hay
  /// nada que mirar.
  ///
  /// Se precargan la siguiente y la anterior porque el feed se recorre en los
  /// dos sentidos. Las que ya estén en la caché de imágenes de Flutter no
  /// cuestan nada: `precacheImage` las resuelve al instante.
  void _precargarVecinas(int desde) {
    for (final i in [desde + 1, desde - 1]) {
      if (i < 0 || i >= _videos.length) continue;
      final id = (_videos[i]['video_id'] ?? '').toString();
      if (id.isEmpty) continue;
      precacheImage(
        NetworkImage('https://img.youtube.com/vi/$id/hqdefault.jpg'),
        context,
        // Una miniatura que no se puede bajar no es un error que valga
        // interrumpir nada: la página la pedirá otra vez y mostrará su
        // propio respaldo.
        onError: (_, _) {},
      );
    }
  }

  Future<void> irAlSiguiente() async {
    _vigia?.cancel();

    // ⚠️ Estos dos `return` tenían una fuga grave: quien llama pone
    // `avanzando = true` ANTES de invocar este método, así que salir por
    // aquí sin devolverlo a false dejaba la bandera trabada para siempre...
    // y con ella trabado el avance automático del resto de la sesión. El
    // niño terminaba viendo el mismo video una y otra vez sin entender por
    // qué, y sin forma de salir.
    if (!mounted || _videos.isEmpty) {
      avanzando = false;
      return;
    }

    setState(() => mostrarSiguiente = true);

    await Future.delayed(const Duration(milliseconds: 800));

    if (!mounted || _videos.isEmpty) {
      avanzando = false;
      return;
    }

    // Un solo video en la lista: no hay página a la que ir, así que se
    // recarga en el sitio. Sin esto, `animateToPage` al mismo índice no
    // dispara `onPageChanged` y las banderas se quedarían trabadas —el
    // mismo fallo que arreglan los `return` de arriba, por otra puerta—.
    if (_videos.length == 1) {
      setState(() {
        mostrarSiguiente = false;
        avanzando = false;
        yaInicio = false;
        _videoVisible = false;
      });
      _cargarEnActivo(idDeIndice(0));
      _armarVigia();
      return;
    }

    final siguiente = (indice + 1) % _videos.length;

    // Si el PageView todavía no está montado no hay página que mover, y
    // pedírselo lanza. Se carga a mano y se deja el índice donde toca.
    if (!_paginas.hasClients) {
      setState(() {
        indice = siguiente;
        mostrarSiguiente = false;
        avanzando = false;
        yaInicio = false;
        _videoVisible = false;
      });
      _cargarEnActivo(idDeIndice(siguiente));
      _armarVigia();
      return;
    }

    // Del último al primero se salta sin animar. Animar recorrería las
    // 600 páginas intermedias.
    if (siguiente == 0) {
      _paginas.jumpToPage(0);
    } else {
      await _paginas.animateToPage(
        siguiente,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
    // El resto lo hace `_alCambiarPagina`.
  }

  // ── EL BOTÓN "SALTAR" SE FUE CON EL RIEL ────────────────────────────
  //
  // Existía para un video pegado en negro, cuando deslizar solo funcionaba
  // FUERA del reproductor. Ahora el feed recibe el dedo en toda la pantalla,
  // video incluido, así que un video trabado se pasa deslizando igual que
  // cualquier otro. El vigía sigue saltando solo los que no arrancan.

  /// Un toque en cualquier punto de la pantalla pausa o reanuda.
  void _alternarPausa() {
    if (_videos.isEmpty) return;
    // Se decide por lo que hace el reproductor, no por el último toque.
    _enPausa ? controller.play() : controller.pause();
  }

  // ── CONTROL REMOTO Y TECLADO (TV, Chromebook) ───────────────────────
  //
  // Sin dedo no hay deslizar ni tocar. Mientras el foco está en el feed:
  //   ↑ ↓          cambian de video, como deslizar;
  //   OK / Enter   pausa o reanuda, como tocar;
  //   ← →          llevan el foco a los botones (Salir, Canales, Buscar).
  // Desde un botón, ↑ ↓ siguen la navegación normal y, si no hay nada en
  // esa dirección, el foco vuelve al feed.
  //
  // Va en `onKeyEvent` de un `Focus` y no en `CallbackShortcuts`: OK sobre
  // un botón debe activar el botón, no pausar. `onKeyEvent` puede devolver
  // `ignored` y dejar pasar la tecla; un atajo se la quedaría siempre.
  KeyEventResult _teclaDelFeed(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || mostrarBuscador) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final vertical =
        k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp;

    if (!_focoFeed.hasPrimaryFocus) {
      if (!vertical) return KeyEventResult.ignored;
      final enfocado = FocusManager.instance.primaryFocus;
      final movio = enfocado?.focusInDirection(
            k == LogicalKeyboardKey.arrowDown
                ? TraversalDirection.down
                : TraversalDirection.up,
          ) ??
          false;
      if (!movio) _focoFeed.requestFocus();
      return KeyEventResult.handled;
    }

    if (vertical) {
      if (_pantallaCompleta || _videos.isEmpty) return KeyEventResult.handled;
      final destino = (indice + (k == LogicalKeyboardKey.arrowDown ? 1 : -1))
          .clamp(0, _videos.length - 1);
      if (destino != indice) {
        _paginas.animateToPage(
          destino,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      _alternarPausa();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _focoFeed.nextFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      _focoFeed.previousFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Mantener el dedo apretado = 2x; al soltarlo vuelve a velocidad normal.
  void _cambiarVelocidad(bool rapido) {
    if (_videos.isEmpty) return;
    setState(() => _rapido = rapido);
    controller.setPlaybackRate(rapido ? 2.0 : 1.0);
    if (rapido) controller.play();
  }

  void onSearchChanged() {
    final query = searchController.text.trim().toLowerCase();

    if (query.isEmpty) {
      setState(() => resultados = []);
      return;
    }

    // Se busca sobre `_videos`, la lista que de verdad se reproduce, no
    // sobre la base de rearmado: esa no lleva youtubers, y un niño que busca
    // por el nombre del youtuber que él mismo eligió no encontraría nada.
    final filtrados = _videos.where((v) {
      final titulo = (v['titulo'] as String? ?? '').toLowerCase();
      final canal = (v['canal'] as String? ?? '').toLowerCase();
      return titulo.contains(query) || canal.contains(query);
    }).toList();

    setState(() => resultados = filtrados);
  }

  void abrirBuscador() {
    setState(() {
      mostrarBuscador = true;
      buscandoActivo = true;
    });

    controller.pause();

    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) searchFocus.requestFocus();
    });
  }

  void cerrarBuscador() {
    searchController.clear();
    searchFocus.unfocus();

    setState(() {
      mostrarBuscador = false;
      buscandoActivo = false;
      resultados = [];
    });

    controller.play();
  }

  void reproducirDesdeBusqueda(Map<String, dynamic> videoElegido) {
    cerrarBuscador();

    final videoId = videoElegido['video_id'] as String? ?? '';
    if (videoId.isEmpty) return;

    // El buscador ahora mira la MISMA lista que se reproduce, así que lo
    // normal es que el video elegido tenga su página. Se salta a ella y el
    // feed queda coherente: si el niño sigue deslizando desde ahí, continúa
    // por donde está, no por donde estaba antes de buscar.
    final enLista = _videos.indexWhere(
      (v) => (v['video_id'] ?? '').toString() == videoId,
    );

    if (enLista >= 0) {
      // `jumpToPage` no avisa cuando ya se está en esa página, y tampoco
      // sirve si el PageView aún no tiene clientes. En los dos casos se
      // llama al mismo sitio que llamaría el gesto.
      if (enLista == indice || !_paginas.hasClients) {
        _alCambiarPagina(enLista);
      } else {
        _paginas.jumpToPage(enLista);
      }
      return;
    }

    // Respaldo para un video que no esté en la lista de reproducción.
    setState(() {
      videoBuscado = videoElegido;
      reproducirVideoBuscado = true;
      mostrarSiguiente = false;
      avanzando = false;
      yaInicio = false;
      _videoVisible = false;
    });

    _cargarEnActivo(videoId);
  }

  String idDeIndice(int i) => _videos[i]['video_id'] as String? ?? '';

  /// El video que está sonando ahora mismo.
  ///
  /// Los getters `titulo`, `categoria` y `canal` sí se fueron con el diseño
  /// anterior —cada página pinta su propia información desde el mapa que le
  /// toca—, pero este se queda: lo necesitan las recargas para saber en qué
  /// video estaba el niño y no cortárselo.
  ///
  /// El índice se recorta a propósito. `_recargarPorCambio` puede dejar
  /// `indice` apuntando fuera de una lista que acaba de encoger, y este
  /// getter se consulta justo ahí: sin el `clamp` sería un RangeError en el
  /// peor momento, con el niño mirando.
  Map<String, dynamic> get videoActual {
    if (_videos.isEmpty) return const <String, dynamic>{};
    return _videos[indice.clamp(0, _videos.length - 1)];
  }

  void volverAtras() {
    controller.pause();
    Navigator.pop(context);
  }

  Future<void> abrirCanales() async {
    controller.pause();

    final resultado = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChildYoutubersGalleryScreen(
          ninoId: widget.ninoId,
          nombreNino: widget.nombreNino,
        ),
      ),
    );

    // No se rearma aquí. La galería guarda en Firestore, y de eso ya se
    // entera `_escucharCambiosDelPadre`, que fusiona sin mover al niño.
    // Antes había un segundo camino (`recargarVideosYoutubersSinReset`) que
    // rebarajaba la lista entera al volver: era la mitad del "se devuelve al
    // inicio", y además competía con el otro.
    if (resultado == true) debugPrint('Youtubers cambiados desde la galería');

    if (!mounted) return;
    controller.play();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
          onWillPop: () async {
            // Atrás en pantalla completa vuelve al feed, como en YouTube.
            if (_pantallaCompleta) {
              _alternarPantallaCompleta();
              return false;
            }
            if (mostrarBuscador) {
              cerrarBuscador();
              return false;
            }

            controller.pause();
            return true;
          },
          child: Focus(
            focusNode: _focoFeed,
            autofocus: true,
            onKeyEvent: _teclaDelFeed,
            child: Scaffold(
            backgroundColor: Colors.black,
            resizeToAvoidBottomInset: false,
            body: Stack(
              children: [
                // ── FONDO INMERSIVO, DEBAJO DEL REPRODUCTOR ────────────
                //
                // Antes vivía dentro de cada página. Ahora las páginas van
                // ENCIMA del reproductor, y un fondo pintado en ellas lo
                // taparía. Por eso es una capa propia, la más baja, con el
                // fondo del video que suena; al cambiar de video se funde.
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: _FondoInmersivo(
                    key: ValueKey(videoActual['video_id']),
                    id: (videoActual['video_id'] ?? '').toString(),
                  ),
                ),

                // ── LOS DOS REPRODUCTORES, ENCIMA DEL FONDO ────────────
                // Siempre en este orden y con su llave: nunca cambian de
                // sitio en el árbol, aunque intercambien papeles.
                _capaDelReproductor(0),
                _capaDelReproductor(1),

                // ── EL FEED, ENCIMA Y TRANSPARENTE ─────────────────────
                //
                // Va encima para que el dedo funcione en TODA la pantalla,
                // video incluido: tocar pausa, mantener acelera, deslizar
                // cambia. La página actual deja un hueco transparente justo
                // donde está el video, así que no se dibuja nada sobre él.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _alternarPausa,
                  onLongPressStart: (_) => _cambiarVelocidad(true),
                  onLongPressEnd: (_) => _cambiarVelocidad(false),
                  onLongPressCancel: () {
                    if (_rapido) _cambiarVelocidad(false);
                  },
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (aviso) {
                      if (aviso.depth != 0) return false;
                      if (aviso is ScrollStartNotification && !_arrastrando) {
                        setState(() => _arrastrando = true);
                      } else if (aviso is ScrollEndNotification) {
                        if (_arrastrando) setState(() => _arrastrando = false);
                        // La página ya llegó: ahora sí se cambia de video.
                        final asentada = _paginas.page?.round();
                        if (asentada != null && asentada != indice) {
                          _alCambiarPagina(asentada);
                        }
                      }
                      return false;
                    },
                    child: PageView.builder(
                      controller: _paginas,
                      scrollDirection: Axis.vertical,
                      // Mientras el buscador está abierto el dedo del niño
                      // escribe, no navega.
                      // En pantalla completa tampoco: las páginas están
                      // pensadas para vertical y no coincidirían con el video.
                      physics: mostrarBuscador || _pantallaCompleta
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      itemCount: _videos.isEmpty ? 1 : _videos.length,
                      itemBuilder: (context, i) {
                        // Página vacía en pantalla completa: el feed sigue
                        // encima para recibir el toque (pausa) y el 2x.
                        if (_videos.isEmpty || _pantallaCompleta) {
                          return const SizedBox.shrink();
                        }
                        return _PaginaDeVideo(
                          video: _videos[i],
                          // El contador es de la sesión, no de la página.
                          posicion: '${i + 1}/${_videos.length}',
                          // La página actual cuando ya suena, y la
                          // siguiente cuando la reserva ya tiene su primer
                          // cuadro: así al deslizar entra el video, no la
                          // miniatura.
                          dejarVerVideo: (i == indice && _videoVisible) ||
                              (i == _indiceReserva && _reservaLista),
                          pausado: i == indice && _enPausa,
                        );
                      },
                    ),
                  ),
                ),

                // Adelantar o devolver arrastrando la barra de progreso. Va
                // encima del feed porque la barra de verdad vive en la capa
                // del reproductor, que no recibe toques. Mientras se desliza
                // la página se quita: la barra de abajo viaja con su video.
                if (_videos.isNotEmpty && !_arrastrando && !mostrarBuscador)
                  _BarraBuscar(
                    controller: controller,
                    pantallaCompleta: _pantallaCompleta,
                  ),

                if (_rapido) const _AvisoRapido(),

                if (indice == 0 &&
                    !mostrarBuscador &&
                    !_arrastrando &&
                    !_pantallaCompleta)
                  const _PistaDeslizar(),

                if (_pantallaCompleta) ...[
                  if (_enPausa)
                    Center(
                      child: IgnorePointer(
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 72,
                          color: Colors.white.withOpacity(0.85),
                        ),
                      ),
                    ),
                  // En la franja de la derecha, fuera del video: no se tapa
                  // el reproductor (términos de YouTube).
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12, right: 4),
                        child: _BotonCircular(
                          icono: Icons.fullscreen_exit_rounded,
                          etiqueta: 'Salir',
                          onTap: _alternarPantallaCompleta,
                        ),
                      ),
                    ),
                  ),
                ] else if (!mostrarBuscador)
                  _BarraSuperior(
                    onPantallaCompleta: _alternarPantallaCompleta,
                    onSalir: volverAtras,
                    // La galería cambia los youtubers DEL NIÑO: no es del
                    // padre, que los elige desde el detalle del hijo.
                    onCanales: _youtubersHabilitados && !widget.esPadre
                        ? abrirCanales
                        : null,
                    onBuscar: abrirBuscador,
                    buscandoDestacado: reproducirVideoBuscado,
                  ),

                if (mostrarBuscador)
                  PanelBuscador(
                    controller: searchController,
                    focusNode: searchFocus,
                    resultados: resultados,
                    onCerrar: cerrarBuscador,
                    onElegir: reproducirDesdeBusqueda,
                  ),
              ],
            ),
          ),
          ),
        );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // EL REPRODUCTOR NO VIAJA CON LAS PÁGINAS
  //
  // El primer intento metía el `player` dentro de la página que estaba en
  // pantalla. Parecía lo natural y estaba mal: `PageView` destruye las
  // páginas que salen del viewport, así que cada deslizamiento **desmontaba
  // y volvía a montar el reproductor**. Con él se iba su WebView, y el
  // `YoutubePlayerController` —que sigue vivo— llamaba a `load()` contra un
  // canal muerto:
  //
  //     MissingPluginException: No implementation found for method
  //     evaluateJavascript on channel flutter_inappwebview_0
  //
  // Un try/catch habría tapado el mensaje sin arreglar nada: el WebView
  // seguiría recreándose en cada deslizamiento, con su coste y sus fallos
  // intermitentes.
  //
  // Ahora el reproductor se monta UNA vez, en una capa fija DEBAJO del
  // feed, y nunca cambia de sitio en el árbol. Las páginas solo llevan
  // miniatura y texto, y la actual deja su hueco transparente.
  //
  // ── CÓMO ENCAJA CON LO QUE HAY ENCIMA ────────────────────────────────
  //
  // Esta capa repite la MISMA columna que las páginas —16:9, un hueco de
  // 16 px y un bloque de información de altura fija— pero con el bloque
  // vacío. Al ser idénticas geométricamente, el reproductor cae justo bajo
  // el hueco de la página actual, al píxel.
  //
  // De ahí que `_kAlturaInfo` sea una constante y no el alto natural del
  // texto: si el bloque creciera con títulos largos, el video se movería
  // de una página a otra y el reproductor dejaría de coincidir.
  //
  // ── SE DESPLAZA CON EL DEDO ──────────────────────────────────────────
  //
  // Antes se desvanecía al empezar a arrastrar y se veía la miniatura: el
  // video "se apagaba" en cuanto el niño lo tocaba. Ahora la capa se mueve
  // lo mismo que la página (`(indice - page) * alto`), así que el video sube
  // con el dedo SIN dejar de sonar, como en TikTok. Es solo un `Transform`:
  // el reproductor no se reconstruye, y el WebView sigue siendo el mismo.
  // ═══════════════════════════════════════════════════════════════════════
  bool _arrastrando = false;

  Widget _capaDelReproductor(int slot) {
    final c = _ctrls[slot];
    // Los toques los recibe el feed, que está encima. Esto es solo para que
    // el WebView no intente quedarse con ninguno.
    return IgnorePointer(
      key: ValueKey('reproductor_$slot'),
      child: LayoutBuilder(
        builder: (context, caja) => AnimatedBuilder(
          animation: _paginas,
          builder: (context, hijo) {
            final pagina = _paginas.hasClients
                ? (_paginas.page ?? indice.toDouble())
                : indice.toDouble();
            // Cada uno se pega a SU página: el activo a la actual, la
            // reserva a la siguiente. Sin página, fuera de la pantalla.
            final suPagina = slot == _activo ? indice : _indiceReserva;
            final dy = suPagina == null
                ? caja.maxHeight * 2
                : (suPagina - pagina) * caja.maxHeight;
            return Transform.translate(offset: Offset(0, dy), child: hijo);
          },
          // En pantalla completa cambian las medidas, NUNCA los widgets: el
          // árbol queda igual y el reproductor no se recrea.
          child: SafeArea(
            child: Column(
              children: [
                SizedBox(height: _pantallaCompleta ? 0 : _kAlturaBarra),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: _pantallaCompleta ? _kFranjaCompleta : 0,
                    ),
                  // La sombra despega el video del fondo desenfocado. Va en
                  // esta capa, detrás del reproductor: en la página quedaría
                  // pintada encima del video.
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.55),
                          blurRadius: 28,
                          spreadRadius: 2,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.black,
                      // El reproductor toma las proporciones del hueco, no
                      // 16:9. YouTube encaja el video dentro con franjas
                      // negras: NO se recorta nada (lo exigen sus términos),
                      // y un Short vertical llena el alto en vez de verse
                      // como un sello en medio de una franja.
                      //
                      // ⚠️ El paquete lee `aspectRatio` una sola vez, al
                      // crearse. Sirve porque el hueco no cambia: la pantalla
                      // está fija en vertical y el teclado no la encoge
                      // (`resizeToAvoidBottomInset: false`).
                      child: LayoutBuilder(
                        builder: (context, hueco) => YoutubePlayer(
                          controller: c,
                          aspectRatio: hueco.maxWidth / hueco.maxHeight,
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
                // Los mismos 16 px que separan el video del texto en las
                // páginas: la barra vive dentro de ese hueco, sin moverlo.
                SizedBox(
                  height: _pantallaCompleta ? 3 : 16,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _BarraProgreso(controller: c),
                  ),
                ),
                // El mismo hueco que ocupa la información en las páginas.
                SizedBox(height: _pantallaCompleta ? 0 : _kAlturaInfo),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Alto fijo del bloque de información, compartido por la página y por la
/// capa del reproductor.
///
/// Es una constante y no el alto natural del texto a propósito: si creciera
/// con los títulos largos, el video quedaría a distinta altura en cada
/// página y el reproductor —que está clavado— dejaría de coincidir con la
/// miniatura de debajo.
const double _kAlturaInfo = 148;

/// Lo que ocupan arriba los botones Salir · Canales · Buscar.
///
/// El hueco del video empieza debajo, para que los botones nunca queden
/// encima del reproductor (sus términos prohíben taparlo). Igual que
/// [_kAlturaInfo], es una constante compartida por la página y por la capa
/// del reproductor: si cada una la midiera por su cuenta, el video dejaría
/// de caer sobre su miniatura.
const double _kAlturaBarra = 84;

/// En pantalla completa, la franja a la derecha del video donde va el botón
/// de salir: así no queda encima del reproductor.
const double _kFranjaCompleta = 56;

/// Una página del feed: hueco del video, título, canal y chips.
///
/// Nunca monta el reproductor — ver la nota de `_capaDelReproductor`. Su
/// fondo es transparente porque el reproductor está DEBAJO: un fondo pintado
/// lo taparía. El desenfocado es `_FondoInmersivo`, la capa más baja.
class _PaginaDeVideo extends StatelessWidget {
  final Map<String, dynamic> video;
  final String posicion;

  /// Es la página que suena y el video ya arrancó: el hueco se deja vacío
  /// para que se vea el reproductor. Si no, va la miniatura.
  final bool dejarVerVideo;
  final bool pausado;

  const _PaginaDeVideo({
    required this.video,
    required this.posicion,
    required this.dejarVerVideo,
    required this.pausado,
  });

  @override
  Widget build(BuildContext context) {
    final id = (video['video_id'] ?? '').toString();
    final titulo = (video['titulo'] ?? 'Video').toString();
    final canal = (video['canal'] ?? '').toString();
    final categoria = (video['categoria'] ?? '').toString();

    return SafeArea(
      child: Column(
        children: [
          const SizedBox(height: _kAlturaBarra),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Se funde en vez de desaparecer: el video "aparece" debajo de
                // su propia miniatura, que es la transición que no se nota.
                AnimatedOpacity(
                  opacity: dejarVerVideo ? 0 : 1,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  child: id.isEmpty
                      ? Container(color: AppColors.bgCard)
                      : Image.network(
                          'https://img.youtube.com/vi/$id/hqdefault.jpg',
                          // `contain` y no `cover`: el hueco ya no es 16:9, y
                          // la miniatura tiene que verse como el video que
                          // va a aparecer debajo, entera y con franjas.
                          fit: BoxFit.contain,
                          // Sin esto, al reconstruirse la página la imagen
                          // parpadea a vacío antes de volver a pintarse.
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) =>
                              Container(color: AppColors.bgCard),
                        ),
                ),
                // Solo mientras está en pausa, como en TikTok: le dice al
                // niño por qué el video se quedó quieto.
                if (pausado)
                  Center(
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 72,
                      color: Colors.white.withOpacity(0.85),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: _kAlturaInfo,
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  if (canal.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.play_circle_outline_rounded,
                          color: Colors.white54,
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            canal,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (categoria.isNotEmpty)
                        ChipWidget(
                          label: categoria,
                          color: AppColors.accentCyan,
                        ),
                      ChipWidget(
                        label: posicion,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El fondo de una página: la miniatura ampliada y desenfocada.
///
/// Va en su propio widget y no incrustado arriba por una razón de
/// rendimiento: `_PaginaDeVideo` se reconstruye en cada cambio de posición
/// del feed, y al ser este `const`-able por `id`, Flutter se salta su
/// reconstrucción mientras el video no cambie.
class _FondoInmersivo extends StatelessWidget {
  final String id;

  const _FondoInmersivo({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    if (id.isEmpty) return const ColoredBox(color: Colors.black);

    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
          child: Image.network(
            'https://img.youtube.com/vi/$id/hqdefault.jpg',
            fit: BoxFit.cover,
            gaplessPlayback: true,
            // Mientras no haya imagen, negro — no el gris del tema. Un
            // destello claro entre dos videos se nota muchísimo más que un
            // fondo oscuro que se mantiene.
            errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
            loadingBuilder: (contexto, hijo, progreso) =>
                progreso == null ? hijo : const ColoredBox(color: Colors.black),
          ),
        ),

        // ── EL VELO ──────────────────────────────────────────────────────
        //
        // Sin él, una miniatura clara deja el título blanco ilegible y los
        // iconos del riel perdidos. Es más oscuro arriba y abajo —donde
        // están el riel y el texto— y más claro en el centro, que es por
        // donde asoma el color alrededor del video.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withOpacity(0.72),
                Colors.black.withOpacity(0.42),
                Colors.black.withOpacity(0.78),
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

/// La barra fina de progreso bajo el video.
///
/// El paquete la esconde junto con los controles (`hideControls`), así que
/// se dibuja aquí. Solo esta barrita se repinta con cada tic de posición, no
/// la pantalla.
/// Una franja táctil, invisible mientras no se toca, justo encima de
/// [_BarraProgreso]. Al arrastrarla (o tocarla) dibuja una barra más gruesa
/// con su punto y el tiempo, y al soltar salta a ese punto del video.
///
/// No dibuja nada sobre el video salvo mientras se arrastra (los términos de
/// YouTube prohíben taparlo). La franja que recibe el dedo sí lo pisa 18 px,
/// pero es transparente: es la misma idea que el feed, que también está
/// encima del video para recibir los toques.
class _BarraBuscar extends StatefulWidget {
  final YoutubePlayerController controller;
  final bool pantallaCompleta;

  const _BarraBuscar({required this.controller, required this.pantallaCompleta});

  @override
  State<_BarraBuscar> createState() => _BarraBuscarState();
}

class _BarraBuscarState extends State<_BarraBuscar> {
  static const double _alto = 36;

  /// Dónde está el dedo (0–1), o null si no se está arrastrando.
  double? _destino;

  Duration get _total => widget.controller.metadata.duration;

  void _mover(double x, double ancho) {
    if (_total == Duration.zero) return; // sin duración aún no hay a dónde ir
    setState(() => _destino = (x / ancho).clamp(0.0, 1.0));
  }

  void _soltar() {
    final d = _destino;
    if (d == null) return;
    widget.controller.seekTo(
      Duration(milliseconds: (_total.inMilliseconds * d).round()),
      allowSeekAhead: true,
    );
    setState(() => _destino = null);
  }

  static String _hms(Duration t) {
    final m = t.inMinutes, s = t.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    // La línea de la barra: arriba del hueco de 16 px que separa el video
    // del texto, o pegada abajo en pantalla completa (ver `_capaDelReproductor`).
    final abajo = MediaQuery.of(context).padding.bottom +
        (widget.pantallaCompleta ? 1.5 : _kAlturaInfo + 16 - 1.5);

    return Positioned(
      left: 0,
      right: 0,
      bottom: (abajo - _alto / 2).clamp(0.0, double.infinity),
      height: _alto,
      child: LayoutBuilder(
        builder: (context, caja) {
          final ancho = caja.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (e) => _mover(e.localPosition.dx, ancho),
            onHorizontalDragUpdate: (e) => _mover(e.localPosition.dx, ancho),
            onHorizontalDragEnd: (_) => _soltar(),
            onHorizontalDragCancel: () => setState(() => _destino = null),
            onTapDown: (e) => _mover(e.localPosition.dx, ancho),
            onTapUp: (_) => _soltar(),
            onTapCancel: () => setState(() => _destino = null),
            child: _destino == null
                ? const SizedBox.expand()
                : _dibujo(_destino!, ancho),
          );
        },
      ),
    );
  }

  Widget _dibujo(double d, double ancho) {
    final x = d * ancho;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // La barra gruesa, tapando la fina de abajo mientras se arrastra.
        Positioned(
          left: 0,
          right: 0,
          top: _alto / 2 - 3,
          height: 6,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: d,
              backgroundColor: Colors.white.withOpacity(0.25),
              valueColor: const AlwaysStoppedAnimation(AppColors.accentCyan),
            ),
          ),
        ),
        Positioned(
          left: x - 8,
          top: _alto / 2 - 8,
          child: Container(
            width: 16,
            height: 16,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
          ),
        ),
        // El tiempo, arriba del dedo para que el dedo no lo tape.
        Positioned(
          left: (x - 50).clamp(4.0, ancho - 104),
          bottom: _alto + 6,
          width: 100,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_hms(_total * d)} / ${_hms(_total)}',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BarraProgreso extends StatelessWidget {
  final YoutubePlayerController controller;

  const _BarraProgreso({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<YoutubePlayerValue>(
      valueListenable: controller,
      builder: (_, v, __) {
        final total = controller.metadata.duration.inMilliseconds;
        final avance = total > 0
            ? (v.position.inMilliseconds / total).clamp(0.0, 1.0)
            : 0.0;
        return LinearProgressIndicator(
          value: avance,
          minHeight: 3,
          backgroundColor: Colors.white.withOpacity(0.14),
          valueColor: const AlwaysStoppedAnimation(AppColors.accentCyan),
        );
      },
    );
  }
}

/// Salir, Canales y Buscar, arriba y en fila.
///
/// Antes eran un riel a la derecha, y ese riel le quitaba 76 px de ancho al
/// video (si no, tapaba los botones de YouTube). Arriba no se cruzan con el
/// video, que ahora ocupa todo el ancho.
///
/// [onCanales] nulo = el padre apagó los youtubers de este niño: el botón no
/// se dibuja, pero su sitio se guarda para que Buscar no se corra al centro.
class _BarraSuperior extends StatelessWidget {
  final VoidCallback onSalir;
  final VoidCallback? onCanales;
  final VoidCallback onBuscar;
  final VoidCallback onPantallaCompleta;
  final bool buscandoDestacado;

  const _BarraSuperior({
    required this.onSalir,
    required this.onCanales,
    required this.onBuscar,
    required this.onPantallaCompleta,
    required this.buscandoDestacado,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _BotonCircular(
                icono: Icons.close_rounded,
                etiqueta: 'Salir',
                onTap: onSalir,
              ),
              if (onCanales != null)
                _BotonCircular(
                  icono: Icons.grid_view_rounded,
                  etiqueta: 'Canales',
                  onTap: onCanales!,
                )
              else
                const SizedBox(width: 46),
              _BotonCircular(
                icono: Icons.fullscreen_rounded,
                etiqueta: 'Completa',
                onTap: onPantallaCompleta,
              ),
              _BotonCircular(
                icono: Icons.search_rounded,
                etiqueta: 'Buscar',
                onTap: onBuscar,
                destacado: buscandoDestacado,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BotonCircular extends StatelessWidget {
  final IconData icono;
  final String etiqueta;
  final VoidCallback onTap;
  final bool destacado;

  const _BotonCircular({
    required this.icono,
    required this.etiqueta,
    required this.onTap,
    this.destacado = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.12),
              border: Border.all(
                color: destacado
                    ? AppColors.accentViolet
                    : Colors.white.withOpacity(0.22),
                width: 1.4,
              ),
            ),
            child: Icon(
              icono,
              color: destacado ? AppColors.accentViolet : Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            etiqueta,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: GoogleFonts.poppins(
              color: Colors.white70,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// "2x" mientras el niño mantiene el dedo apretado.
class _AvisoRapido extends StatelessWidget {
  const _AvisoRapido();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 84),
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.55),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fast_forward_rounded,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    '2x',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La pista de "desliza hacia arriba", solo en el primer video.
class _PistaDeslizar extends StatelessWidget {
  const _PistaDeslizar();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: IgnorePointer(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: Colors.white70,
                  size: 30,
                ),
                Text(
                  'Desliza para el siguiente',
                  style: GoogleFonts.poppins(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PanelBuscador extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<Map<String, dynamic>> resultados;
  final VoidCallback onCerrar;
  final void Function(Map<String, dynamic>) onElegir;

  const PanelBuscador({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.resultados,
    required this.onCerrar,
    required this.onElegir,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bgPrimary,
      // El panel cubre la pantalla entera, así que su primer elemento caía
      // debajo de la cámara en los teléfonos con muesca o perforación. El
      // campo de búsqueda quedaba partido por el agujero.
      //
      // El feed de abajo no lo necesitaba: el video va centrado y nunca
      // llega al borde superior. Este sí.
      child: SafeArea(
        child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.bgCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.accentCyan.withOpacity(0.35),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(left: 12, right: 8),
                          child: Icon(
                            Icons.search_rounded,
                            color: AppColors.accentCyan,
                            size: 18,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: controller,
                            focusNode: focusNode,
                            style: GoogleFonts.poppins(
                              color: AppColors.textPearl,
                              fontSize: 13,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Buscar video o canal...',
                              hintStyle: GoogleFonts.poppins(
                                color: AppColors.textMuted,
                                fontSize: 13,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                            ),
                          ),
                        ),
                        if (controller.text.isNotEmpty)
                          Tocable(
                            onTap: controller.clear,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Icon(
                                Icons.close_rounded,
                                color: AppColors.textMuted,
                                size: 18,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Tocable(
                  onTap: onCerrar,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppColors.bgCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.accentCyan.withOpacity(0.20),
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Cancelar',
                      style: GoogleFonts.poppins(
                        color: AppColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: controller.text.trim().isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.video_library_outlined,
                          color: AppColors.textMuted.withOpacity(0.4),
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Escribe para buscar tus videos',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            color: AppColors.textMuted,
                            fontSize: 13,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  )
                : resultados.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              color: AppColors.textMuted.withOpacity(0.4),
                              size: 48,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No encontramos ese video',
                              style: GoogleFonts.poppins(
                                color: AppColors.textMuted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: resultados.length,
                        itemBuilder: (_, i) {
                          final v = resultados[i];
                          final videoId = v['video_id'] as String? ?? '';
                          final tituloV = v['titulo'] as String? ?? 'Sin título';
                          final canalV = v['canal'] as String? ?? '';
                          final categoriaV = v['categoria'] as String? ?? '';
                          final thumb =
                              'https://img.youtube.com/vi/$videoId/mqdefault.jpg';

                          return Tocable(
                            onTap: () => onElegir(v),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.bgCard,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color:
                                      AppColors.accentCyan.withOpacity(0.18),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      thumb,
                                      width: 88,
                                      height: 58,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 88,
                                        height: 58,
                                        color: AppColors.bgPrimary,
                                        child: const Icon(
                                          Icons.play_circle_outline,
                                          color: AppColors.accentCyan,
                                          size: 28,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tituloV,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                            color: AppColors.textPearl,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            height: 1.4,
                                          ),
                                        ),
                                        if (canalV.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            canalV,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.poppins(
                                              color: AppColors.textMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                        if (categoriaV.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.accentCyan
                                                  .withOpacity(0.10),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              border: Border.all(
                                                color: AppColors.accentCyan
                                                    .withOpacity(0.25),
                                              ),
                                            ),
                                            child: Text(
                                              categoriaV,
                                              style: GoogleFonts.poppins(
                                                color: AppColors.accentCyan,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.play_circle_filled_rounded,
                                    color: AppColors.accentCyan,
                                    size: 28,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
        ),
      ),
    );
  }
}

class ChipWidget extends StatelessWidget {
  final String label;
  final Color color;

  const ChipWidget({
    super.key,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withOpacity(0.35),
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}