import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../providers/theme_provider.dart';
import '../../utils/app_colors.dart';
import '../../utils/formato_fecha.dart';
import '../common/serenity_header.dart';
import '../common/avatar_nino.dart';
import '../common/tocable.dart';

class ChildrenListBody extends StatelessWidget {
  final String nombrePadre;
  final List<dynamic> ninos;
  final bool isLoading;

  /// Por qué no se pudo cargar la lista. Se muestra en vez del "no hay
  /// niños", que en ese caso sería mentira.
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onCambiarRol;
  final VoidCallback onAgregarNino;
  final void Function(Map<String, dynamic>) onSeleccionarNino;

  /// Eliminar la cuenta de correo con la que está abierta la app.
  ///
  /// Es NULA cuando esta cuenta es la de un padre con hijos: ese camino ya
  /// existe en su perfil y repetirlo aquí solo añade un botón peligroso.
  ///
  /// No es opcional por comodidad. Google Play exige que toda app que
  /// permita crear una cuenta ofrezca dentro de la app cómo eliminarla, y
  /// desde que la tarjeta "Padres" se oculta en los teléfonos de los niños,
  /// esta pantalla es el único lugar donde esa cuenta puede hacerlo.
  final VoidCallback? onEliminarCuenta;

  const ChildrenListBody({
    super.key,
    required this.nombrePadre,
    required this.ninos,
    required this.isLoading,
    this.error,
    required this.onBack,
    required this.onCambiarRol,
    required this.onAgregarNino,
    required this.onSeleccionarNino,
    this.onEliminarCuenta,
  });

  @override
  Widget build(BuildContext context) {
    // Los colores son getters de `AppColors` que leen el modo actual: sin
    // escuchar el tema, la pantalla no se repintaría al cambiarlo.
    context.watch<ThemeProvider>();
    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      // ⚠️ El overflow que salía unos segundos al poner la contraseña. La
      // hoja de la contraseña ya se acomoda sola al teclado; esta pantalla,
      // detrás, se encogía para dejarle sitio y la tarjeta de perfiles no
      // cabía mientras el teclado subía o bajaba. Aquí no hay nada que
      // escribir, así que no tiene por qué encogerse.
      resizeToAvoidBottomInset: false,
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
              const SizedBox(height: 16),
              _Header(
                onBack: onBack,
                onCambiarRol: onCambiarRol,
                onEliminarCuenta: onEliminarCuenta,
              ),
              const SizedBox(height: 28),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  // Con varios perfiles o un teléfono bajo, la tarjeta no
                  // cabía y se desbordaba igual. Ahora se desplaza, y el
                  // `minHeight` la deja llenando el hueco como antes.
                  child: LayoutBuilder(
                    builder: (context, caja) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minHeight: caja.maxHeight),
                        child: ListCard(
                          nombrePadre: nombrePadre,
                          ninos: ninos,
                          isLoading: isLoading,
                          error: error,
                          onAgregarNino: onAgregarNino,
                          onSeleccionarNino: onSeleccionarNino,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onCambiarRol;
  final VoidCallback? onEliminarCuenta;

  const _Header({
    required this.onBack,
    required this.onCambiarRol,
    this.onEliminarCuenta,
  });

  @override
  Widget build(BuildContext context) {
    return SerenityHeader(
      izquierda: _IconBtn(
        icon: Icons.arrow_back_ios_new_rounded,
        onTap: onBack,
      ),
      // ═══════════════════════════════════════════════════════════════════
      // EL MISMO SITIO, DOS COMPORTAMIENTOS
      //
      // `SerenityHeader` reserva 44 px fijos a cada lado y la comparten cinco
      // pantallas. Meter un segundo botón obligaría a cambiarlas todas, así
      // que cuando hay algo más que ofrecer, este botón se vuelve un menú.
      //
      // Solo pasa en el teléfono del niño (`onEliminarCuenta != null`). En el
      // del padre sigue siendo un toque directo: no se le añade fricción a
      // quien no la necesita.
      //
      // Y eliminar la cuenta pasa de ser un enlace suelto al final de la
      // pantalla a estar dentro de un menú: sigue siendo fácil de encontrar
      // para un adulto que lo busca —Google Play lo exige— pero deja de estar
      // donde el dedo de un niño lo encuentra sin buscarlo.
      // ═══════════════════════════════════════════════════════════════════
      derecha: onEliminarCuenta == null
          ? _IconBtn(
              icon: Icons.switch_account_outlined,
              onTap: onCambiarRol,
            )
          : _MenuBtn(
              onCambiarRol: onCambiarRol,
              onEliminarCuenta: onEliminarCuenta!,
            ),
    );
  }
}

class _MenuBtn extends StatelessWidget {
  final VoidCallback onCambiarRol;
  final VoidCallback onEliminarCuenta;

  const _MenuBtn({
    required this.onCambiarRol,
    required this.onEliminarCuenta,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      // Sin relleno propio: el círculo de abajo ya ocupa los 44 px del hueco.
      padding: EdgeInsets.zero,
      tooltip: 'Opciones',
      color: AppColors.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: AppColors.accentCyan.withOpacity(0.25),
          width: 1,
        ),
      ),
      onSelected: (valor) {
        if (valor == 0) onCambiarRol();
        if (valor == 1) onEliminarCuenta();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 0,
          child: Row(
            children: [
              Icon(
                Icons.switch_account_outlined,
                size: 18,
                color: AppColors.accentCyan,
              ),
              const SizedBox(width: 12),
              Text(
                'Cambiar de perfil',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPearl,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(height: 1),
        PopupMenuItem(
          value: 1,
          child: Row(
            children: [
              const Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: Colors.redAccent,
              ),
              const SizedBox(width: 12),
              Text(
                'Eliminar esta cuenta',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.redAccent,
                ),
              ),
            ],
          ),
        ),
      ],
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
        child: Icon(
          Icons.more_vert_rounded,
          color: AppColors.accentCyan,
          size: 19,
        ),
      ),
    );
  }
}

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _IconBtn({required this.icon, required this.onTap});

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
        child: Icon(icon, color: AppColors.accentCyan, size: 19),
      ),
    );
  }
}

