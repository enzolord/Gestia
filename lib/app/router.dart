import 'package:gestia/app/shell.dart';
import 'package:gestia/features/customers/presentation/customers_page.dart';
import 'package:gestia/features/inventory/presentation/inventory_page.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_page.dart';
import 'package:gestia/features/pos/presentation/pos_page.dart';
import 'package:go_router/go_router.dart';

/// Routes de la V1 : un onglet par module, état conservé entre onglets.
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
                },
              ),
            ],
          ),
      ],
    ),
  ],
);
