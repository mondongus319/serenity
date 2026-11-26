import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../servicces/premium_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/catalogo_categorias.dart';
import '../common/dialogo_premium.dart';
import '../common/tocable.dart';

/// Recordatorio de Premium, pequeño y en una esquina. Solo lo monta
/// `ParentMainScreen`: el niño nunca llega a esa pantalla.
///
/// ─────────────────────────────────────────────────────────────────────────
/// POR QUÉ ASÍ Y NO UN DIÁLOGO
///
/// Un diálogo que interrumpe al padre mientras configura a su hijo vende
/// menos y molesta más. Esto es una tarjeta que no tapa nada importante, sale
/// cuando el padre ya lleva un rato en la app, se va sola y no vuelve hasta
/// dentro de unos días. Cada vez enseña un beneficio distinto.
///
/// Comprueba el plan UNA vez, justo antes de mostrarse: un listener de
/// Firestore abierto toda la sesión para esto sería gastar lecturas.
/// ─────────────────────────────────────────────────────────────────────────
class RecordatorioPremium extends StatefulWidget {
  final String padreId;

  const RecordatorioPremium({super.key, required this.padreId});

  @override
  State<RecordatorioPremium> createState() => _RecordatorioPremiumState();
}

class _RecordatorioPremiumState extends State<RecordatorioPremium> {
  /// Cuánto lleva el padre en el panel antes de verlo.
  static const Duration _espera = Duration(seconds: 45);

  /// Cuánto se queda si nadie lo toca.
  static const Duration _visible = Duration(seconds: 15);

  /// Cada cuánto puede volver a salir.
  static const Duration _cadaCuanto = Duration(days: 3);

  Timer? _reloj;
  bool _mostrar = false;
  String _beneficio = '';

  String get _llave => 'premium_recordatorio_${widget.padreId}';

  @override
  void initState() {
    super.initState();
    _programar();
  }

  Future<void> _programar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ultimo = prefs.getInt(_llave) ?? 0;
      final desde = DateTime.now().millisecondsSinceEpoch - ultimo;
      if (desde < _cadaCuanto.inMilliseconds) return;
    } catch (_) {
      return; // sin preferencias no se sabe cuándo salió: mejor no insistir
    }
    _reloj = Timer(_espera, _aparecer);
  }

  Future<void> _aparecer() async {
    if (!mounted) return;
    // Con otra pantalla encima (el detalle de un hijo, los planes) saldría
    // debajo, sin que nadie la viera, y gastaría su turno de 3 días.
    if (ModalRoute.of(context)?.isCurrent == false) {
      _reloj = Timer(_espera, _aparecer);
      return;
    }
    if (await PremiumService.esPremium(widget.padreId)) return;
    final prefs = await SharedPreferences.getInstance();
    final ahora = DateTime.now().millisecondsSinceEpoch;
    await prefs.setInt(_llave, ahora);

    // Un beneficio distinto cada vez que sale.
    final beneficios = CatalogoCategorias.beneficiosPremium;
    final vez = prefs.getInt('${_llave}_vez') ?? 0;
    await prefs.setInt('${_llave}_vez', vez + 1);

    if (!mounted) return;
    setState(() {
      _beneficio = beneficios[vez % beneficios.length];
      _mostrar = true;
    });
    _reloj = Timer(_visible, _cerrar);
  }

  void _cerrar() {
    _reloj?.cancel();
    if (mounted) setState(() => _mostrar = false);
  }

  Future<void> _abrirPlanes() async {
    _cerrar();
    await mostrarDialogoPremium(context);
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 12,
      bottom: 12,
      child: AnimatedSlide(
        offset: _mostrar ? Offset.zero : const Offset(1.2, 0),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: _mostrar ? 1 : 0,
          duration: const Duration(milliseconds: 300),
          child: IgnorePointer(
            ignoring: !_mostrar,
            child: _tarjeta(),
          ),
        ),
      ),
    );
  }

  Widget _tarjeta() {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 250,
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(
          color: AppColors.bgCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.accentViolet.withOpacity(0.45)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.workspace_premium_rounded,
                  color: AppColors.accentViolet, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Con Premium',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accentViolet,
                    ),
                  ),
                  Text(
                    _beneficio,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPearl,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Tocable(
                    onTap: _abrirPlanes,
                    child: Text(
                      'Ver Premium →',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentCyan,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _cerrar,
              tooltip: 'Cerrar',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded,
                  size: 18, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