// CARD PRINCIPAL
class ListCard extends StatelessWidget {
  final String nombrePadre;
  final List<dynamic> ninos;
  final bool isLoading;

  /// Por qué no se pudo cargar la lista. Se muestra en vez del "no hay
  /// niños", que en ese caso sería mentira.
  final String? error;
  final VoidCallback onAgregarNino;
  final void Function(Map<String, dynamic>) onSeleccionarNino;

  const ListCard({
    required this.nombrePadre,
    required this.ninos,
    required this.isLoading,
    this.error,
    required this.onAgregarNino,
    required this.onSeleccionarNino,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.07), width: 1),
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
          // El tema va junto al título y no en el encabezado: allí los dos
          // lados ya están ocupados (volver y cambiar perfil). El hueco de la
          // izquierda mantiene el título centrado.
          Row(
            children: [
              const SizedBox(width: 44),
              Expanded(
                child: Text(
                  'MIS NIÑOS',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textPearl,
                    height: 1.05,
                  ),
                ),
              ),
              HeaderIconButton(
                icon: AppColors.modoOscuro
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                tooltip: AppColors.modoOscuro
                    ? 'Cambiar a modo claro'
                    : 'Cambiar a modo oscuro',
                onTap: () => context.read<ThemeProvider>().alternarModo(),
              ),
            ],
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
          const SizedBox(height: 20),
          AddChildTile(onTap: onAgregarNino),
          const SizedBox(height: 16),
          _buildListSection(),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 13,
                color: AppColors.textMuted.withOpacity(0.6),
              ),
              const SizedBox(width: 5),
              Text(
                'Perfiles de $nombrePadre',
                style: GoogleFonts.poppins(
                  color: AppColors.textMuted.withOpacity(0.6),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildListSection() {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: CircularProgressIndicator(
            color: AppColors.accentCyan,
            strokeWidth: 2.5,
          ),
        ),
      );
    }
    if (ninos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.bgField,
                border: Border.all(
                  color: AppColors.textMuted.withOpacity(0.15),
                  width: 1,
                ),
              ),
              child: Icon(
                Icons.child_care_rounded,
                size: 34,
                color: AppColors.textMuted.withOpacity(0.4),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              error != null ? 'No pudimos cargar los perfiles' : 'No hay niños vinculados',
              style: GoogleFonts.poppins(
                color: AppColors.textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              error ?? 'Agrega tu primer perfil',
              style: GoogleFonts.poppins(
                color: AppColors.textMuted.withOpacity(0.6),
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: ninos.length,
      itemBuilder: (context, index) {
        final nino = ninos[index] as Map<String, dynamic>;
        return ChildTile(
          // ✅ FIX: en Firestore (colección 'ninos') los campos reales son
          // 'nombre' y 'fecha_nacimiento' en snake_case. Antes se leía
          // 'Nombre' / 'Fechanacimiento' / 'fechanacimiento', que NO existen
          // en la base de datos, por lo que la fecha de nacimiento salía
          // siempre vacía en la lista de hijos.
          nombre: (nino['nombre'] ?? '').toString(),
          fechaNacimiento: (nino['fecha_nacimiento'] ?? '').toString(),
          activo: nino['id_padre'] != null,
          avatarId: nino['avatar'] as String?,
          onTap: () => onSeleccionarNino(nino),
        );
      },
    );
  }
}

