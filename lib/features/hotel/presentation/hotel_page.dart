import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/channels/presentation/channels_tab.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/room_planning.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:gestia/features/hotel/presentation/widgets/reservation_dialog.dart';
import 'package:gestia/features/hotel/presentation/widgets/reservation_sheet.dart';
import 'package:gestia/features/hotel/presentation/widgets/room_dialogs.dart';
import 'package:gestia/features/housekeeping/presentation/housekeeping_tab.dart';
import 'package:material_ui/material_ui.dart';

/// Module hôtel : planning des chambres, réservations, ménage et parc de
/// chambres.
class HotelPage extends StatelessWidget {
  const HotelPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 5,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Planning'),
              Tab(text: 'Réservations'),
              Tab(text: 'Ménage'),
              Tab(text: 'Chambres'),
              Tab(text: 'Canaux'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                PlanningTab(),
                ReservationsTab(),
                HousekeepingTab(),
                RoomsTab(),
                ChannelsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _newReservationButton(BuildContext context) =>
    FloatingActionButton.extended(
      heroTag: null,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => const ReservationDialog(),
      ),
      icon: const Icon(Icons.add),
      label: const Text('Réservation'),
    );

// --- Planning ----------------------------------------------------------------

/// Grille chambres × nuits : touchez une case libre pour réserver, un
/// séjour pour voir son détail.
class PlanningTab extends ConsumerWidget {
  const PlanningTab({super.key});

