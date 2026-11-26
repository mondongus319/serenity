import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../servicces/videos_nino_service.dart';
import '../../utils/app_colors.dart';
import '../common/serenity_header.dart';
import '../common/tocable.dart';

/// Vista previa: lo que el padre verá que verá su hijo.
///
/// ─────────────────────────────────────────────────────────────────────────
/// NUNCA `...lista.map(...)` DENTRO DE LA LISTA
///
/// La primera versión agrupaba los videos por origen y dibujaba cada grupo
/// con `...grupo.videos.map(...)`. Eso **anulaba la pereza del ListView**:
/// con 800 videos construía 800 tarjetas de una sola vez y disparaba 800
/// descargas de miniatura al mismo tiempo. La pantalla se arrastraba.
///
/// Después se paginó de a 15. Ya no hace falta: la lista es un
/// `SliverReorderableList`/`SliverList` con builder, que solo construye las
/// tarjetas que están en pantalla, y las miniaturas se decodifican al tamaño
/// de la tarjeta (`cacheWidth`). La paginación se quitó porque impedía
/// arrastrar un video de una página a otra.
///
/// ─────────────────────────────────────────────────────────────────────────
/// EL PADRE ORGANIZA LA LISTA, COMO LA FILA DE SPOTIFY
///
/// · Mantener presionado (o tomar el ≡) y arrastrar → el video va donde el
///   padre lo suelte.
/// · Deslizar a la derecha → sale de primero.
/// · Deslizar a la izquierda → se quita, con "Deshacer". Los quitados viven
///   en su propia pestaña y se pueden devolver.
///
/// ── CÓMO SE GUARDA UN ARRASTRE ───────────────────────────────────────
///
/// El orden se rebaraja cada día con la semilla, así que no basta con
/// recordar "el video X va en el puesto 40": mañana el puesto 40 sería otro
/// video. Lo que se guarda es el TRAMO de arriba tal como lo dejó el padre
/// (`videos_fijados`), desde el primero hasta donde soltó el último video.
/// Ese tramo se queda fijo; lo que hay debajo sigue en orden automático.
/// Lo que el padre acomodó a mano se respeta siempre, y lo nuevo que llega
/// al catálogo cae en la parte automática.
///
/// Esta pantalla no guarda nada: avisa a `VideosPreviewScreen`, que es la
/// dueña de la edición y de cuándo se escribe en Firestore.
/// ─────────────────────────────────────────────────────────────────────────
class VideosPreviewBody extends StatefulWidget {
  final String nombreNino;
  final VideosDelNino? datos;
  final bool cargando;
  final String estado;
  final String? error;

  final VoidCallback onVolver;
  final void Function(Map<String, dynamic> video) onAbrirVideo;
  final VoidCallback onRecargar;

  final void Function(Map<String, dynamic> video) onFijar;
  final VoidCallback onRestablecerOrden;
  final void Function(List<String> fijados) onReordenarFijados;
  final void Function(Map<String, dynamic> video) onQuitar;
  final void Function(Map<String, dynamic> video) onRestaurar;

  /// Deja pasar un video que atrapó el filtro de palabras.
  final void Function(Map<String, dynamic> video) onPermitir;

  /// El video que el niño está viendo ahora mismo, o `null` si no tiene la
  /// app abierta.
  final String? videoActual;

  const VideosPreviewBody({
    super.key,
    required this.nombreNino,
    required this.datos,
    required this.cargando,
    required this.estado,
    required this.error,
    required this.onVolver,
    required this.onAbrirVideo,
    required this.onRecargar,
    required this.onFijar,
    required this.onRestablecerOrden,
    required this.onReordenarFijados,
    required this.onQuitar,
    required this.onRestaurar,
    required this.onPermitir,
    this.videoActual,
  });

  @override
  State<VideosPreviewBody> createState() => _VideosPreviewBodyState();
}

/// De dónde salió cada video. Reemplaza a los grupos de la versión anterior:
/// la misma información, pero como filtro en vez de como secciones enormes.
enum _Origen { todos, catalogo, canales, youtubers, quitados, filtrados }

String _idDe(Map<String, dynamic> v) => (v['video_id'] ?? '').toString();