// TILE AGREGAR NUEVO NIÑO
class AddChildTile extends StatelessWidget {
  final VoidCallback onTap;

  const AddChildTile({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.bgField,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentViolet.withOpacity(0.4),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.accentViolet.withOpacity(0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [AppColors.accentViolet, AppColors.accentCyan],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.accentViolet.withOpacity(0.3),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Agregar un nuevo perfil',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPearl,
                ),
              ),
            ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accentViolet.withOpacity(0.12),
                border: Border.all(
                  color: AppColors.accentViolet.withOpacity(0.3),
                  width: 1,
                ),
              ),
              child: const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 13,
                color: AppColors.accentViolet,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// TILE NIÑO VINCULADO
class ChildTile extends StatelessWidget {
  final String nombre;
  final String fechaNacimiento;
  final bool activo;
  final String? avatarId;
  final VoidCallback onTap;

  const ChildTile({
    super.key,
    required this.nombre,
    required this.fechaNacimiento,
    required this.activo,
    this.avatarId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.bgField,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentCyan.withOpacity(0.18),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            AvatarNino(
              avatarId: avatarId,
              nombre: nombre,
              tamano: 46,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          nombre,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPearl,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: AppColors.textMuted.withOpacity(0.5),
                      ),
                    ],
                  ),
                  // ✅ FIX: hasta ahora esta línea NUNCA se pintaba porque la
                  // fecha llegaba vacía (se leía una clave inexistente). Ya
                  // que ahora sí llega, se formatea a dd/MM/yyyy en vez de
                  // mostrar el ISO crudo "2018-08-16" de Firestore.
                  const SizedBox(height: 4),
                  // El globo va DEBAJO del nombre y no a su derecha: ahí le
                  // quitaba al nombre casi todo el ancho, y con la letra
                  // grande del sistema "Mariana1" se partía en "Maria / na1".
                  // `Wrap` baja el globo a otra línea si no cabe junto a la
                  // fecha, en vez de desbordar.
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (fechaNacimiento.isNotEmpty)
                        Text(
                          FormatoFecha.aVisual(fechaNacimiento),
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: activo
                              ? Colors.green.withOpacity(0.12)
                              : Colors.orange.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: activo
                                ? Colors.green.withOpacity(0.3)
                                : Colors.orange.withOpacity(0.3),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              activo
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.pending_outlined,
                              color: activo ? Colors.green : Colors.orange,
                              size: 13,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                activo ? 'Conectado' : 'Pendiente',
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: activo ? Colors.green : Colors.orange,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}