import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/reports/domain/hotel_report.dart';
import 'package:gestia/features/reports/domain/sales_report.dart';
import 'package:gestia/features/reports/presentation/report_widgets.dart';
import 'package:gestia/features/reports/presentation/reports_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Indicateurs hôteliers du propriétaire : occupation, ADR, RevPAR,
/// production par canal et encaissements de la réception.
class HotelReportTab extends ConsumerStatefulWidget {
  const HotelReportTab({super.key});

  @override
  ConsumerState<HotelReportTab> createState() => _HotelReportTabState();
}

class _HotelReportTabState extends ConsumerState<HotelReportTab> {
  ReportPeriod _period = ReportPeriod.today;

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(hotelReportProvider(_period));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<ReportPeriod>(
            segments: [
              for (final p in ReportPeriod.values)
                ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
        ),
        const SizedBox(height: 16),
        switch (report) {
          AsyncData(:final value) => HotelReportView(report: value),
          AsyncError(:final error) => Text('Erreur : $error'),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ],
    );
  }
}

class HotelReportView extends StatelessWidget {
  const HotelReportView({required this.report, super.key});

  final HotelReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    if (r.availableRoomNights == 0 && r.collections.isEmpty) {
      return const Text(
        'Aucune chambre sur la période : créez vos chambres dans le module '
        'Hôtel pour suivre l’occupation.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ReportKpi(
              key: const Key('kpi-occupancy'),
              label: 'Taux d’occupation',
              value: formatPercent(r.occupancy),
            ),
            ReportKpi(
              key: const Key('kpi-adr'),
              label: 'Prix moyen / nuit (ADR)',
              value: formatXaf(r.adrXaf),
            ),
            ReportKpi(
              key: const Key('kpi-revpar'),
              label: 'RevPAR',
              value: formatXaf(r.revParXaf),
            ),
            ReportKpi(
              label: 'Revenu hébergement',
              value: formatXaf(r.roomRevenueXaf),
            ),
            ReportKpi(
              label: 'Nuitées vendues',
              value: '${r.soldRoomNights} / ${r.availableRoomNights}',
            ),
            ReportKpi(
              label: 'Annulations · non présentés',
              value: '${r.cancelledCount} · ${r.noShowCount}',
              alert: r.cancelledCount + r.noShowCount > 0,
            ),
          ],
        ),
        if (r.byNight.length > 1) ...[
          const ReportSectionTitle('Occupation par nuit'),
          _OccupancyBars(nights: r.byNight),
        ],
        const ReportSectionTitle('Revenu par canal'),
        if (r.byChannel.isEmpty) const Text('Aucune nuitée vendue.'),
        for (final c in r.byChannel)
          ReportRow(
            c.label,
            '${c.reservations} réservation(s) · ${c.roomNights} nuitée(s) · '
            '${formatPercent(r.roomRevenueXaf == 0 ? 0 : c.revenueXaf / r.roomRevenueXaf)}',
            formatXaf(c.revenueXaf),
          ),
        const ReportSectionTitle('Encaissements de la réception'),
        if (r.collections.isEmpty) const Text('Aucun encaissement.'),
        for (final c in r.collections)
          ReportRow(c.label, '${c.count} paiement(s)', formatXaf(c.amountXaf)),
        if (r.collections.length > 1)
          ReportRow('Total', '', formatXaf(r.collectedXaf)),
      ],
    );
  }
}

/// Pourcentage arrondi à l'unité, « 67 % ».
String formatPercent(double ratio) => '${(ratio * 100).round()} %';

class _OccupancyBars extends StatelessWidget {
  const _OccupancyBars({required this.nights});

  final List<HotelNight> nights;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    String two(int v) => v.toString().padLeft(2, '0');
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final n in nights)
            Expanded(
              child: Tooltip(
                message:
                    '${two(n.night.day)}/${two(n.night.month)} : '
                    '${n.soldRooms}/${n.availableRooms} chambres '
                    '(${formatPercent(n.occupancy)})',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: 2 + 110 * n.occupancy,
                        decoration: BoxDecoration(
                          color: p.brand,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        two(n.night.day),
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
