import 'package:gestia/app/shell.dart';
import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:gestia/features/customers/presentation/customers_page.dart';
import 'package:gestia/features/hotel/presentation/hotel_page.dart';
import 'package:gestia/features/inventory/presentation/inventory_page.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_page.dart';
import 'package:gestia/features/network/presentation/network_page.dart';
import 'package:gestia/features/payments/presentation/saspay_settings_page.dart';
import 'package:gestia/features/pos/presentation/pos_page.dart';
import 'package:gestia/features/reports/presentation/reports_page.dart';
import 'package:go_router/go_router.dart';

/// Routes de la V1 : un onglet par module, état conservé entre onglets,
/// plus les réglages du réseau local (ouverts depuis la pastille d'état).
GoRouter buildRouter() => GoRouter(
  initialLocation: AppDestination.pos.path,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(shell: shell),
      branches: [
        for (final destination in AppDestination.values)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: destination.path,
                builder: (_, _) => switch (destination) {
                  AppDestination.pos => const PosPage(),
                  AppDestination.kitchen => const KitchenPage(),
                  AppDestination.inventory => const InventoryPage(),
                  AppDestination.customers => const CustomersPage(),
                  AppDestination.hotel => const HotelPage(),
                  AppDestination.reports => const ReportsPage(),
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
  ],
);
