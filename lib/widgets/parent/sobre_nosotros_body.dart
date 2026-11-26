import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../utils/app_colors.dart';
import '../../utils/contacto.dart';
import '../common/serenity_header.dart';

// ─────────────────────────────────────────────────────────────────────────────
// WIDGET PURAMENTE VISUAL — sin lógica de negocio
// ─────────────────────────────────────────────────────────────────────────────
class SobreNosotrosBody extends StatelessWidget {
  final VoidCallback onSwitchProfile;

  const SobreNosotrosBody({super.key, required this.onSwitchProfile});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),

            // ── HEADER ────────────────────────────────────────────────────
            _SobreHeader(onSwitchProfile: onSwitchProfile),

            // ── CONTENIDO ─────────────────────────────────────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    // ── Título principal ───────────────────────────────────
                    Text(
                      'Sobre Nosotros',
                      style: GoogleFonts.poppins(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPearl,
                      ),
                    ),

                    const SizedBox(height: 8),

                    // ── Línea decorativa Violeta → Cian ────────────────────
                    Container(
                      width: 60,
                      height: 3,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            AppColors.accentViolet,
                            AppColors.accentCyan,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── CARDS ──────────────────────────────────────────────
                    _DarkInfoCard(
                      icon: Icons.lightbulb_outline_rounded,
                      titulo: '¿Quiénes somos?',
                      contenido:
                          'Serenity es una aplicación diseñada para fortalecer '
                          'el vínculo entre padres e hijos en el mundo digital. '
                          'Creemos que la tecnología debe ser una herramienta '
                          'de conexión, no de distancia.',
                      accentColor: AppColors.accentCyan,
                    ),

                    const SizedBox(height: 14),

                    // ── MISIÓN Y VISIÓN ────────────────────────────────────
                    //
                    // Texto oficial entregado por la dirección del proyecto
                    // (septiembre de 2026). No se reescribe ni se resume: es
                    // la redacción institucional. Solo se corrigieron tildes
                    // y espacios dobles del original.
                    _DarkInfoCard(
                      icon: Icons.track_changes_rounded,
                      titulo: 'Nuestra Misión',
                      contenido:
                          'Acompañar a las familias e instituciones en general, '
                          'por medio de una aplicación software que guíe en el '
                          'consumo digital de los niños y adolescentes, '
                          'conduciéndolos a contenido de tipo edutainment que '
                          'fomente su conocimiento, curiosidad y hábitos '
                          'saludables, y fortalezca su desarrollo cognitivo, '
                          'emocional y social, contribuyendo a la construcción '
                          'de mentes más conocedoras, curiosas, objetivas, '
                          'creativas y preparadas para el futuro.',
                      accentColor: AppColors.accentViolet,
                    ),

                    const SizedBox(height: 14),

                    _DarkInfoCard(
                      icon: Icons.star_outline_rounded,
                      titulo: 'Nuestra Visión',
                      contenido:
                          'Consolidarse como la plataforma líder global en '
                          'acompañamiento digital infantil y juvenil, '
                          'reconocida por su capacidad de transformar los '
                          'hábitos de consumo audiovisual de los niños y '
                          'adolescentes, garantizando confianza, seguridad y '
                          'formación de nuevas generaciones más conscientes, '
                          'inteligentes y preparadas para los retos del mañana.',
                      accentColor: AppColors.accentCyan,
                    ),

                    const SizedBox(height: 14),

                    _DarkValoresCard(),

                    const SizedBox(height: 14),

                    // ⚠️ El correo YA NO se escribe a mano aquí.
                    //
                    // Decía `soporte@serenityapp.com`, una dirección que no
                    // existe. Quien escribiera ahí no habría recibido
                    // respuesta nunca, y la política de privacidad promete
                    // atender consultas en diez días hábiles.
                    //
                    // Ahora sale de `Contacto.correoSoporte`, la misma
                    // constante que usan los términos, para que no puedan
                    // volver a decir cosas distintas.
                    _DarkInfoCard(
                      icon: Icons.mail_outline_rounded,
                      titulo: 'Contacto',
                      contenido:
                          '¿Tienes preguntas o sugerencias?\n'
                          'Escríbenos a:\n'
                          '${Contacto.correoSoporte}\n\n'
                          'Estamos aquí para ayudarte a construir '
                          'un entorno digital más seguro para tu familia.',
                      accentColor: AppColors.accentViolet,
                    ),

                    const SizedBox(height: 28),

                    // ── FOOTER ─────────────────────────────────────────────
                    _Footer(),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// HEADER — logo centrado
// ─────────────────────────────────────────────────────────────────────────────
class _SobreHeader extends StatelessWidget {
  final VoidCallback onSwitchProfile;
  const _SobreHeader({required this.onSwitchProfile});

  @override
  Widget build(BuildContext context) {
    // Antes esta era la única con el logo AL LADO del texto y a 16px,
    // el doble de grande que las demás. Ahora usa el mismo encabezado, y
    // el mismo botón de cambiar perfil que las otras pestañas.
    return SerenityHeader(
      derecha: HeaderIconButton(
        icon: Icons.switch_account_rounded,
        tooltip: 'Cambiar de perfil',
        onTap: onSwitchProfile,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CARD GENÉRICA — acepta accentColor para alternar Cian/Violeta
// ─────────────────────────────────────────────────────────────────────────────
class _DarkInfoCard extends StatelessWidget {
  final IconData icon;
  final String titulo;
  final String contenido;
  final Color accentColor;

  const _DarkInfoCard({
    required this.icon,
    required this.titulo,
    required this.contenido,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accentColor.withOpacity(0.15),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: accentColor.withOpacity(0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Título con ícono ────────────────────────────────────────────
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accentColor, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  titulo,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPearl,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // ── Separador con acento ────────────────────────────────────────
          Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accentColor.withOpacity(0.4),
                  Colors.transparent,
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ── Contenido ──────────────────────────────────────────────────
          Text(
            contenido,
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: AppColors.textMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CARD DE VALORES
// ─────────────────────────────────────────────────────────────────────────────
class _DarkValoresCard extends StatelessWidget {
  static const _valores = [
    {'emoji': '🔒', 'texto': 'Seguridad ante todo'},
    {'emoji': '👨‍👩‍👧', 'texto': 'Familia primero'},
    {'emoji': '📚', 'texto': 'Educación digital'},
    {'emoji': '🤝', 'texto': 'Confianza y transparencia'},
    {'emoji': '🌱', 'texto': 'Crecimiento responsable'},
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.accentViolet.withOpacity(0.15),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: AppColors.accentViolet.withOpacity(0.05),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Título ────────────────────────────────────────────────────
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.accentViolet.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.favorite_outline_rounded,
                  color: AppColors.accentViolet,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Nuestros Valores',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPearl,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // ── Separador ─────────────────────────────────────────────────
          Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.accentViolet.withOpacity(0.4),
                  Colors.transparent,
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // ── Lista de valores ──────────────────────────────────────────
          ..._valores.asMap().entries.map((entry) {
            final i = entry.key;
            final v = entry.value;
            final borderColor = i.isEven
                ? AppColors.accentCyan
                : AppColors.accentViolet;

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.bgPrimary,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: borderColor.withOpacity(0.3),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: borderColor.withOpacity(0.08),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      v['emoji']!,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    v['texto']!,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: AppColors.textPearl,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FOOTER
// ─────────────────────────────────────────────────────────────────────────────
class _Footer extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ── Badge versión con degradado ───────────────────────────────────
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.accentCyan.withOpacity(0.3),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accentCyan.withOpacity(0.08),
                blurRadius: 12,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      AppColors.accentViolet,
                      AppColors.accentCyan,
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Serenity App v1.0.0',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: AppColors.accentCyan,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        Text(
          '© 2026 Serenity. Todos los derechos reservados.',
          style: GoogleFonts.poppins(
            fontSize: 11,
            color: AppColors.textMuted.withOpacity(0.5),
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}