import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../servicces/firestore_service.dart';
import '../../servicces/videos_nino_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/columna_tablet.dart';
import '../../widgets/parent/videos_preview_body.dart';
import '../child/youtube_auto_play_screen.dart';

/// Los videos que verá **un** niño.
///
/// Antes era una pestaña global con un selector de hijo. Estaba en el lugar
/// equivocado: la lista es de un niño concreto, y un padre con dos hijos con
/// categorías distintas necesita verlas por separado, no elegir en un menú.
/// Ahora se abre desde la pantalla donde se eligen sus categorías, que es
/// donde el padre ya está pensando en ese hijo.
///
/// Usa `VideosNinoService`, el mismo servicio que arma la lista en la app del
/// niño. Ese detalle es el que le da sentido a la pantalla: si cada lado
/// armara su lista por separado, esto sería una aproximación, no una vista
/// previa.
class VideosPreviewScreen extends StatefulWidget {
  final String padreId;
  final String ninoId;
  final String nombreNino;

  const VideosPreviewScreen({
    super.key,
    required this.padreId,
    required this.ninoId,
    required this.nombreNino,
  });

  @override
  State<VideosPreviewScreen> createState() => _VideosPreviewScreenState();
}

class _VideosPreviewScreenState extends State<VideosPreviewScreen> {
  VideosDelNino? _datos;

  /// El video que el niño está viendo, si tiene la app abierta ahora.
  String? _videoActual;
  StreamSubscription? _perfil;

