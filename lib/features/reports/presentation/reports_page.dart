import 'package:gestia/features/closing/presentation/closing_tab.dart';
import 'package:gestia/features/invoicing/presentation/invoices_tab.dart';
import 'package:gestia/features/reports/presentation/audit_tab.dart';
import 'package:gestia/features/reports/presentation/dashboard_tab.dart';
import 'package:material_ui/material_ui.dart';

/// Espace du propriétaire : tableau de bord, factures et avoirs, clôture Z
/// et journal d'audit.
class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 4,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(icon: Icon(Icons.insights), text: 'Tableau de bord'),
              Tab(icon: Icon(Icons.receipt_long), text: 'Factures'),
              Tab(icon: Icon(Icons.lock_clock), text: 'Clôture Z'),
              Tab(icon: Icon(Icons.verified_user), text: 'Journal d’audit'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                DashboardTab(),
                InvoicesTab(),
                ClosingTab(),
                AuditTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
