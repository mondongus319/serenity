import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../servicces/firestore_service.dart';
import '../../utils/app_colors.dart';

/// El interruptor de youtubers de UN hijo.
///
/// Es por niño y no por cuenta: un padre con dos hijos puede dejárselos a
/// uno y quitárselos al otro. Apagarlo no borra los youtubers que el niño
/// eligió (`youtubers_seleccionados` queda intacto); al volver a encenderlo
/// reaparecen los mismos.
class YoutubersNinoCard extends StatelessWidget {
  final String ninoId;
  final String nombreNino;

  const YoutubersNinoCard({
    super.key,
    required this.ninoId,
    required this.nombreNino,
  });

  Future<void> _cambiar(BuildContext context, bool valor) async {
    try {
      await FirestoreService.cambiarYoutubersHabilitados(
        ninoId: ninoId,
        habilitados: valor,
      );
    } catch (e) {
      debugPrint('cambiarYoutubersHabilitados error: $e');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No pudimos guardar el cambio. Intenta de nuevo.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirestoreService.streamNino(ninoId),
      builder: (context, snap) {
        final datos = snap.data?.data() as Map<String, dynamic>?;
        final activo = FirestoreService.youtubersHabilitados(datos);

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
          child: Row(
            children: [
              const Icon(Icons.smart_display_rounded,
                  color: AppColors.accentCyan, size: 26),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Youtubers',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPearl,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      activo
                          ? '$nombreNino puede elegir y ver sus youtubers'
                          : '$nombreNino solo ve tus categorías y canales',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: activo,
                activeThumbColor: AppColors.accentCyan,
                // Sin datos todavía no se deja tocar: escribir sobre un
                // valor que aún no se leyó podría pisar el real.
                onChanged: snap.hasData ? (v) => _cambiar(context, v) : null,
              ),
            ],
          ),
        );
      },
    );
  }
}
