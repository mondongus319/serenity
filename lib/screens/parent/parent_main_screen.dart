import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'parent_home_screen.dart';
import 'parent_terms_screen.dart';
import 'sobre_nosotros_screen.dart';
import 'parent_profile_screen.dart';
import '../../servicces/firestore_service.dart';
import '../../providers/theme_provider.dart';
import '../../utils/app_colors.dart';
import '../../widgets/parent/recordatorio_premium.dart';
import '../../widgets/common/tocable.dart';


class ParentMainScreen extends StatefulWidget {
  final String parentEmail;
  final String userName;
  final String userId;


  const ParentMainScreen({
    super.key,
    required this.parentEmail,
    required this.userName,
    required this.userId,
  });


  @override
  State<ParentMainScreen> createState() => _ParentMainScreenState();
}


class _ParentMainScreenState extends State<ParentMainScreen> {
  int currentIndex = 0;
  bool switching = false;


  final Stopwatch stopwatch = Stopwatch();


  @override
  void initState() {
    super.initState();
    stopwatch.start();
  }


  @override
  void dispose() {
    if (stopwatch.isRunning) {
      stopwatch.stop();
    }


    final segundos = stopwatch.elapsed.inSeconds;
    stopwatch.reset();


    if (segundos > 0) {
      FirestoreService.registrarTiempoUso(
        idUsuario: widget.userId,
        tipo: 'padre',
        duracionSegundos: segundos,
      ).catchError((_) {});
    }


    super.dispose();
  }


  Future<void> guardarTiempo() async {
    if (!stopwatch.isRunning && stopwatch.elapsed.inSeconds == 0) return;


    stopwatch.stop();
    final segundos = stopwatch.elapsed.inSeconds;
    stopwatch.reset();


    if (segundos <= 0) return;


    try {
      await FirestoreService.registrarTiempoUso(
        idUsuario: widget.userId,
        tipo: 'padre',
        duracionSegundos: segundos,
      );
    } catch (_) {}
  }


  // ❌ ELIMINADO: enviarUbicacionUnaVez()
  //
  // Reportaba la ubicación del PADRE cada vez que abría la app. Ese dato no
  // se mostraba en ninguna pantalla, así que se estaba rastreando al usuario
  // para nada. La ubicación que la app sí usa —y sí muestra— es la del niño.


  void onTabTap(int index) {
    if (switching || index == currentIndex) return;


    switching = true;
    setState(() => currentIndex = index);


    WidgetsBinding.instance.addPostFrameCallback((_) {
      switching = false;
    });
  }


  @override
  Widget build(BuildContext context) {
    // ✅ FIX: nos suscribimos a ThemeProvider para que este Scaffold y el
    // DarkBottomNav se reconstruyan al alternar el tema claro/oscuro.
    context.watch<ThemeProvider>();


    final screens = [
      ParentHomeScreen(
        parentEmail: widget.parentEmail,
        userName: widget.userName,
        userId: widget.userId,
      ),
      ParentTermsScreen(
        parentEmail: widget.parentEmail,
        userName: widget.userName,
        userId: widget.userId,
      ),
      SobreNosotrosScreen(
        parentEmail: widget.parentEmail,
        userName: widget.userName,
        userId: widget.userId,
      ),
      ParentProfileScreen(
        parentEmail: widget.parentEmail,
        userName: widget.userName,
        userId: widget.userId,
        onGuardarTiempo: guardarTiempo,
      ),
    ];


    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: Stack(
        children: [
          IndexedStack(
            index: currentIndex,
            children: screens,
          ),
          // Solo aquí, en el panel del padre: el niño nunca llega a esta
          // pantalla, así que nunca lo ve.
          RecordatorioPremium(padreId: widget.userId),
        ],
      ),
      bottomNavigationBar: DarkBottomNav(
        currentIndex: currentIndex,
        onTap: onTabTap,
      ),
    );
  }
}


class DarkBottomNav extends StatelessWidget {
  final int currentIndex;
  final void Function(int) onTap;


  const DarkBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });


  static const items = [
    NavItem(icon: Icons.child_care_rounded, label: 'Mis Niños'),
    NavItem(icon: Icons.description_outlined, label: 'Términos'),
    NavItem(icon: Icons.info_outline_rounded, label: 'Nosotros'),
    NavItem(icon: Icons.person_outline_rounded, label: 'Perfil'),
  ];


  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        border: Border(
          top: BorderSide(
            color: AppColors.accentCyan.withOpacity(0.2),
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowPrimary,
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
          BoxShadow(
            color: AppColors.accentCyan.withOpacity(0.05),
            blurRadius: 30,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          // ⚠️ Cada pestaña va dentro de Expanded, no con spaceAround. Con 4
          // cabían por poco; con 5, el ancho fijo de cada una sumaba más que
          // la pantalla y la barra se desbordaba. Así se reparten el espacio
          // disponible sea cual sea el número de pestañas.
          child: Row(
            children: List.generate(
              items.length,
              (i) => Expanded(
                child: NavTabItem(
                  item: items[i],
                  isSelected: currentIndex == i,
                  onTap: () => onTap(i),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class NavItem {
  final IconData icon;
  final String label;


  const NavItem({
    required this.icon,
    required this.label,
  });
}


class NavTabItem extends StatelessWidget {
  final NavItem item;
  final bool isSelected;
  final VoidCallback onTap;


  const NavTabItem({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
  });


  @override
  Widget build(BuildContext context) {
    return Tocable(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [
                    AppColors.accentViolet.withOpacity(0.18),
                    AppColors.accentCyan.withOpacity(0.12),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(14),
          border: isSelected
              ? Border.all(
                  color: AppColors.accentCyan.withOpacity(0.3),
                  width: 1,
                )
              : Border.all(
                  color: Colors.transparent,
                  width: 1,
                ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.accentViolet.withOpacity(0.12),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              item.icon,
              size: 22,
              color: isSelected ? AppColors.accentCyan : AppColors.textMuted,
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? AppColors.accentCyan : AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: isSelected ? 20 : 0,
              height: 2,
              decoration: BoxDecoration(
                gradient: isSelected
                    ? const LinearGradient(
                        colors: [
                          AppColors.accentViolet,
                          AppColors.accentCyan,
                        ],
                      )
                    : null,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}