class _VideosPreviewBodyState extends State<VideosPreviewBody> {
  _Origen _filtro = _Origen.todos;

  final ScrollController _scroll = ScrollController();

  /// Lo que el padre escribió en el buscador, ya normalizado (sin tildes).
  final TextEditingController _buscador = TextEditingController();
  String _busqueda = '';

  @override
  void didUpdateWidget(VideosPreviewBody old) {
    super.didUpdateWidget(old);
    // Al cambiar de hijo o al recargar, volver a la página 1. Si no, el padre
    // podría quedar en la página 30 de una lista que ahora tiene 4 videos.
    //
    // Se compara la LISTA y no el objeto: cada edición del padre crea un
    // `VideosDelNino` nuevo con las mismas listas, y quitar un video en la
    // página 3 no debe mandarlo de vuelta a la página 1.
    if (!identical(old.datos?.catalogo, widget.datos?.catalogo)) {
      _filtro = _Origen.todos;
    }
    // Se devolvió el último quitado: su pestaña desaparece.
    if (_filtro == _Origen.filtrados &&
        (widget.datos?.filtrados.isEmpty ?? true)) {
      _filtro = _Origen.todos;
    }
    if (_filtro == _Origen.quitados &&
        (widget.datos?.quitados.isEmpty ?? true)) {
      _filtro = _Origen.todos;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _buscador.dispose();
    super.dispose();
  }

  // El orden se calcula UNA vez por lista, no en cada `build`.
  //
  // `_filtrados` corre en cada repintado —y esta pantalla repinta al cambiar
  // de página y de pestaña—. Barajar 700 videos cada vez se nota en un
  // teléfono modesto, y además es trabajo tirado: para los mismos datos el
  // resultado es siempre idéntico, que es justo la gracia de la semilla.
  VideosDelNino? _datosDelOrden;
  List<Map<String, dynamic>>? _ordenCacheado;

  List<Map<String, dynamic>> _ordenDe(VideosDelNino d) {
    if (!identical(_datosDelOrden, d) || _ordenCacheado == null) {
      _datosDelOrden = d;
      _ordenCacheado = VideosNinoService.ordenDeReproduccion(d);
    }
    return _ordenCacheado!;
  }

  List<Map<String, dynamic>> _filtrados(VideosDelNino d) {
    // ── TODAS LAS PESTAÑAS SALEN DEL MISMO ORDEN ──────────────────────
    //
    // Los filtros por origen devolvían las listas tal como llegaban de
    // Firestore. En el catálogo eso significa categoría por categoría:
    // primero los 600 de música y después los 40 de deportes, que no es el
    // orden en que su hijo se los va a encontrar.
    //
    // Filtrando sobre la lista ya ordenada, cada pestaña enseña los videos
    // de ese origen **en el turno real** en que van a sonar. Ninguna
    // pestaña puede contradecir a otra.
    final orden = _ordenDe(d);

    switch (_filtro) {
      case _Origen.catalogo:
        return orden.where((v) => v['origen'] == 'catalogo').toList();
      case _Origen.canales:
        return orden.where((v) => v['origen'] == 'canal_padre').toList();
      case _Origen.youtubers:
        return orden.where((v) => v['origen'] == 'youtuber').toList();
      case _Origen.quitados:
        return d.quitados;
      case _Origen.filtrados:
        return d.filtrados;
      case _Origen.todos:
        // ── POR QUÉ NO ES `d.todos` ──────────────────────────────────
        //
        // `d.todos` pega las tres listas una detrás de otra: primero los
        // 677 del catálogo, después los canales del padre, y al final los
        // youtubers. El niño NO los ve así: su reproductor los intercala
        // con `mezclarConPrioridad`, dando 25% a los canales del padre,
        // 50% al catálogo y 25% a los youtubers.
        //
        // Con la lista pegada, el padre abría la vista previa, leía las
        // primeras pantallas —todas del catálogo— y concluía, con razón,
        // que no era lo mismo que veía su hijo. La vista previa mentía
        // sobre lo único que importa: qué se va a encontrar primero.
        //
        // Ahora es el orden EXACTO, no una aproximación.
        //
        // Antes esta pantalla intercalaba las listas tal como llegaban de
        // Firestore, sin revolverlas. Dos consecuencias:
        //
        //   · El catálogo se consulta categoría por categoría, así que el
        //     padre veía primero toda la música y después todo el deporte.
        //     Su hijo no lo ve así.
        //   · El niño sí revolvía, y sin semilla, de modo que el orden era
        //     distinto en cada sesión y no había forma de reproducirlo.
        //
        // `ordenDeReproduccion` calcula el orden a partir del id del niño y
        // la fecha, así que este teléfono y el del niño llegan al mismo
        // resultado sin hablarse. Lo que se ve aquí es lo que él tiene hoy.
        return orden;
    }
  }

  /// Título o canal, sin importar tildes ni mayúsculas.
  List<Map<String, dynamic>> _coinciden(List<Map<String, dynamic>> lista) =>
      lista.where((v) {
        final texto = VideosNinoService.normalizar(
            '${v['titulo'] ?? ''} ${v['canal'] ?? ''}');
        return texto.contains(_busqueda);
      }).toList();

  void _buscar(String texto) {
    setState(() => _busqueda = VideosNinoService.normalizar(texto));
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _cambiarFiltro(_Origen o) {
    setState(() => _filtro = o);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    // Scaffold es lo que aporta el `Material` que Flutter necesita para
    // pintar texto. Cuando esto era una pestaña lo heredaba del Scaffold
    // de la pantalla principal del padre; al pasar a ser una pantalla
    // propia se quedó sin él, y Flutter marcaba cada Text con el subrayado
    // amarillo de depuración.
    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.bgPrimary,
              AppColors.bgCard.withOpacity(AppColors.modoOscuro ? 0.35 : 0.65),
              AppColors.bgPrimary,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 16),
              SerenityHeader(
                izquierda: _BotonCircular(
                  icono: Icons.arrow_back_ios_new_rounded,
                  onTap: widget.onVolver,
                ),
                derecha: _BotonRecargar(
                  onTap: widget.cargando ? null : widget.onRecargar,
                  cargando: widget.cargando,
                ),
              ),
              const SizedBox(height: 18),
              _Titulo(datos: widget.datos, nombreNino: widget.nombreNino),
              const SizedBox(height: 14),

              Expanded(child: _contenido()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _contenido() {
    if (widget.cargando) return _Cargando(estado: widget.estado);

    if (widget.error != null) {
      return _Mensaje(
        icono: Icons.error_outline_rounded,
        texto: widget.error!,
      );
    }

    final d = widget.datos;
    if (d == null) return const SizedBox.shrink();

    if (d.categorias.isEmpty) {
      return const _Mensaje(
        icono: Icons.category_outlined,
        texto: 'Este perfil todavía no tiene categorías configuradas.\n\n'
            'Elige sus categorías desde el perfil del niño y aquí aparecerán '
            'los videos.',
      );
    }

    // Si el padre quitó TODOS, no es que no haya videos: tiene que poder
    // llegar a la pestaña de quitados para devolverlos.
    if (d.vacio && d.quitados.isEmpty && d.filtrados.isEmpty) {
      return const _Mensaje(
        icono: Icons.video_library_outlined,
        texto: 'Aún no hay videos para estas categorías y esta edad.\n\n'
            'El catálogo se actualiza todos los días por la mañana.',
      );
    }

    final orden = _ordenDe(d);
    final enTodos = _filtro == _Origen.todos;
    final enQuitados = _filtro == _Origen.quitados;
    final enFiltrados = _filtro == _Origen.filtrados;

    // Lo que está viendo el niño, si está en esta lista.
    final viendo = widget.videoActual == null
        ? null
        : orden.where((v) => _idDe(v) == widget.videoActual).firstOrNull;

    // Los acomodados por el padre ya vienen arriba del todo en `orden`
    // (`aplicarEdicionDelPadre`): son el tramo inicial.
    final fijadosSet = d.fijados.toSet();
    final acomodados =
        orden.takeWhile((v) => fijadosSet.contains(_idDe(v))).length;

    // ── EL BUSCADOR ───────────────────────────────────────────────────
    //
    // Filtra la pestaña en la que esté el padre. Con texto escrito, "Todos"
    // deja de ser la lista que se arrastra: reordenar una lista filtrada
    // movería los videos a otro sitio del que el padre ve (los índices son
    // de la lista corta, no de la entera). Deslizar para quitar o poner de
    // primero sí sigue funcionando.
    final buscando = _busqueda.isNotEmpty;
    final reordenable = enTodos && !buscando;
    final base = enTodos ? orden : _filtrados(d);
    final lista = buscando ? _coinciden(base) : base;

    return Column(
      children: [
        _FiltroOrigen(
          orden: orden,
          quitados: d.quitados.length,
          filtrados: d.filtrados.length,
          activo: _filtro,
          onCambiar: _cambiarFiltro,
        ),

        // Que el padre VEA la prioridad que tienen sus canales. Es una
        // función de pago: si no se nota, siente que pagó por nada.
        if (d.canalesPadre.isNotEmpty && !enQuitados && !enFiltrados) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.bolt_rounded,
                    size: 13, color: AppColors.accentViolet),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Tus canales salen 1 de cada 4 videos',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accentViolet,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 10),
        _Buscador(controller: _buscador, onCambiar: _buscar),
        const SizedBox(height: 10),

        Expanded(
          child: lista.isEmpty
              ? _Mensaje(
                  icono: enQuitados || enFiltrados
                      ? Icons.check_circle_outline_rounded
                      : Icons.filter_alt_off_outlined,
                  texto: buscando
                      ? 'Ningún video coincide con "${_buscador.text.trim()}".'
                      : enQuitados
                      ? 'No has quitado ningún video.'
                      : enFiltrados
                          ? 'Tus palabras no sacaron ningún video.'
                          : 'No hay videos de este origen.',
                )
              : CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    if (reordenable && viendo != null)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        sliver: SliverToBoxAdapter(
                          child: _Viendo(
                            titulo: (viendo['titulo'] ?? '').toString(),
                            nombreNino: widget.nombreNino,
                          ),
                        ),
                      ),
                    if (enFiltrados)
                      const SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                        sliver: SliverToBoxAdapter(child: _PistaFiltrados()),
                      ),
                    if (reordenable)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        sliver: SliverToBoxAdapter(
                          child: acomodados == 0
                              ? const _Pista()
                              : _BarraOrden(
                                  acomodados: acomodados,
                                  onRestablecer: widget.onRestablecerOrden,
                                ),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      sliver: reordenable
                          ? _listaOrdenable(orden, acomodados)
                          : SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (_, i) => _fila(lista[i],
                                    fijado: fijadosSet.contains(
                                        _idDe(lista[i])),
                                    enQuitados: enQuitados,
                                    enFiltrados: enFiltrados),
                                childCount: lista.length,
                              ),
                            ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// "Todos": la lista entera, y cualquier video se arrastra a cualquier
  /// sitio. Ver "CÓMO SE GUARDA UN ARRASTRE" arriba.
  Widget _listaOrdenable(List<Map<String, dynamic>> orden, int acomodados) {
    return SliverReorderableList(
      itemCount: orden.length,
      proxyDecorator: _alLevantar,
      onReorderStart: (_) => HapticFeedback.lightImpact(),
      onReorder: (viejo, nuevo) {
        // Convención de Flutter: al bajar un elemento, `nuevo` cuenta la
        // posición que él mismo deja libre.
        if (nuevo > viejo) nuevo -= 1;
        if (nuevo == viejo) return;
        final ids = orden.map(_idDe).toList();
        ids.insert(nuevo, ids.removeAt(viejo));
        HapticFeedback.selectionClick();
        // El tramo fijo llega hasta donde cayó el video: todo lo que queda
        // por encima de él es parte de lo que el padre acomodó.
        widget.onReordenarFijados(ids.sublist(0, max(acomodados, nuevo + 1)));
      },
      itemBuilder: (_, i) => _fila(
        orden[i],
        fijado: i < acomodados,
        indiceArrastre: i,
      ),
    );
  }

  /// Una fila: deslizable para quitar o subir, y arrastrable si viene
  /// [indiceArrastre]. La llave va en la raíz: la necesitan tanto
  /// `Dismissible` como la lista ordenable.
  Widget _fila(
    Map<String, dynamic> v, {
    required bool fijado,
    bool enQuitados = false,
    bool enFiltrados = false,
    int? indiceArrastre,
  }) {
    if (enFiltrados) {
      final palabra = widget.datos?.palabraQueLoFiltra(v) ?? '';
      return _TarjetaVideo(
        key: ValueKey('fl_${_idDe(v)}'),
        video: v,
        apagada: true,
        nota: 'Filtrado por "$palabra"',
        colorNota: _kRojoQuitar,
        onTap: () => widget.onAbrirVideo(v),
        onRestaurar: () => widget.onPermitir(v),
      );
    }
    if (enQuitados) {
      return _TarjetaVideo(
        key: ValueKey('q_${_idDe(v)}'),
        video: v,
        apagada: true,
        onTap: () => widget.onAbrirVideo(v),
        onRestaurar: () => widget.onRestaurar(v),
      );
    }

    final tarjeta = _TarjetaVideo(
      video: v,
      fijado: fijado,
      nota: _idDe(v) == widget.videoActual ? '▶ Viendo ahora' : null,
      asa: indiceArrastre == null
          ? null
          : ReorderableDragStartListener(
              index: indiceArrastre,
              child: const _Asa(),
            ),
      onTap: () => widget.onAbrirVideo(v),
    );

    return _Deslizable(
      key: ValueKey('v_${_idDe(v)}'),
      onQuitar: () => widget.onQuitar(v),
      onFijar: () => widget.onFijar(v),
      child: indiceArrastre == null
          ? tarjeta
          // Mantener presionada la tarjeta en cualquier punto también la
          // levanta, como en Spotify. El ≡ es para quien prefiere no esperar.
          : ReorderableDelayedDragStartListener(
              index: indiceArrastre,
              child: tarjeta,
            ),
    );
  }

  /// La tarjeta que se arrastra "se levanta": un poco más grande y con
  /// sombra, para que el dedo sienta que la tiene agarrada.
  Widget _alLevantar(Widget hijo, int _, Animation<double> anim) {
    return AnimatedBuilder(
      animation: anim,
      builder: (_, c) {
        final t = Curves.easeOut.transform(anim.value);
        return Transform.scale(
          scale: 1 + 0.03 * t,
          child: Material(
            color: Colors.transparent,
            elevation: 10 * t,
            shadowColor: Colors.black54,
            borderRadius: BorderRadius.circular(14),
            child: c,
          ),
        );
      },
      child: hijo,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FILTRO POR ORIGEN — sustituye a las secciones agrupadas
//
// Los números salen de `orden`, no de las listas de origen: esas siguen
// trayendo los videos que el padre quitó.
// ─────────────────────────────────────────────────────────────────────────────
/// El campo de búsqueda de la vista previa.
class _Buscador extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onCambiar;

  const _Buscador({required this.controller, required this.onCambiar});

  @override
  State<_Buscador> createState() => _BuscadorState();
}

class _BuscadorState extends State<_Buscador> {
  void _limpiar() {
    widget.controller.clear();
    widget.onCambiar('');
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, valor, _) => TextField(
          controller: widget.controller,
          onChanged: widget.onCambiar,
          textInputAction: TextInputAction.search,
          style: GoogleFonts.poppins(fontSize: 13.5, color: AppColors.textPearl),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Buscar por título o canal',
            hintStyle:
                GoogleFonts.poppins(fontSize: 13.5, color: AppColors.textMuted),
            prefixIcon: const Icon(Icons.search_rounded,
                size: 20, color: AppColors.accentCyan),
            suffixIcon: valor.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close_rounded,
                        size: 18, color: AppColors.textMuted),
                    tooltip: 'Borrar búsqueda',
                    onPressed: _limpiar,
                  ),
            filled: true,
            fillColor: AppColors.bgField,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }
}

class _FiltroOrigen extends StatelessWidget {
  final List<Map<String, dynamic>> orden;
  final int quitados;
  final int filtrados;
  final _Origen activo;
  final void Function(_Origen) onCambiar;

  const _FiltroOrigen({
    required this.orden,
    required this.quitados,
    required this.filtrados,
    required this.activo,
    required this.onCambiar,
  });

  @override
  Widget build(BuildContext context) {
    int cuantos(String origen) =>
        orden.where((v) => v['origen'] == origen).length;
    final canales = cuantos('canal_padre');
    final youtubers = cuantos('youtuber');

    final opciones = <List<dynamic>>[
      [_Origen.todos, 'Todos', orden.length, AppColors.textPearl],
      [_Origen.catalogo, 'Catálogo', cuantos('catalogo'), AppColors.accentCyan],
      if (canales > 0)
        [_Origen.canales, 'Tus canales', canales, AppColors.accentViolet],
      if (youtubers > 0)
        [_Origen.youtubers, 'Youtubers', youtubers, const Color(0xFFFF9800)],
      if (quitados > 0)
        [_Origen.quitados, 'Quitados', quitados, _kRojoQuitar],
      if (filtrados > 0)
        [_Origen.filtrados, 'Filtrados', filtrados, _kRojoQuitar],
    ];

    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: opciones.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final origen = opciones[i][0] as _Origen;
          final etiqueta = opciones[i][1] as String;
          final cuenta = opciones[i][2] as int;
          final color = opciones[i][3] as Color;
          final sel = origen == activo;

          return Tocable(
            onTap: () => onCambiar(origen),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sel ? color.withOpacity(0.16) : AppColors.bgCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: sel
                      ? color.withOpacity(0.6)
                      : Colors.white.withOpacity(0.07),
                  width: sel ? 1.4 : 1,
                ),
              ),
              child: Text(
                '$etiqueta · $cuenta',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  color: sel ? color : AppColors.textMuted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

const Color _kRojoQuitar = Color(0xFFE57373);

/// Deslizar a la izquierda para quitar, a la derecha para subirlo de
/// primero.
///
/// Subirlo NO descarta la fila: `confirmDismiss` devuelve `false`, la
/// tarjeta vuelve a su sitio con su animación y la lista la sube arriba.
class _Deslizable extends StatelessWidget {
  final VoidCallback onQuitar;
  final VoidCallback onFijar;
  final Widget child;

  const _Deslizable({
    super.key,
    required this.onQuitar,
    required this.onFijar,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: key!,
      confirmDismiss: (direccion) async {
        if (direccion == DismissDirection.startToEnd) {
          onFijar();
          return false;
        }
        return true;
      },
      onDismissed: (_) => onQuitar(),
      background: const _FondoDeslizar(
        alineacion: Alignment.centerLeft,
        color: AppColors.accentViolet,
        icono: Icons.vertical_align_top_rounded,
        texto: 'De primero',
      ),
      secondaryBackground: const _FondoDeslizar(
        alineacion: Alignment.centerRight,
        color: _kRojoQuitar,
        icono: Icons.delete_outline_rounded,
        texto: 'Quitar',
      ),
      child: child,
    );
  }
}

class _FondoDeslizar extends StatelessWidget {
  final Alignment alineacion;
  final Color color;
  final IconData icono;
  final String texto;

  const _FondoDeslizar({
    required this.alineacion,
    required this.color,
    required this.icono,
    required this.texto,
  });

  @override
  Widget build(BuildContext context) {
    final aLaIzquierda = alineacion == Alignment.centerLeft;
    final etiqueta = Text(
      texto,
      style: GoogleFonts.poppins(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 22),
      alignment: alineacion,
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: aLaIzquierda
            ? [Icon(icono, color: color, size: 22), const SizedBox(width: 6), etiqueta]
            : [etiqueta, const SizedBox(width: 6), Icon(icono, color: color, size: 22)],
      ),
    );
  }
}

/// Cuántos videos acomodó el padre, y la salida de vuelta al orden
/// automático. Sin ella, quien arrastró un video hasta el puesto 300 se
/// quedaría con 300 videos fijos para siempre.
class _BarraOrden extends StatelessWidget {
  final int acomodados;
  final VoidCallback onRestablecer;

  const _BarraOrden({required this.acomodados, required this.onRestablecer});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.push_pin_rounded,
            size: 15, color: AppColors.accentViolet),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            acomodados == 1
                ? '1 video acomodado por ti'
                : '$acomodados videos acomodados por ti',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPearl,
            ),
          ),
        ),
        TextButton(
          onPressed: onRestablecer,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accentCyan,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            'Orden automático',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// Cómo se edita la lista, mientras el padre no haya fijado nada. Sin esto
/// los dos gestos serían invisibles.
class _Pista extends StatelessWidget {
  const _Pista();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentViolet.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accentViolet.withOpacity(0.22)),
      ),
      child: Row(
        children: [
          const Icon(Icons.tips_and_updates_outlined,
              size: 18, color: AppColors.accentViolet),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Mantén presionado un video y arrástralo para ordenar. '
              'Desliza → para ponerlo de primero, ← para quitarlo.',
              style: GoogleFonts.poppins(
                fontSize: 11,
                height: 1.45,
                color: AppColors.textPearl,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Ahora está viendo…": el video en el que va el niño, y cómo mandarle uno
/// justo después.
class _Viendo extends StatelessWidget {
  final String titulo;
  final String nombreNino;

  const _Viendo({required this.titulo, required this.nombreNino});

  @override
  Widget build(BuildContext context) {
    const verde = Color(0xFF4ADE80);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: verde.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: verde.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.play_circle_fill_rounded, size: 20, color: verde),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$nombreNino está viendo ahora',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: verde,
                  ),
                ),
                Text(
                  titulo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    color: AppColors.textPearl,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Desliza → un video para que le salga justo después.',
                  style: GoogleFonts.poppins(
                    fontSize: 10,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Qué es la pestaña de filtrados y qué hace el botón.
class _PistaFiltrados extends StatelessWidget {
  const _PistaFiltrados();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Estos videos los sacaron tus palabras bloqueadas. Toca ↺ en los que '
      'sí quieras que vea.',
      style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
    );
  }
}

class _Asa extends StatelessWidget {
  const _Asa();

  @override
  Widget build(BuildContext context) => Padding(
        // Área de toque generosa: es lo que se agarra con el pulgar.
        padding: const EdgeInsets.fromLTRB(10, 12, 4, 12),
        child: Icon(Icons.drag_handle_rounded,
            size: 24, color: AppColors.textMuted),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
class _Titulo extends StatelessWidget {
  final VideosDelNino? datos;
  final String nombreNino;
  const _Titulo({required this.datos, required this.nombreNino});

  @override
  Widget build(BuildContext context) {
    final d = datos;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Text(
            'Videos de $nombreNino',
            style: GoogleFonts.poppins(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppColors.textPearl,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            d == null || d.vacio
                ? 'Esto es exactamente lo que va a ver'
                : '${d.total} videos · edad ${d.rangoEdad} años',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 3,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.accentViolet, AppColors.accentCyan],
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────────────────────
class _TarjetaVideo extends StatelessWidget {
  final Map<String, dynamic> video;
  final VoidCallback onTap;

  /// Lo acomodó el padre: borde violeta.
  final bool fijado;

  /// Solo en la pestaña de quitados: devolverlo a la lista.
  final VoidCallback? onRestaurar;

  /// El asa de arrastre (≡), a la derecha. Solo en "Todos".
  final Widget? asa;

  /// Un video quitado se ve atenuado.
  final bool apagada;

  /// Una línea bajo el título: "▶ Viendo ahora", "Filtrado por …".
  final String? nota;
  final Color colorNota;

  const _TarjetaVideo({
    super.key,
    required this.video,
    required this.onTap,
    this.fijado = false,
    this.onRestaurar,
    this.asa,
    this.apagada = false,
    this.nota,
    this.colorNota = const Color(0xFF4ADE80),
  });

  String _duracion(int segundos) {
    if (segundos <= 0) return '';
    final m = segundos ~/ 60;
    final s = segundos % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Etiqueta de origen. Antes esta información la daban las secciones; con
  /// la lista paginada va en cada tarjeta, para no perderla.
  String _etiquetaOrigen() {
    switch ((video['origen'] ?? '').toString()) {
      case 'youtuber':
        return 'Youtuber';
      case 'canal_padre':
        return 'Tu canal';
      default:
        return 'Catálogo';
    }
  }

  Color _colorOrigen() {
    switch ((video['origen'] ?? '').toString()) {
      case 'youtuber':
        return const Color(0xFFFF9800);
      case 'canal_padre':
        return AppColors.accentViolet;
      default:
        return AppColors.accentCyan;
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = (video['titulo'] ?? '').toString();
    final canal = (video['canal'] ?? '').toString();
    final thumb = (video['thumbnail'] ?? '').toString();
    final dur = _duracion((video['duracion_segundos'] as num?)?.toInt() ?? 0);
    final etiqueta = _etiquetaOrigen();
    final color = _colorOrigen();

    return Tocable(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: apagada ? 0.6 : 1,
        child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.bgCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: fijado
                ? AppColors.accentViolet.withOpacity(0.45)
                : Colors.white.withOpacity(0.06),
            width: fijado ? 1.3 : 1,
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 108,
                height: 61,
                child: thumb.isEmpty
                    ? Container(
                        color: AppColors.bgField,
                        child: Icon(Icons.play_circle_outline_rounded,
                            color: AppColors.textMuted, size: 24),
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.network(
                            thumb,
                            fit: BoxFit.cover,
                            // Decodificada al tamaño de la tarjeta (108 px
                            // × densidad), no a 480×360: con la lista
                            // entera desplazable, la memoria se nota.
                            cacheWidth: 216,
                            // Una miniatura caída no puede romper la fila
                            // entera.
                            errorBuilder: (_, __, ___) => Container(
                              color: AppColors.bgField,
                              child: Icon(Icons.broken_image_outlined,
                                  color: AppColors.textMuted, size: 22),
                            ),
                          ),
                          // El ▶ que antes iba a la derecha: ese sitio ahora
                          // es del 📌, y tocar la tarjeta sigue abriendo el
                          // video.
                          const Center(
                            child: Icon(Icons.play_circle_fill_rounded,
                                color: Colors.white70, size: 22),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    titulo.isEmpty ? 'Sin título' : titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                      color: AppColors.textPearl,
                    ),
                  ),
                  if (nota != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      nota!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: colorNota,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          etiqueta,
                          style: GoogleFonts.poppins(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          canal.isEmpty ? '—' : canal,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 10.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      if (dur.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          dur,
                          style: GoogleFonts.poppins(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentCyan,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 2),
            if (onRestaurar != null)
              IconButton(
                tooltip: 'Devolver a la lista',
                onPressed: onRestaurar,
                icon: const Icon(Icons.settings_backup_restore_rounded,
                    color: AppColors.accentCyan, size: 24),
              )
            else
              ?asa,
          ],
        ),
      ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
class _BotonCircular extends StatelessWidget {
  final IconData icono;
  final VoidCallback onTap;
  const _BotonCircular({required this.icono, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.bgCard,
          border: Border.all(
            color: AppColors.accentCyan.withOpacity(0.4),
            width: 1.3,
          ),
        ),
        child: Icon(icono, color: AppColors.accentCyan, size: 18),
      ),
    );
  }
}

class _BotonRecargar extends StatelessWidget {
  final VoidCallback? onTap;
  final bool cargando;
  const _BotonRecargar({required this.onTap, required this.cargando});

  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.bgCard,
          border: Border.all(
            color: AppColors.accentCyan.withOpacity(0.4),
            width: 1.3,
          ),
        ),
        child: cargando
            ? const Padding(
                padding: EdgeInsets.all(13),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accentCyan,
                ),
              )
            : const Icon(Icons.refresh_rounded,
                color: AppColors.accentCyan, size: 20),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
class _Cargando extends StatelessWidget {
  final String estado;
  const _Cargando({required this.estado});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                color: AppColors.accentCyan,
                strokeWidth: 2.5,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              estado,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
class _Mensaje extends StatelessWidget {
  final IconData icono;
  final String texto;
  const _Mensaje({required this.icono, required this.texto});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 46, color: AppColors.textMuted),
              const SizedBox(height: 16),
              Text(
                texto,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  height: 1.6,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      );
}