  static const days = 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = ref.watch(planningStartProvider);
    final rooms = ref.watch(roomsProvider);
    final reservations = ref.watch(
      reservationsProvider(DateWindow(start, days)),
    );
    return rooms.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erreur : $e')),
      data: (rooms) {
        if (rooms.isEmpty) return const _NoRooms();
        final rows = buildPlanning(
          rooms: rooms,
          reservations: reservations.value ?? const [],
          from: start,
          days: days,
        );
        return Scaffold(
          floatingActionButton: _newReservationButton(context),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PlanningToolbar(start: start, rows: rows),
              Expanded(
                child: _PlanningGrid(start: start, rows: rows),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NoRooms extends StatelessWidget {
  const _NoRooms();

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.hotel_outlined,
    title: 'Aucune chambre pour le moment.',
    message:
        'Créez vos types de chambres et leurs tarifs, puis vos chambres, '
        'dans l’onglet Chambres.',
    action: FilledButton.icon(
      onPressed: () => DefaultTabController.of(context).animateTo(3),
      icon: const Icon(Icons.arrow_forward),
      label: const Text('Configurer les chambres'),
    ),
  );
}

class _PlanningToolbar extends ConsumerWidget {
  const _PlanningToolbar({required this.start, required this.rows});

  final DateTime start;
  final List<PlanningRow> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(planningStartProvider.notifier);
    final p = GestiaPalette.of(context);
    final rate = (occupancyRate(rows) * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          IconButton(
            tooltip: 'Semaine précédente',
            onPressed: () => notifier.shift(-7),
            icon: const Icon(Icons.chevron_left),
          ),
          TextButton(
            onPressed: notifier.today,
            child: const Text('Aujourd’hui'),
          ),
          IconButton(
            tooltip: 'Semaine suivante',
            onPressed: () => notifier.shift(7),
            icon: const Icon(Icons.chevron_right),
          ),
          const SizedBox(width: 8),
          Text(
            'Occupation sur ${PlanningTab.days} nuits : $rate %',
            style: TextStyle(color: p.muted, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _PlanningGrid extends StatelessWidget {
  const _PlanningGrid({required this.start, required this.rows});

  final DateTime start;
  final List<PlanningRow> rows;

  static const _roomWidth = 96.0;
  static const _cellWidth = 64.0;
  static const _rowHeight = 48.0;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final dates = [
      for (var i = 0; i < PlanningTab.days; i++) start.add(Duration(days: i)),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 96),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(width: _roomWidth),
                for (final d in dates)
                  SizedBox(
                    width: _cellWidth,
                    child: Column(
                      children: [
                        Text(
                          formatWeekday(d),
                          style: TextStyle(fontSize: 11, color: p.muted),
                        ),
                        Text(
                          formatDay(d),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            for (final row in rows)
              Row(
                children: [
                  SizedBox(
                    width: _roomWidth,
                    height: _rowHeight,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          row.room.number,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          row.room.roomType.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                  for (final (i, cell) in row.cells.indexed)
                    _Cell(room: row.room, night: dates[i], cell: cell),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.room, required this.night, required this.cell});

  final Room room;
  final DateTime night;
  final PlanningCell? cell;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final cell = this.cell;
    final reservation = cell?.reservation;
    final inHouse = reservation?.status == ReservationStatus.checkedIn;
    return SizedBox(
      width: _PlanningGrid._cellWidth,
      height: _PlanningGrid._rowHeight,
      child: Padding(
        padding: EdgeInsets.only(
          top: 4,
          bottom: 4,
          left: cell?.isArrival ?? true ? 2 : 0,
        ),
        child: Material(
          color: reservation == null
              ? p.surface
              : (inHouse ? p.brand : p.successBg),
          shape: RoundedRectangleBorder(
            side: reservation == null
                ? BorderSide(color: p.border)
                : BorderSide.none,
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(
                cell?.isArrival ?? true ? GestiaRadii.sm : 0,
              ),
              right: Radius.circular(reservation == null ? GestiaRadii.sm : 0),
            ),
          ),
          child: InkWell(
            onTap: reservation == null
                ? () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        ReservationDialog(roomId: room.id, arrival: night),
                  )
                : () => ReservationSheet.show(context, reservation),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: cell != null && cell.isArrival
                    ? Text(
                        reservation!.guestName,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: inHouse
                              ? Theme.of(context).colorScheme.onPrimary
                              : p.successFg,
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --- Réservations ------------------------------------------------------------

/// Réservations en cours et à venir (30 jours), arrivées du jour en tête.
class ReservationsTab extends ConsumerWidget {
  const ReservationsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = ref.watch(planningStartProvider);
    final reservations = ref.watch(reservationsProvider(DateWindow(start, 30)));
    return Scaffold(
      floatingActionButton: _newReservationButton(context),
      body: reservations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (list) => list.isEmpty
            ? const EmptyState(
                icon: Icons.event_available_outlined,
                title: 'Aucune réservation sur les 30 prochains jours.',
                message:
                    'Touchez une case libre du planning ou le bouton '
                    'Réservation pour en créer une.',
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      for (final r in list) _ReservationCard(reservation: r),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _ReservationCard extends StatelessWidget {
  const _ReservationCard({required this.reservation});

  final Reservation reservation;

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    final p = GestiaPalette.of(context);
    return Card(
      child: ListTile(
        onTap: () => ReservationSheet.show(context, r),
        leading: CircleAvatar(
          backgroundColor: p.successBg,
          foregroundColor: p.successFg,
          child: Text(r.roomNumber, style: const TextStyle(fontSize: 13)),
        ),
        title: Text(
          r.guestName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('${formatStay(r)} · ${r.status.label}'),
        trailing: Text(
          r.balanceXaf > 0 ? 'Reste ${formatXaf(r.balanceXaf)}' : 'Payé',
          style: TextStyle(
            color: r.balanceXaf > 0 ? p.warningFg : p.successFg,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

// --- Chambres ----------------------------------------------------------------

/// Types de chambres (tarifs) et chambres.
class RoomsTab extends ConsumerWidget {
  const RoomsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = ref.watch(roomTypesProvider).value ?? const <RoomType>[];
    final rooms = ref.watch(roomsProvider).value ?? const <Room>[];
    final p = GestiaPalette.of(context);
    return Scaffold(
      floatingActionButton: types.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const RoomDialog(),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Chambre'),
            ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Types et tarifs',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const RoomTypeDialog(),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Type de chambre'),
                  ),
                ],
              ),
              if (types.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Commencez par un type de chambre (ex. Standard, '
                    '15 000 FCFA la nuit).',
                    style: TextStyle(color: p.muted),
                  ),
                ),
              for (final t in types)
                Card(
                  child: ListTile(
                    title: Text(t.name),
                    subtitle: Text(
                      '${formatXaf(t.nightlyRateXaf)} / nuit · '
                      '${t.capacity} pers. · '
                      '${rooms.where((r) => r.roomType.id == t.id).length} '
                      'chambre(s)',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => RoomTypeDialog(roomType: t),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Chambres (${rooms.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              for (final r in rooms)
                Card(
                  child: ListTile(
                    title: Text('Chambre ${r.number}'),
                    subtitle: Text(
                      [
                        r.roomType.name,
                        if (r.floor != null) r.floor!,
                        if (r.notes != null) r.notes!,
                      ].join(' · '),
                    ),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => RoomDialog(room: r),
                    ),
                    trailing: IconButton(
                      tooltip: 'Retirer la chambre',
                      icon: const Icon(Icons.archive_outlined),
                      onPressed: () => runHotelAction(
                        context,
                        ref,
                        (repo) => repo.archiveRoom(r.id),
                        success: 'Chambre ${r.number} retirée.',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