  bool _cargando = true;
  String _estado = 'Cargando videos...';
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
    _escucharVideoActual();
  }

  // ── EN QUÉ VIDEO VA EL NIÑO ──────────────────────────────────────────────
  //
  // El teléfono del niño escribe `video_actual` en su perfil al cambiar de
  // video. Se escucha solo mientras esta pantalla está abierta. Para no
  // mostrar un "viendo ahora" de ayer, se exige que la sesión esté activa y
  // que el último latido (cada minuto) sea reciente.
  void _escucharVideoActual() {
    _perfil = FirestoreService.streamNino(widget.ninoId).listen((doc) {
      final d = doc.data() as Map<String, dynamic>? ?? {};
      final latido = d['ultimo_latido'];
      final reciente = latido is Timestamp &&
          DateTime.now().difference(latido.toDate()) <
              const Duration(minutes: 3);
      final actual = d['sesion_activa'] == true && reciente
          ? d['video_actual']?.toString()
          : null;
      if (mounted && actual != _videoActual) {
        setState(() => _videoActual = actual);
      }
    }, onError: (e) => debugPrint('video actual: $e'));
  }

  @override
  void dispose() {
    // Lo que quede pendiente se manda igual: el SDK de Firestore encola la
    // escritura aunque la pantalla ya no exista.
    if (_guardado != null) _guardar();
    _perfil?.cancel();
    super.dispose();
  }

  /// [forzar]: el botón de recargar se salta la lista guardada del día. Al
  /// abrir la pantalla no hace falta: si nada cambió, la guardada es la buena.
  Future<void> _cargar({bool forzar = false}) async {
    // Primero lo pendiente: si no, la recarga traería la lista de antes del
    // último cambio y lo desharía en pantalla.
    if (_guardado != null) await _guardar();
    if (!mounted) return;

    setState(() {
      _cargando = true;
      _error = null;
      _datos = null;
      _estado = 'Cargando videos...';
    });

    try {
      final datos = await VideosNinoService.obtener(
        ninoId: widget.ninoId,
        padreId: widget.padreId,
        forzar: forzar,
        onProgreso: (m) {
          if (mounted) setState(() => _estado = m);
        },
      );

      if (!mounted) return;
      setState(() {
        _datos = datos;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No pudimos cargar los videos. Revisa tu conexión.';
        _cargando = false;
      });
    }
  }

  // ═══════════════════════════════════════════════════════════════════════
  // LA EDICIÓN DEL PADRE: QUÉ SALE PRIMERO Y QUÉ SE QUITA
  //
  // Cada cambio se pinta al instante y se GUARDA un rato después. No es
  // pereza: el teléfono del niño escucha estos dos campos y rearma su lista
  // con cada cambio, y rearmarla consulta la API de YouTube por cada canal
  // que agregó el padre. Un padre que reordena diez videos seguidos
  // provocaría diez recargas; así provoca una.
  // ═══════════════════════════════════════════════════════════════════════
  static const Duration _esperaGuardado = Duration(milliseconds: 1200);
  Timer? _guardado;

  static String _id(Map<String, dynamic> v) => (v['video_id'] ?? '').toString();

  void _editar(VideosDelNino nuevos) {
    setState(() => _datos = nuevos);
    _guardado?.cancel();
    _guardado = Timer(_esperaGuardado, _guardar);
  }

  Future<void> _guardar() async {
    _guardado?.cancel();
    _guardado = null;
    final d = _datos;
    if (d == null) return;
    try {
      await FirestoreService.guardarEdicionLista(
        ninoId: widget.ninoId,
        fijados: d.fijados,
        ocultos: d.ocultos,
        permitidos: d.permitidos,
      );
    } catch (e) {
      debugPrint('guardarEdicionLista error: $e');
      _avisar('No pudimos guardar tus cambios. Revisa tu conexión.');
    }
  }

  void _fijar(Map<String, dynamic> v) {
    final d = _datos;
    if (d == null) return;
    final id = _id(v);
    HapticFeedback.selectionClick();
    // Arriba del todo: "que salga de primero" es literal. Desde ahí el
    // padre lo puede arrastrar si lo quiere segundo o tercero.
    _editar(d.conEdicion(fijados: [id, ...d.fijados.where((f) => f != id)]));
    // Si el niño está viendo, no "sale de primero" en abstracto: le sale
    // justo después del video en el que va (`fusionarEnCurso`).
    _avisar(_videoActual != null
        ? 'Le saldrá justo después del video que está viendo'
        : 'Saldrá de primero');
  }

  void _restablecerOrden() {
    final d = _datos;
    if (d == null || d.fijados.isEmpty) return;
    final antes = d.fijados;
    HapticFeedback.selectionClick();
    _editar(d.conEdicion(fijados: const []));
    _avisar(
      'La lista volvió al orden automático',
      accion: SnackBarAction(
        label: 'Deshacer',
        textColor: AppColors.accentCyan,
        onPressed: () {
          final ahora = _datos;
          if (ahora == null || !mounted) return;
          _editar(ahora.conEdicion(fijados: antes));
        },
      ),
    );
  }

  void _reordenarFijados(List<String> nuevos) {
    final d = _datos;
    if (d == null) return;
    _editar(d.conEdicion(fijados: nuevos));
  }

  void _quitar(Map<String, dynamic> v) {
    final d = _datos;
    if (d == null) return;
    final id = _id(v);
    final eraFijadoEn = d.fijados.indexOf(id);
    HapticFeedback.mediumImpact();
    _editar(d.conEdicion(
      ocultos: {...d.ocultos, id},
      fijados: d.fijados.where((f) => f != id).toList(),
    ));
    _avisar(
      'Video quitado',
      accion: SnackBarAction(
        label: 'Deshacer',
        textColor: AppColors.accentCyan,
        // Deshace SOLO esto, sobre el estado de ese momento: si el padre
        // hizo otros cambios mientras tanto, no se pierden.
        onPressed: () {
          final ahora = _datos;
          if (ahora == null || !mounted) return;
          final fijados = [...ahora.fijados];
          if (eraFijadoEn >= 0) {
            fijados.insert(eraFijadoEn.clamp(0, fijados.length), id);
          }
          _editar(ahora.conEdicion(
            ocultos: {...ahora.ocultos}..remove(id),
            fijados: fijados,
          ));
        },
      ),
    );
  }

  void _restaurar(Map<String, dynamic> v) {
    final d = _datos;
    if (d == null) return;
    HapticFeedback.selectionClick();
    _editar(d.conEdicion(ocultos: {...d.ocultos}..remove(_id(v))));
    _avisar('Video devuelto a la lista');
  }

  void _permitir(Map<String, dynamic> v) {
    final d = _datos;
    if (d == null) return;
    final id = _id(v);
    HapticFeedback.selectionClick();
    _editar(d.conEdicion(permitidos: {...d.permitidos, id}));
    _avisar(
      'Video devuelto a la lista',
      accion: SnackBarAction(
        label: 'Deshacer',
        textColor: AppColors.accentCyan,
        onPressed: () {
          final ahora = _datos;
          if (ahora == null || !mounted) return;
          _editar(ahora.conEdicion(permitidos: {...ahora.permitidos}..remove(id)));
        },
      ),
    );
  }

  void _avisar(String texto, {SnackBarAction? accion}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.bgCard,
          duration: Duration(seconds: accion == null ? 2 : 4),
          action: accion,
          content: Text(
            texto,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPearl,
            ),
          ),
        ),
      );
  }

  /// Abre el mismo feed vertical que ve el niño, con SU lista y en SU orden,
  /// empezando por el video tocado: deslizar enseña lo que le saldrá después.
  void _abrirVideo(Map<String, dynamic> video) {
    final videoId = (video['video_id'] ?? '').toString();
    final d = _datos;
    if (videoId.isEmpty || d == null) return;

    var lista = VideosNinoService.ordenDeReproduccion(d);
    var i = lista.indexWhere((v) => _id(v) == videoId);
    // Un quitado o filtrado no está en la lista del niño: se ve de primero
    // y después sigue la lista, sin meterlo en ella.
    if (i < 0) {
      lista = [video, ...lista];
      i = 0;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: kRutaPantallaCompleta),
        builder: (_) => YoutubeAutoPlayScreen(
          videos: lista,
          nombreNino: widget.nombreNino,
          ninoId: widget.ninoId,
          esPadre: true,
          indiceInicial: i,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return VideosPreviewBody(
      nombreNino: widget.nombreNino,
      datos: _datos,
      cargando: _cargando,
      estado: _estado,
      error: _error,
      onVolver: () => Navigator.pop(context),
      onAbrirVideo: _abrirVideo,
      onRecargar: () => _cargar(forzar: true),
      onFijar: _fijar,
      onRestablecerOrden: _restablecerOrden,
      onReordenarFijados: _reordenarFijados,
      onQuitar: _quitar,
      onRestaurar: _restaurar,
      onPermitir: _permitir,
      videoActual: _videoActual,
    );
  }
}
