import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/hotel/presentation/hotel_page.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum AppDestination {
  // Gestia (restaurant)
  pos('/caisse', 'Caisse', Icons.point_of_sale, Icons.point_of_sale_outlined),
  kitchen(
    '/cuisine',
    'Cuisine',
    Icons.soup_kitchen,
    Icons.soup_kitchen_outlined,
  ),
  menu(
    '/carte',
    'Carte',
    Icons.restaurant_menu,
    Icons.restaurant_menu_outlined,
  ),
  inventory('/stocks', 'Stocks', Icons.inventory_2, Icons.inventory_2_outlined),
  customers('/clients', 'Clients', Icons.people, Icons.people_outline),
  // Gestia Hôtel
  planning(
    '/planning',
    'Planning',
    Icons.calendar_month,
    Icons.calendar_month_outlined,
  ),
  reservations(
    '/reservations',
    'Réservations',
    Icons.book_online,
    Icons.book_online_outlined,
  ),
  housekeeping(
    '/menage',
    'Ménage',
    Icons.cleaning_services,
    Icons.cleaning_services_outlined,
  ),
  rooms(HotelRoomsPage.path, 'Chambres', Icons.hotel, Icons.hotel_outlined),
  // Commun
  reports('/rapports', 'Rapports', Icons.insights, Icons.insights_outlined);

  AppDestination(this.path, this.label, this.icon, this.outlinedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData outlinedIcon;

  /// Modules de chaque produit : le restaurant et l'hôtel ne se mélangent
  /// pas.
  static List<AppDestination> of(GestiaEdition edition) => switch (edition) {
    GestiaEdition.restaurant => const [
      pos,
      kitchen,
      menu,
      inventory,
      customers,
      reports,
    ],
    GestiaEdition.hotel => const [
      planning,
      reservations,
      housekeeping,
      rooms,
      reports,
    ],
  };
}

/// Coque adaptative : barre du bas sur téléphone, rail latéral sur
/// tablette et PC de caisse.
class AppShell extends ConsumerWidget {
  const AppShell({required this.shell, required this.edition, super.key});

  final StatefulNavigationShell shell;
  final GestiaEdition edition;

  static const _wideBreakpoint = 720.0;

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(restockAlertCountProvider);
    // Envoi en arrière-plan des SMS / WhatsApp restés en file.
    ref.watch(messageDispatchRunnerProvider);
    Widget icon(AppDestination d, IconData data) => Badge(
      isLabelVisible: d == AppDestination.inventory && alerts > 0,
      label: Text('$alerts'),
      child: Icon(data),
    );
    final destinations = AppDestination.of(edition);
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final title = _Title(
      label: destinations[shell.currentIndex].label,
      edition: edition,
      showBrand: wide,
    );
    final actions = [
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(child: SyncStatusIndicator(compact: !wide)),
      ),
    ];
    if (wide) {
      return Scaffold(
        appBar: AppBar(title: title, actions: actions, toolbarHeight: 64),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: NavigationRailLabelType.all,
              minWidth: 88,
              groupAlignment: -0.9,
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(
                    icon: icon(d, d.outlinedIcon),
                    selectedIcon: icon(d, d.icon),
                    label: Text(d.label),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                  ),
              ],
            ),
            VerticalDivider(width: 1, color: GestiaPalette.of(context).border),
            Expanded(child: shell),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: title, actions: actions),
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: _go,
        destinations: [
          for (final d in destinations)
            NavigationDestination(
              icon: icon(d, d.outlinedIcon),
              selectedIcon: icon(d, d.icon),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

/// Titre de la barre : logo et nom Gestia sur grand écran, puis le module.
class _Title extends StatelessWidget {
  const _Title({
    required this.label,
    required this.showBrand,
    required this.edition,
  });

  final String label;
  final bool showBrand;
  final GestiaEdition edition;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    if (!showBrand) return Text(label);
    return Row(
      children: [
        GestiaLogo(asset: edition.logoAsset),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            edition.displayName,
            style: TextStyle(
              color: p.brand,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
            overflow: TextOverflow.ellipsis,
            softWrap: false,
          ),
        ),
        Container(
          width: 1,
          height: 24,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          color: p.border,
        ),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// Monogramme de la marque, dessiné en code (aucune image à charger).
class GestiaLogo extends StatelessWidget {
  const GestiaLogo({
    this.size = 32,
    this.asset = 'assets/branding/logo.png',
    super.key,
  });

  final double size;
  final String asset;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Image.asset(asset, width: size, height: size),
    );
  }
}
