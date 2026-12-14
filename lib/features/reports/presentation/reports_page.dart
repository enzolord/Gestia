import 'package:gestia/core/edition.dart';
import 'package:gestia/features/closing/presentation/closing_tab.dart';
import 'package:gestia/features/invoicing/presentation/invoices_tab.dart';
import 'package:gestia/features/reports/presentation/audit_tab.dart';
import 'package:gestia/features/reports/presentation/dashboard_tab.dart';
import 'package:gestia/features/reports/presentation/hotel_report_tab.dart';
import 'package:material_ui/material_ui.dart';

/// Espace du propriétaire : indicateurs du produit (ventes du restaurant ou
/// indicateurs hôteliers), factures et avoirs, clôture Z et journal d'audit.
class ReportsPage extends StatelessWidget {
  const ReportsPage({this.edition = GestiaEdition.restaurant, super.key});

  final GestiaEdition edition;

  @override
  Widget build(BuildContext context) {
    final (Tab first, Widget firstView) = switch (edition) {
      GestiaEdition.restaurant => (
        const Tab(icon: Icon(Icons.insights), text: 'Tableau de bord'),
        const DashboardTab(),
      ),
      GestiaEdition.hotel => (
        const Tab(icon: Icon(Icons.hotel), text: 'Indicateurs'),
        const HotelReportTab(),
      ),
    };
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              first,
              const Tab(icon: Icon(Icons.receipt_long), text: 'Factures'),
              const Tab(icon: Icon(Icons.lock_clock), text: 'Clôture Z'),
              const Tab(
                icon: Icon(Icons.verified_user),
                text: 'Journal d’audit',
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                firstView,
                const InvoicesTab(),
                const ClosingTab(),
                const AuditTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
