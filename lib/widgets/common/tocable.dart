import 'package:flutter/material.dart';

import '../../utils/app_colors.dart';

// ═══════════════════════════════════════════════════════════════════════
// `GestureDetector` QUE TAMBIÉN SE PUEDE USAR CON CONTROL REMOTO Y TECLADO
//
// En un televisor no hay dedo: todo se maneja con las flechas y el botón
// OK del control. Las flechas solo llegan a widgets que pueden recibir el
// FOCO, y `GestureDetector` no puede. Las tarjetas y botones hechos a mano
// de la app eran invisibles para el control remoto: en la TV no había forma
// de entrar a un perfil.
//
// `Tocable` es un `GestureDetector` con foco:
//   · las flechas lo alcanzan, y OK / Enter / Espacio ejecutan `onTap`;
//   · al tener el foco se le pinta un borde, para que se vea dónde se está;
//   · con ratón (Chromebook) el cursor cambia a la manita.
//
// El borde solo aparece al usar flechas o teclado (`onShowFocusHighlight`):
// con el dedo, en el teléfono, se ve exactamente igual que antes.
//
// ⚠️ Usar `GestureDetector` solo para gestos que no son un toque (arrastres,
// mantener presionado para acelerar): esos no tienen equivalente en un
// control remoto y la pantalla debe ofrecerlos por teclado aparte.
// ═══════════════════════════════════════════════════════════════════════
class Tocable extends StatefulWidget {
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final HitTestBehavior? behavior;

  /// Redondeo del borde de foco. Debe parecerse al del hijo.
  final BorderRadius radio;
  final Widget child;

  const Tocable({
    super.key,
    this.onTap,
    this.onLongPress,
    this.behavior,
    this.radio = const BorderRadius.all(Radius.circular(14)),
    required this.child,
  });

  @override
  State<Tocable> createState() => _TocableState();
}

class _TocableState extends State<Tocable> {
  bool _resaltado = false;

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return FocusableActionDetector(
      enabled: onTap != null,
      mouseCursor:
          onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (v) => setState(() => _resaltado = v),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: widget.onLongPress,
        behavior: widget.behavior,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: widget.radio,
            border: _resaltado
                ? Border.all(color: AppColors.accentCyan, width: 3)
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
