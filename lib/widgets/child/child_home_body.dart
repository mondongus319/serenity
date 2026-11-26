import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../utils/app_colors.dart';
import 'package:provider/provider.dart';
import '../../providers/theme_provider.dart';
import '../common/avatar_nino.dart';
import '../common/serenity_header.dart';
import '../common/tocable.dart';

// ─────────────────────────────────────────────────────────────────────────────
// WIDGET PURAMENTE VISUAL — sin lógica de negocio
// ─────────────────────────────────────────────────────────────────────────────
class ChildHomeBody extends StatelessWidget {
  final String nombreNino;
  final VoidCallback onCerrarSesion;
  final VoidCallback onYoutube;
  /// La foto elegida, y qué hacer cuando el niño toca para cambiarla.
  final String? avatarId;
  final VoidCallback? onCambiarAvatar;

  const ChildHomeBody({
    super.key,
    required this.nombreNino,
    required this.onCerrarSesion,
    required this.onYoutube,
    this.avatarId,
    this.onCambiarAvatar,
  });

  @override
  Widget build(BuildContext context) {
    // Los colores son getters de `AppColors` que leen el modo actual: sin
    // escuchar el tema, el fondo no se repintaría al cambiarlo.
    context.watch<ThemeProvider>();
    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.bgPrimary, AppColors.bgCard, AppColors.bgPrimary],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ── HEADER ──────────────────────────────────────────────────
              _ChildHeader(onCerrarSesion: onCerrarSesion),

              // ── CONTENIDO ───────────────────────────────────────────────
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 16,
                    ),
                    child: _ChildCard(
                      nombreNino: nombreNino,
                      onYoutube: onYoutube,
                      avatarId: avatarId,
                      onCambiarAvatar: onCambiarAvatar,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// HEADER
// ─────────────────────────────────────────────────────────────────────────────
class _ChildHeader extends StatelessWidget {
  final VoidCallback onCerrarSesion;
  const _ChildHeader({required this.onCerrarSesion});

  @override
  Widget build(BuildContext context) {
    final oscuro = context.watch<ThemeProvider>().modoOscuro;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Tooltip(
            message: 'Cerrar sesión',
            child: Tocable(
              onTap: onCerrarSesion,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.bgCard,
                  border: Border.all(
                    color: AppColors.accentCyan.withOpacity(0.4),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accentCyan.withOpacity(0.15),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.accentCyan,
                  size: 20,
                ),
              ),
            ),
          ),

          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.accentCyan.withOpacity(0.15),
                  blurRadius: 20,
                  spreadRadius: 3,
                ),
              ],
            ),
            child: Image.asset(
              'assets/images/logo.png',
              width: 52,
              height: 52,
              fit: BoxFit.contain,
            ),
          ),

          // Claro / oscuro, el mismo botón que en el inicio del padre. Va en
          // el hueco que antes solo centraba el logo.
          HeaderIconButton(
            icon: oscuro ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: oscuro ? 'Cambiar a modo claro' : 'Cambiar a modo oscuro',
            onTap: () => context.read<ThemeProvider>().alternarModo(),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CARD PRINCIPAL
// ─────────────────────────────────────────────────────────────────────────────
class _ChildCard extends StatelessWidget {
  final String nombreNino;
  final VoidCallback onYoutube;
  final String? avatarId;
  final VoidCallback? onCambiarAvatar;

  const _ChildCard({
    required this.nombreNino,
    required this.onYoutube,
    this.avatarId,
    this.onCambiarAvatar,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: Colors.white.withOpacity(0.07),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: AppColors.accentCyan.withOpacity(0.05),
            blurRadius: 40,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Avatar con inicial ───────────────────────────────────────
          // El único sitio donde la foto se puede cambiar: su propia
          // pantalla. El lápiz es lo que hace que un niño descubra que se
          // puede tocar — sin él, nadie adivina que un avatar es un botón.
          AvatarNino(
            avatarId: avatarId,
            nombre: nombreNino,
            tamano: 88,
            editable: onCambiarAvatar != null,
            onTap: onCambiarAvatar,
          ),

          const SizedBox(height: 16),

          // ── Nombre ──────────────────────────────────────────────────
          Text(
            nombreNino,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.textPearl,
            ),
          ),

          const SizedBox(height: 4),

          // ── Subtítulo ────────────────────────────────────────────────
          Text(
            'ACCESO A LAS APPS',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
              letterSpacing: 1.5,
            ),
          ),

          const SizedBox(height: 6),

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

          const SizedBox(height: 28),

          // ── Botones de apps ──────────────────────────────────────────
          ChildAppButton(
            label: 'YouTube',
            color: const Color(0xFFFF0000),
            icon: Icons.play_circle_fill_rounded,
            onTap: onYoutube,
            enabled: true,
          ),

          const SizedBox(height: 12),

          ChildAppButton(
            label: 'Instagram',
            color: const Color(0xFFE1306C),
            icon: Icons.camera_alt_rounded,
            onTap: () {},
            enabled: false,
          ),

          const SizedBox(height: 12),

          ChildAppButton(
            label: 'Facebook',
            color: const Color(0xFF1877F2),
            icon: Icons.facebook_rounded,
            onTap: () {},
            enabled: false,
          ),
        ],
      ),
    );
  }
}

// `_ChildAvatar` se fue: lo reemplazó `AvatarNino`, el mismo widget que usan
// la lista del padre, el detalle del hijo y la lista de perfiles. Era la
// cuarta copia del mismo círculo con la inicial.

// ─────────────────────────────────────────────────────────────────────────────
// BOTÓN DE APP — público para reutilización
// ─────────────────────────────────────────────────────────────────────────────
class ChildAppButton extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;

  const ChildAppButton({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.45,
      duration: const Duration(milliseconds: 200),
      child: Tocable(
        onTap: enabled ? onTap : null,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.bgField,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: enabled
                  ? AppColors.accentCyan.withOpacity(0.2)
                  : Colors.white.withOpacity(0.05),
              width: 1,
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: AppColors.accentCyan.withOpacity(0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withOpacity(enabled ? 1.0 : 0.5),
                  boxShadow: enabled
                      ? [
                          BoxShadow(
                            color: color.withOpacity(0.35),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),

              const SizedBox(width: 14),

              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: enabled ? AppColors.textPearl : AppColors.textMuted,
                  ),
                ),
              ),

              if (!enabled)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.textMuted.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.textMuted.withOpacity(0.2),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    'Próximamente',
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

              if (enabled) ...[
                const SizedBox(width: 8),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.accentCyan.withOpacity(0.12),
                    border: Border.all(
                      color: AppColors.accentCyan.withOpacity(0.3),
                      width: 1,
                    ),
                  ),
                  child: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 13,
                    color: AppColors.accentCyan,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}