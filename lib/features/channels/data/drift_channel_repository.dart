import 'dart:math';

import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/channels/domain/ical.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';

/// Bilan d'une importation.
class ImportOutcome {
  const ImportOutcome({
    this.created = 0,
    this.moved = 0,
    this.cancelled = 0,
    this.conflicts = const [],
  });

  final int created;
  final int moved;
  final int cancelled;

  /// Réservations du canal impossibles à placer (chambre déjà prise…).
  final List<String> conflicts;
}

/// Canaux de vente : liens iCal par chambre, importation des réservations
/// des canaux et calendrier exporté.
class DriftChannelRepository {
  DriftChannelRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
    required this._hotel,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;
  final HotelRepository _hotel;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  static final _random = Random.secure();

  // --- Configuration --------------------------------------------------------

  Stream<List<ChannelFeed>> watchFeeds() {
    final f = _db.channelFeeds;
    final r = _db.rooms;
    final query = _db.select(f).join([innerJoin(r, r.id.equalsExp(f.roomId))])
      ..where(f.deletedAt.isNull() & r.deletedAt.isNull())
      ..orderBy([OrderingTerm.asc(r.number), OrderingTerm.asc(f.channel)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          _feed(row.readTable(f), row.readTable(r).number),
      ],
    );
  }

  Future<List<ChannelFeed>> feeds() => watchFeeds().first;

