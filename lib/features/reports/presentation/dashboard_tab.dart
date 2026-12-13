import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/reports/domain/remote_monitoring.dart';
import 'package:gestia/features/reports/domain/sales_report.dart';
import 'package:gestia/features/reports/presentation/reports_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Tableau de bord du propriétaire : chiffres clés, ventes par jour,
/// article, moyen de paiement et employé, annulations.
class DashboardTab extends ConsumerStatefulWidget {
  const DashboardTab({super.key});

  @override
  ConsumerState<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends ConsumerState<DashboardTab> {
  ReportPeriod _period = ReportPeriod.today;

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(salesReportProvider(_period));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<ReportPeriod>(
              segments: [
                for (final p in ReportPeriod.values)
                  ButtonSegment(value: p, label: Text(p.label)),
              ],
              selected: {_period},
              onSelectionChanged: (s) => setState(() => _period = s.first),
            ),
            const _RemoteMonitoringBar(),
          ],
        ),
        const SizedBox(height: 16),
        switch (report) {
          AsyncData(:final value) => SalesReportView(report: value),
          AsyncError(:final error) => Text('Erreur : $error'),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ],
    );
  }
}

/// Rapport complet ; utilisé pour la caisse et pour la vue à distance.
class SalesReportView extends StatelessWidget {
  const SalesReportView({required this.report, super.key});

  final SalesReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Kpi(
              key: const Key('kpi-revenue'),
              label: 'Chiffre d’affaires',
              value: formatXaf(r.revenueXaf),
            ),
            _Kpi(label: 'Tickets', value: '${r.ticketCount}'),
            _Kpi(label: 'Panier moyen', value: formatXaf(r.averageTicketXaf)),
            _Kpi(
              label: 'Annulations',
              value: '${r.cancellations.length} · ${formatXaf(r.cancelledXaf)}',
              alert: r.cancellations.isNotEmpty,
            ),
            _Kpi(label: 'Remises', value: formatXaf(r.discountXaf)),
          ],
        ),
        if (r.byDay.length > 1) ...[
          const _SectionTitle('Ventes par jour'),
          _DayBars(days: r.byDay),
        ],
        const _SectionTitle('Articles les plus vendus'),
        if (r.byItem.isEmpty) const Text('Aucune vente sur la période.'),
        for (final i in r.byItem.take(10))
          _Row(
            i.name,
            '${i.quantity} vendu${i.quantity > 1 ? 's' : ''}',
            formatXaf(i.revenueXaf),
          ),
        const _SectionTitle('Moyens de paiement'),
        if (r.byPayment.isEmpty) const Text('Aucun encaissement.'),
        for (final p in r.byPayment)
          _Row(p.label, '${p.count} paiement(s)', formatXaf(p.amountXaf)),
        const _SectionTitle('Par employé'),
        if (r.byStaff.isEmpty) const Text('Aucune activité.'),
        for (final s in r.byStaff)
          _Row(
            s.name,
            '${s.tickets} ticket(s) · ${s.cancelledCount} annulation(s)'
            '${s.discountXaf > 0 ? ' · remises ${formatXaf(s.discountXaf)}' : ''}',
            formatXaf(s.revenueXaf),
            alert: s.cancelledCount > 0,
          ),
        const _SectionTitle('Annulations'),
        if (r.cancellations.isEmpty) const Text('Aucune annulation.'),
        for (final c in r.cancellations)
          _Row(
            'Ticket ${c.ticketNumber} · ${c.staffName}',
            c.reason ?? 'Sans motif',
            formatXaf(c.amountXaf),
            alert: true,
          ),
      ],
    );
  }
}

/// Publication vers le cloud et vue du propriétaire à distance.
class _RemoteMonitoringBar extends ConsumerStatefulWidget {
  const _RemoteMonitoringBar();

  @override
  ConsumerState<_RemoteMonitoringBar> createState() =>
      _RemoteMonitoringBarState();
}

class _RemoteMonitoringBarState extends ConsumerState<_RemoteMonitoringBar> {
  String? _status;
  bool _busy = false;

  Future<void> _publish() async {
    setState(() => _busy = true);
    final snapshot = await ref.read(ownerSnapshotProvider.future);
    final key = await ref.read(restaurantKeyProvider.future);
    final outcome = await ref
        .read(remoteMonitoringProvider)
        .publish(key, snapshot);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = switch (outcome) {
        PublishOutcome.published => 'Publié pour le suivi à distance',
        PublishOutcome.offline => 'Hors ligne : publication à la reconnexion',
        PublishOutcome.failed => 'Échec de la publication',
      };
    });
  }

  Future<void> _openRemote() async {
    final key = await ref.read(restaurantKeyProvider.future);
    final snapshot = await ref.read(remoteMonitoringProvider).fetchLatest(key);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => RemoteSnapshotDialog(snapshot: snapshot),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          key: const Key('remote-publish'),
          onPressed: _busy ? null : _publish,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('Publier'),
        ),
        OutlinedButton.icon(
          key: const Key('remote-open'),
          onPressed: _openRemote,
          icon: const Icon(Icons.phone_android),
          label: const Text('Vue propriétaire'),
        ),
        if (status != null) Text(status),
      ],
    );
  }
}

/// Ce que voit le propriétaire sur son téléphone (dernier instantané).
class RemoteSnapshotDialog extends StatelessWidget {
  const RemoteSnapshotDialog({required this.snapshot, super.key});

  final OwnerSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final p = GestiaPalette.of(context);
    return AlertDialog(
      title: Text(s == null ? 'Vue propriétaire' : s.restaurantName),
      content: SizedBox(
        width: 520,
        child: s == null
            ? const Text(
                'Aucun rapport publié pour le moment (ou pas d’accès '
                'Internet).',
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Publié le ${_time(s.publishedAt)} · données du jour'),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: s.auditIntact && s.invoiceIssues == 0
                            ? p.successBg
                            : p.dangerBg,
                        borderRadius: BorderRadius.circular(GestiaRadii.sm),
                      ),
                      child: Text(
                        s.auditIntact && s.invoiceIssues == 0
                            ? 'Journal d’audit intact (${s.auditEntries} '
                                  'entrées) · factures conformes'
                            : 'Alerte : journal d’audit ou factures altérés',
                        style: TextStyle(
                          color: s.auditIntact && s.invoiceIssues == 0
                              ? p.successFg
                              : p.dangerFg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SalesReportView(report: s.report),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    );
  }

  static String _time(DateTime utc) {
    final l = utc.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} à ${two(l.hour)}:${two(l.minute)}';
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    this.alert = false,
    super.key,
  });

  final String label;
  final String value;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: alert ? p.dangerBg : p.surface,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(GestiaRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: alert ? p.dangerFg : p.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.title, this.subtitle, this.amount, {this.alert = false});

  final String title;
  final String subtitle;
  final String amount;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: Text(
        amount,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: alert ? p.dangerFg : p.ink,
        ),
      ),
    );
  }
}

/// Histogramme simple du chiffre d'affaires par jour.
class _DayBars extends StatelessWidget {
  const _DayBars({required this.days});

  final List<DaySales> days;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final max = days.fold(0, (m, d) => d.revenueXaf > m ? d.revenueXaf : m);
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in days)
            Expanded(
              child: Tooltip(
                message: '${d.day} : ${formatXaf(d.revenueXaf)}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: max == 0 ? 2 : 2 + 110 * d.revenueXaf / max,
                        decoration: BoxDecoration(
                          color: p.brand,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        d.day.substring(8),
                        style: TextStyle(fontSize: 10, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
