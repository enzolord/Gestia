import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum AppDestination {
  pos('/caisse', 'Caisse', Icons.point_of_sale, Icons.point_of_sale_outlined),
  kitchen(
    '/cuisine',
    'Cuisine',
    Icons.soup_kitchen,
    Icons.soup_kitchen_outlined,
  ),
  inventory('/stocks', 'Stocks', Icons.inventory_2, Icons.inventory_2_outlined),
  customers('/clients', 'Clients', Icons.people, Icons.people_outline),
  hotel('/hotel', 'Hôtel', Icons.hotel, Icons.hotel_outlined),
  reports('/rapports', 'Rapports', Icons.insights, Icons.insights_outlined);

  AppDestination(this.path, this.label, this.icon, this.outlinedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData outlinedIcon;
}

/// Coque adaptative : barre du bas sur téléphone, rail latéral sur
/// tablette et PC de caisse.
class AppShell extends ConsumerWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  static const _wideBreakpoint = 720.0;

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(restockAlertCountProvider);
    Widget icon(AppDestination d, IconData data) => Badge(
      isLabelVisible: d == AppDestination.inventory && alerts > 0,
      label: Text('$alerts'),
      child: Icon(data),
    );
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final title = _Title(
      label: AppDestination.values[shell.currentIndex].label,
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
                for (final d in AppDestination.values)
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
          for (final d in AppDestination.values)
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
  const _Title({required this.label, required this.showBrand});

  final String label;
  final bool showBrand;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    if (!showBrand) return Text(label);
    return Row(
      children: [
        const GestiaLogo(),
        const SizedBox(width: 10),
        Text(
          'Gestia',
          style: TextStyle(
            color: p.brand,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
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
  const GestiaLogo({this.size = 32, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.brand,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: Text(
          'G',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onPrimary,
            fontSize: size * 0.56,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }
}