  /// Relie la chambre [roomId] au canal [channel]. [importUrl] est le lien
  /// iCal fourni par le canal (facultatif : l'export seul est possible).
  Future<ChannelFeed> saveFeed({
    required String roomId,
    required ReservationSource channel,
    String? importUrl,
    String? id,
  }) async {
    final url = _cleanUrl(importUrl);
    return await _db.transaction(() async {
      final room =
          await (_db.select(_db.rooms)
                ..where((r) => r.id.equals(roomId) & r.deletedAt.isNull()))
              .getSingleOrNull();
      if (room == null) throw const HotelException('Chambre introuvable.');
      final duplicate =
          await (_db.select(_db.channelFeeds)..where(
                (f) =>
                    f.roomId.equals(roomId) &
                    f.channel.equalsValue(channel) &
                    f.deletedAt.isNull() &
                    (id == null ? const Constant(true) : f.id.equals(id).not()),
              ))
              .get();
      if (duplicate.isNotEmpty) {
        throw HotelException(
          'La chambre ${room.number} est déjà reliée à ${channel.label}.',
        );
      }
      final now = _clock.now();
      final ChannelFeedRow row;
      if (id == null) {
        row = await _db
            .into(_db.channelFeeds)
            .insertReturning(
              ChannelFeedsCompanion.insert(
                id: _ids.newId(),
                roomId: roomId,
                channel: channel,
                importUrl: Value(url),
                exportToken: _newToken(),
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
      } else {
        row = (await _feedRow(id)).copyWith(
          roomId: roomId,
          channel: channel,
          importUrl: Value(url),
          lastError: const Value(null),
          failureCount: 0,
          nextAttemptAt: const Value(null),
          updatedAt: now,
        );
        await _db.update(_db.channelFeeds).replace(row);
      }
      await _record(_db.channelFeeds, row.id, row.toJson());
      return _feed(row, room.number);
    });
  }

  /// Retire le lien ; les réservations déjà importées restent au planning.
  Future<void> removeFeed(String id) => _db.transaction(() async {
    final now = _clock.now();
    final row = (await _feedRow(id))
        .copyWith(deletedAt: Value(now), updatedAt: now);
    await _db.update(_db.channelFeeds).replace(row);
    await _record(_db.channelFeeds, id, row.toJson());
  });

  // --- Export ---------------------------------------------------------------

  /// Calendrier des nuits déjà prises dans la chambre du lien [feedId], à
  /// faire lire par le canal. Les réservations venues de ce même canal en
  /// sont exclues : le canal les connaît déjà.
  Future<String> exportCalendar(String feedId) async {
    final feed = await _feedRow(feedId);
    final room = await (_db.select(
      _db.rooms,
    )..where((r) => r.id.equals(feed.roomId))).getSingle();
    final fromFeed = {
      for (final b in await (_db.select(
        _db.channelBookings,
      )..where((b) => b.feedId.equals(feedId))).get())
        b.reservationId,
    };
    final today = StayPeriod.day(_clock.now().toLocal());
    final rows =
        await (_db.select(_db.reservations)
              ..where(
                (x) =>
                    x.roomId.equals(feed.roomId) &
                    x.deletedAt.isNull() &
                    x.departureDate.isBiggerThanValue(today) &
                    x.status.isIn([
                      for (final s in ReservationStatus.values)
                        if (s.holdsRoom) s.name,
                    ]),
              )
              ..orderBy([(x) => OrderingTerm.asc(x.arrivalDate)]))
            .get();
    return Ical.write(
      productId: '-//Gestia//Gestia Hotel//FR',
      calendarName: 'Gestia chambre ${room.number}',
      stamp: _clock.now(),
      events: [
        for (final x in rows)
          if (!fromFeed.contains(x.id))
            IcalEvent(
              uid: '${x.id}@gestia',
              stay: StayPeriod(x.arrivalDate, x.departureDate),
              summary: 'Indisponible',
            ),
      ],
    );
  }

  // --- Import ---------------------------------------------------------------

  /// Applique le calendrier [events] du canal au planning de la chambre.
  Future<ImportOutcome> applyImport(
    String feedId,
    List<IcalEvent> events,
  ) async {
    final feed = await _feedRow(feedId);
    final channel = feed.channel;
    final links = await (_db.select(
      _db.channelBookings,
    )..where((b) => b.feedId.equals(feedId) & b.deletedAt.isNull())).get();
    final reservations = links.isEmpty
        ? <ReservationRow>[]
        : await (_db.select(_db.reservations)..where(
                (x) => x.id.isIn([for (final l in links) l.reservationId]),
              ))
              .get();
    final byId = {for (final x in reservations) x.id: x};
    final imported = [
      for (final l in links)
        if (byId[l.reservationId] case final x?)
          ImportedBooking(
            externalUid: l.externalUid,
            reservationId: x.id,
            stay: StayPeriod(x.arrivalDate, x.departureDate),
            status: x.status,
          ),
    ];
    final actions = ChannelSyncPlanner.plan(
      events: events,
      imported: imported,
      today: _clock.now().toLocal(),
    );
    var created = 0;
    var moved = 0;
    var cancelled = 0;
    final conflicts = <String>[];
    for (final action in actions) {
      try {
        switch (action) {
          case CreateBooking(:final event):
            await _db.transaction(() async {
              final r = await _hotel.createReservation(
                ReservationDraft(
                  roomId: feed.roomId,
                  guestName: _guestName(event, channel),
                  stay: event.stay,
                  source: channel,
                  notes: 'Importée de ${channel.label} (${event.uid})',
                ),
              );
              await _link(feedId, event.uid, r.id);
            });
            created++;
          case MoveBooking(:final booking, :final event):
            final x = byId[booking.reservationId]!;
            await _hotel.updateReservation(
              x.id,
              ReservationDraft(
                roomId: x.roomId,
                guestName: x.guestName,
                guestPhone: x.guestPhone,
                stay: event.stay,
                adults: x.adults,
                children: x.children,
                source: x.source,
                nightlyRateXaf: x.nightlyRateXaf,
                notes: x.notes,
              ),
            );
            moved++;
          case CancelBooking(:final booking):
            await _hotel.cancelReservation(
              booking.reservationId,
              reason: 'Annulée sur ${channel.label}',
            );
            cancelled++;
        }
      } on HotelException catch (e) {
        conflicts.add(e.message);
      }
    }
    return ImportOutcome(
      created: created,
      moved: moved,
      cancelled: cancelled,
      conflicts: conflicts,
    );
  }

  /// Note le résultat d'une tentative de synchronisation et planifie la
  /// suivante (intervalle normal, ou attente croissante après un échec).
  ///
  /// Un [error] non [transient] (conflit de planning) n'allonge pas l'attente.
  Future<void> recordAttempt(
    String feedId, {
    String? error,
    bool transient = true,
  }) async {
    final now = _clock.now();
    final row = await _feedRow(feedId);
    final failed = error != null && transient;
    final failures = failed ? row.failureCount + 1 : 0;
    final updated = row.copyWith(
      lastSyncAt: failed ? Value(row.lastSyncAt) : Value(now),
      lastError: Value(error),
      failureCount: failures,
      nextAttemptAt: Value(
        now.add(
          !failed
              ? ChannelSyncSchedule.interval
              : ChannelSyncSchedule.retryDelay(failures),
        ),
      ),
    );
    // État propre à cet appareil : pas diffusé sur le réseau local.
    await _db.update(_db.channelFeeds).replace(updated);
  }

  // --- Interne --------------------------------------------------------------

  Future<void> _link(String feedId, String uid, String reservationId) async {
    final now = _clock.now();
    final row = await _db
        .into(_db.channelBookings)
        .insertReturning(
          ChannelBookingsCompanion.insert(
            id: _ids.newId(),
            feedId: feedId,
            externalUid: uid,
            reservationId: reservationId,
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _record(_db.channelBookings, row.id, row.toJson());
  }

  static String _guestName(IcalEvent event, ReservationSource channel) {
    final s = event.summary?.trim() ?? '';
    // Booking.com et Expedia n'exportent que « CLOSED - Not available ».
    final generic =
        s.isEmpty ||
        RegExp(
          'not available|closed|reserved|blocked|indisponible',
          caseSensitive: false,
        ).hasMatch(s);
    final name = generic ? 'Client ${channel.label}' : s;
    return name.length > 120 ? name.substring(0, 120) : name;
  }

  static String? _cleanUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final uri = Uri.tryParse(v.replaceFirst(RegExp('^webcal://'), 'https://'));
    if (uri == null || !uri.isAbsolute || !uri.isScheme('https')) {
      throw const HotelException(
        'Collez le lien iCal complet fourni par le canal (https://…).',
      );
    }
    return uri.toString();
  }

  static String _newToken() {
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return String.fromCharCodes([
      for (var i = 0; i < 32; i++)
        chars.codeUnitAt(_random.nextInt(chars.length)),
    ]);
  }

  Future<ChannelFeedRow> _feedRow(String id) async {
    final row = await (_db.select(
      _db.channelFeeds,
    )..where((f) => f.id.equals(id))).getSingleOrNull();
    if (row == null) throw const HotelException('Lien de canal introuvable.');
    return row;
  }

  static ChannelFeed _feed(ChannelFeedRow f, String roomNumber) => ChannelFeed(
    id: f.id,
    roomId: f.roomId,
    roomNumber: roomNumber,
    channel: f.channel,
    importUrl: f.importUrl,
    exportToken: f.exportToken,
    lastSyncAt: f.lastSyncAt,
    lastError: f.lastError,
    failureCount: f.failureCount,
    nextAttemptAt: f.nextAttemptAt,
  );

  Future<void> _record(
    TableInfo<Table, Object?> table,
    String id,
    Map<String, Object?> payload,
  ) => _outbox.record(
    table: table.actualTableName,
    entityId: id,
    operation: SyncOperation.upsert,
    payload: payload,
  );
}
