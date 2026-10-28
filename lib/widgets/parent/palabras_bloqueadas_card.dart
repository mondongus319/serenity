import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../servicces/firestore_service.dart';
import '../../servicces/videos_nino_service.dart';
import '../../utils/app_colors.dart';

/// Las palabras que el padre no quiere en los títulos de los videos de UN
/// hijo. Es por niño, como los youtubers: a uno se le puede bloquear
/// "guerra" y al otro "viaje".
///
/// Qué cuenta como "parecido" lo decide `VideosNinoService.palabraQueBloquea`
/// (raíz de la palabra, sin tildes). Lo que el filtro saca no se pierde: el
/// padre lo ve en la pestaña "Filtrados" de la lista de videos y puede
/// devolver lo que sí quiera.
class PalabrasBloqueadasCard extends StatefulWidget {
  final String ninoId;
  final String nombreNino;

  const PalabrasBloqueadasCard({
    super.key,
    required this.ninoId,
    required this.nombreNino,
  });

  @override
  State<PalabrasBloqueadasCard> createState() => _PalabrasBloqueadasCardState();
}

class _PalabrasBloqueadasCardState extends State<PalabrasBloqueadasCard> {
  final _campo = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _guardar(List<String> palabras) async {
    setState(() => _guardando = true);
    try {
      await FirestoreService.guardarPalabrasBloqueadas(
        ninoId: widget.ninoId,
        palabras: palabras,
      );
    } catch (e) {
      debugPrint('guardarPalabrasBloqueadas error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('No pudimos guardar el cambio. Intenta de nuevo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _agregar(List<String> actuales) {
    final nueva = _campo.text.trim();
    if (nueva.isEmpty) return;
    _campo.clear();
    _guardar([...actuales, nueva]);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirestoreService.streamNino(widget.ninoId),
      builder: (context, snap) {
        final datos = snap.data?.data() as Map<String, dynamic>?;
        final palabras = VideosNinoService.idsDe(datos?['palabras_bloqueadas']);
        // Sin datos todavía no se deja escribir: guardar sobre una lista que
        // aún no se leyó borraría las palabras que ya había.
        final listo = snap.hasData && !_guardando;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.accentCyan.withOpacity(0.2),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadowPrimary,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.block_rounded,
                      color: AppColors.accentCyan, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Palabras bloqueadas',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPearl,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Los videos con estas palabras (o parecidas) en el título no '
                'le saldrán a ${widget.nombreNino}. Los puedes revisar en la '
                'pestaña "Filtrados" de su lista.',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 12),
              if (palabras.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in palabras)
                      InputChip(
                        label: Text(p,
                            style: GoogleFonts.poppins(
                                fontSize: 12, color: AppColors.textPearl)),
                        backgroundColor: AppColors.bgField,
                        onDeleted: listo
                            ? () => _guardar(
                                palabras.where((x) => x != p).toList())
                            : null,
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _campo,
                      enabled: listo,
                      maxLength: 40,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _agregar(palabras),
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.textPearl),
                      decoration: InputDecoration(
                        hintText: 'Ej.: guerra',
                        counterText: '',
                        isDense: true,
                        hintStyle: GoogleFonts.poppins(
                            fontSize: 13, color: AppColors.textMuted),
                        filled: true,
                        fillColor: AppColors.bgField,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Agregar palabra',
                    onPressed: listo ? () => _agregar(palabras) : null,
                    style: IconButton.styleFrom(
                        backgroundColor: AppColors.accentCyan),
                    icon: const Icon(Icons.add_rounded, color: Colors.white),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
