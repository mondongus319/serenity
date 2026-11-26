import 'package:flutter/material.dart';

// ═══════════════════════════════════════════════════════════════════════
// EN TABLET, LAS PANTALLAS VAN EN UNA COLUMNA CENTRADA
//
// Todas las pantallas se diseñaron para teléfono. En una tablet de 1280 dp
// los campos y botones se estiraban de borde a borde. En vez de hacer
// adaptables más de 30 pantallas, cada ruta se encierra en una columna de
// [kAnchoMaximo] centrada, como hacen las apps de teléfono en tablet.
//
// Se hace en la TRANSICIÓN de la ruta y no en `MaterialApp.builder` porque
// el feed de videos tiene que quedar fuera: ahí la tablet entera es video.
// `builder` envuelve al Navigator completo y no sabe qué ruta está arriba.
// La ruta sí lo sabe: el feed se abre con [kRutaPantallaCompleta].
//
// ⚠️ Android 16 (targetSdk 36) ignora el bloqueo de orientación en pantallas
// de 600 dp o más. En tablet el feed SÍ gira aunque pida `portraitUp`.
// ═══════════════════════════════════════════════════════════════════════

const double kAnchoMaximo = 600;

/// Nombre de ruta para las pantallas que ocupan el ancho completo.
const String kRutaPantallaCompleta = 'pantalla_completa';

Widget columnaTablet(BuildContext context, Widget pantalla) {
  final mq = MediaQuery.of(context);
  if (mq.size.width <= kAnchoMaximo) return pantalla;
  return ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Center(
      child: SizedBox(
        width: kAnchoMaximo,
        // Las pantallas que se miden con `MediaQuery.size` (el splash, el
        // registro) deben ver el ancho de la columna, no el de la tablet.
        child: MediaQuery(
          data: mq.copyWith(size: Size(kAnchoMaximo, mq.size.height)),
          child: pantalla,
        ),
      ),
    ),
  );
}

/// La transición de siempre, con la pantalla dentro de [columnaTablet].
class TransicionesTablet extends PageTransitionsBuilder {
  const TransicionesTablet();

  static const _normal = PageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      _normal.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        route.settings.name == kRutaPantallaCompleta
            ? child
            : columnaTablet(context, child),
      );
}
