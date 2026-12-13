import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum AppDestination {
  pos('/caisse', 'Caisse', Icons.point_of_sale),
  kitchen('/cuisine', 'Cuisine', Icons.soup_kitchen),
  inventory('/stocks', 'Stocks', Icons.inventory_2),
  customers('/clients', 'Clients', Icons.people);

  AppDestination(this.path, this.label, this.icon);

  final String path;
  final String label;
  final IconData icon;
}

/// Coque adaptative : barre du bas sur téléphone, rail latéral sur
/// tablette et PC de caisse.
class AppShell extends StatelessWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  static const _wideBreakpoint = 720.0;

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final title = Text(AppDestination.values[shell.currentIndex].label);
    final actions = [
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(child: SyncStatusIndicator(compact: !wide)),
      ),
    ];
    if (wide) {
      return Scaffold(
        appBar: AppBar(title: title, actions: actions),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in AppDestination.values)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    label: Text(d.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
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
            NavigationDestination(icon: Icon(d.icon), label: d.label),
        ],
      ),
    );
  }
}
