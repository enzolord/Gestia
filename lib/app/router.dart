import 'package:gestia/app/shell.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:gestia/features/customers/presentation/customers_page.dart';
import 'package:gestia/features/customers/presentation/messaging_settings_page.dart';
import 'package:gestia/features/hotel/presentation/hotel_page.dart';
import 'package:gestia/features/housekeeping/presentation/housekeeping_tab.dart';
import 'package:gestia/features/inventory/presentation/inventory_page.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_page.dart';
import 'package:gestia/features/menu/presentation/menu_page.dart';
import 'package:gestia/features/network/presentation/network_page.dart';
import 'package:gestia/features/payments/presentation/saspay_settings_page.dart';
import 'package:gestia/features/pos/presentation/pos_page.dart';
import 'package:gestia/features/reports/presentation/reports_page.dart';
import 'package:gestia/features/settings/presentation/settings_page.dart';
import 'package:gestia/features/staff/presentation/staff_page.dart';
import 'package:go_router/go_router.dart';

/// Routes d'un produit Gestia : un onglet par module, état conservé entre
/// onglets, plus les réglages du réseau local (ouverts depuis la pastille
/// d'état).
GoRouter buildRouter([GestiaEdition edition = GestiaEdition.restaurant]) {
  final destinations = AppDestination.of(edition);
  return GoRouter(
    initialLocation: destinations.first.path,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AppShell(shell: shell, edition: edition),
        branches: [
          for (final destination in destinations)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: destination.path,
                  builder: (_, _) => switch (destination) {
                    AppDestination.pos => const PosPage(),
                    AppDestination.kitchen => const KitchenPage(),
                    AppDestination.menu => const MenuPage(),
                    AppDestination.inventory => const InventoryPage(),
                    AppDestination.customers => const CustomersPage(),
                    AppDestination.planning => const PlanningTab(),
                    AppDestination.reservations => const ReservationsTab(),
                    AppDestination.housekeeping => const HousekeepingTab(),
                    AppDestination.rooms => const HotelRoomsPage(),
                    AppDestination.reports => ReportsPage(edition: edition),
                  },
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: SyncStatusIndicator.networkPath,
        builder: (_, _) => const NetworkPage(),
      ),
      GoRoute(
        path: SasPaySettingsPage.path,
        builder: (_, _) => const SasPaySettingsPage(),
      ),
      GoRoute(
        path: MessagingSettingsPage.path,
        builder: (_, _) => const MessagingSettingsPage(),
      ),
      GoRoute(path: StaffPage.path, builder: (_, _) => const StaffPage()),
      GoRoute(path: SettingsPage.path, builder: (_, _) => const SettingsPage()),
    ],
  );
}
