import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/data/order_settlement.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

class DriftHotelRepository implements HotelRepository {
  DriftHotelRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  /// Compteur local des numéros de réservation.
  static const reservationSequenceKey = 'hotel_reservation_sequence';

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  late final OrderSettlement _settlement = OrderSettlement(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final AuditLog _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  // --- Chambres -------------------------------------------------------------

  @override
  Future<RoomType> saveRoomType({
    required String name,
    required int nightlyRateXaf,
    required int capacity,
    String? id,
    String? description,
  }) async {
    final cleanName = _required(name, 'Le nom du type de chambre', 60);
    if (nightlyRateXaf < 0) {
      throw const HotelException('Le tarif ne peut pas être négatif.');
    }
    if (capacity < 1) {
      throw const HotelException('La capacité doit être d’au moins 1.');
    }
    return await _db.transaction(() async {
      final now = _clock.now();
      final RoomTypeRow row;
      if (id == null) {
        row = await _db
            .into(_db.roomTypes)
            .insertReturning(
              RoomTypesCompanion.insert(
                id: _ids.newId(),
                name: cleanName,
                description: Value(_blankToNull(description)),
                nightlyRateXaf: nightlyRateXaf,
                capacity: capacity,
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
      } else {
        row = (await _roomTypeRow(id)).copyWith(
          name: cleanName,
          description: Value(_blankToNull(description)),
          nightlyRateXaf: nightlyRateXaf,
          capacity: capacity,
          updatedAt: now,
        );
        await _db.update(_db.roomTypes).replace(row);
      }
      await _record(_db.roomTypes, row.id, row.toJson());
      return _roomType(row);
    });
  }

  @override
  Future<Room> saveRoom({
    required String number,
    required String roomTypeId,
    String? id,
    String? floor,
    String? notes,
  }) async {
    final cleanNumber = _required(number, 'Le numéro de chambre', 20);
    return await _db.transaction(() async {
      final type = await _roomTypeRow(roomTypeId);
      final duplicate =
          await (_db.select(_db.rooms)..where(
                (r) =>
                    r.number.equals(cleanNumber) &
                    r.deletedAt.isNull() &
                    (id == null ? const Constant(true) : r.id.equals(id).not()),
              ))
              .get();
      if (duplicate.isNotEmpty) {
        throw HotelException('La chambre $cleanNumber existe déjà.');
      }
      final now = _clock.now();
      final RoomRow row;
      if (id == null) {
        row = await _db
            .into(_db.rooms)
            .insertReturning(
              RoomsCompanion.insert(
                id: _ids.newId(),
                number: cleanNumber,
                roomTypeId: type.id,
                floor: Value(_blankToNull(floor)),
                notes: Value(_blankToNull(notes)),
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
      } else {
        row = (await _roomRow(id)).copyWith(
          number: cleanNumber,
          roomTypeId: type.id,
          floor: Value(_blankToNull(floor)),
          notes: Value(_blankToNull(notes)),
          updatedAt: now,
        );
        await _db.update(_db.rooms).replace(row);
      }
      await _record(_db.rooms, row.id, row.toJson());
      return _room(row, type);
    });
  }

  @override
  Future<void> archiveRoom(String id) => _db.transaction(() async {
    final row = await _roomRow(id);
    final today = StayPeriod.day(_clock.now());
    final upcoming =
        await (_db.select(_db.reservations)..where(
              (r) =>
                  r.roomId.equals(id) &
                  r.deletedAt.isNull() &
                  r.status.isIn(_holding) &
                  r.departureDate.isBiggerThanValue(today),
            ))
            .get();
    if (upcoming.isNotEmpty) {
      throw HotelException(
        'La chambre ${row.number} a encore ${upcoming.length} '
        'réservation(s) en cours ou à venir.',
      );
    }
    final now = _clock.now();
    final archived = row.copyWith(deletedAt: Value(now), updatedAt: now);
    await _db.update(_db.rooms).replace(archived);
    await _record(_db.rooms, id, archived.toJson());
  });

  @override
  Stream<List<RoomType>> watchRoomTypes() {
    final query = _db.select(_db.roomTypes)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.watch().map((rows) => rows.map(_roomType).toList());
  }

  @override
  Stream<List<Room>> watchRooms() {
    final query = _db.select(_db.rooms).join([
      innerJoin(
        _db.roomTypes,
        _db.roomTypes.id.equalsExp(_db.rooms.roomTypeId),
      ),
    ])..where(_db.rooms.deletedAt.isNull());
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          _room(r.readTable(_db.rooms), r.readTable(_db.roomTypes)),
      ]..sort((a, b) => _compareNumbers(a.number, b.number)),
    );
  }

  // --- Réservations ---------------------------------------------------------

  @override
  Future<Reservation> createReservation(ReservationDraft draft) =>
      _db.transaction(() async {
        final valid = await _validate(draft);
        final now = _clock.now();
        final row = await _db
            .into(_db.reservations)
            .insertReturning(
              ReservationsCompanion.insert(
                id: _ids.newId(),
                reference: await _nextReference(),
                roomId: draft.roomId,
                customerId: Value(await _customerFor(valid.name, valid.phone)),
                guestName: valid.name,
                guestPhone: Value(valid.phone),
                arrivalDate: draft.stay.arrival,
                departureDate: draft.stay.departure,
                adults: draft.adults,
                children: Value(draft.children),
                status: ReservationStatus.confirmed,
                source: draft.source,
                nightlyRateXaf: valid.rate,
                notes: Value(_blankToNull(draft.notes)),
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
        await _record(_db.reservations, row.id, row.toJson());
        return (await _load(row.id))!;
      });

  @override
  Future<Reservation> updateReservation(String id, ReservationDraft draft) =>
      _db.transaction(() async {
        final existing = await _reservationRow(id);
        final inHouse = existing.status == ReservationStatus.checkedIn;
        if (existing.status != ReservationStatus.confirmed && !inHouse) {
          throw HotelException(
            'Réservation ${existing.status.label.toLowerCase()} : '
            'elle ne peut plus être modifiée.',
          );
        }
        if (inHouse &&
            (draft.roomId != existing.roomId ||
                draft.stay.arrival != existing.arrivalDate)) {
          throw const HotelException(
            'Client en séjour : seuls le départ, le tarif, les personnes et '
            'les remarques peuvent changer.',
          );
        }
        if (inHouse &&
            draft.stay.departure.isBefore(StayPeriod.day(_clock.now()))) {
          throw const HotelException('Le départ ne peut pas être passé.');
        }
        final valid = await _validate(draft, exceptId: id);
        final updated = existing.copyWith(
          roomId: draft.roomId,
          customerId: Value(
            valid.phone == existing.guestPhone
                ? existing.customerId
                : await _customerFor(valid.name, valid.phone),
          ),
          guestName: valid.name,
          guestPhone: Value(valid.phone),
          arrivalDate: draft.stay.arrival,
          departureDate: draft.stay.departure,
          adults: draft.adults,
          children: draft.children,
          source: draft.source,
          nightlyRateXaf: valid.rate,
          notes: Value(_blankToNull(draft.notes)),
          updatedAt: _clock.now(),
        );
        await _db.update(_db.reservations).replace(updated);
        await _record(_db.reservations, id, updated.toJson());
        return (await _load(id))!;
      });

  @override
  Future<void> cancelReservation(String id, {required String reason}) {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const HotelException('Indiquez le motif de l’annulation.');
    }
    return _db.transaction(() async {
      final row = await _reservationRow(id);
      if (row.status != ReservationStatus.confirmed) {
        throw HotelException(
          'Seule une réservation confirmée peut être annulée '
          '(statut : ${row.status.label.toLowerCase()}).',
        );
      }
      final paid = await _paidXaf(id);
      await _setStatus(row, ReservationStatus.cancelled);
      await _audit.record(
        AuditAction.reservationCancelled,
        entityTable: _db.reservations.actualTableName,
        entityId: id,
        amountXaf: paid,
        reason: cleanReason,
        details: {
          'reference': row.reference,
          'guest': row.guestName,
          'arrival': row.arrivalDate.toIso8601String(),
          'departure': row.departureDate.toIso8601String(),
          'paidXaf': paid,
        },
      );
    });
  }

  @override
  Future<void> markNoShow(String id) => _db.transaction(() async {
    final row = await _reservationRow(id);
    if (row.status != ReservationStatus.confirmed) {
      throw const HotelException(
        'Seul un client attendu peut être marqué non présenté.',
      );
    }
    if (row.arrivalDate.isAfter(StayPeriod.day(_clock.now()))) {
      throw const HotelException(
        'L’arrivée n’est pas encore passée : annulez plutôt la réservation.',
      );
    }
    await _setStatus(row, ReservationStatus.noShow);
  });

  @override
  Future<void> recordPayment(
    String reservationId, {
    required PaymentMethod method,
    required int amountXaf,
    String? reference,
  }) {
    if (amountXaf <= 0) {
      throw const HotelException('Le montant doit être positif.');
    }
    if (method == PaymentMethod.loyalty || method == PaymentMethod.roomCharge) {
      throw HotelException('${method.label} : moyen refusé pour une note.');
    }
    final ref = _blankToNull(reference);
    if (ref == null &&
        (method == PaymentMethod.mtnMobileMoney ||
            method == PaymentMethod.orangeMoney)) {
      throw const HotelException(
        'Saisissez la référence de la transaction Mobile Money.',
      );
    }
    return _db.transaction(() async {
      final row = await _reservationRow(reservationId);
      if (!row.status.holdsRoom) {
        throw const HotelException(
          'Réservation close : aucun paiement ne peut y être ajouté.',
        );
      }
      final now = _clock.now();
      final payment = await _db
          .into(_db.reservationPayments)
          .insertReturning(
            ReservationPaymentsCompanion.insert(
              id: _ids.newId(),
              reservationId: reservationId,
              method: method,
              amountXaf: amountXaf,
              reference: Value(ref),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _record(_db.reservationPayments, payment.id, payment.toJson());
    });
  }

  @override
  Stream<List<Reservation>> watchReservations({
    required DateTime from,
    required DateTime to,
    bool includeInactive = false,
  }) => _summaries(
    where:
        'r.arrival_date < ? AND r.departure_date > ?'
        '${includeInactive ? '' : ' AND r.status IN ($_holdingSql)'}',
    args: [
      Variable.withDateTime(StayPeriod.day(to)),
      Variable.withDateTime(StayPeriod.day(from)),
    ],
  ).watch().map((rows) => rows.map(_fromSummary).toList());

  @override
  Stream<List<ReservationPayment>> watchPayments(String reservationId) =>
      _paymentsQuery(reservationId).watch().map(_payments);

  SimpleSelectStatement<$ReservationPaymentsTable, ReservationPaymentRow>
  _paymentsQuery(String reservationId) => _db.select(_db.reservationPayments)
    ..where((p) => p.reservationId.equals(reservationId) & p.deletedAt.isNull())
    ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]);

  static List<ReservationPayment> _payments(List<ReservationPaymentRow> rows) =>
      [
        for (final p in rows)
          ReservationPayment(
            id: p.id,
            method: p.method,
            amountXaf: p.amountXaf,
            reference: p.reference,
            createdAt: p.createdAt,
          ),
      ];

  // --- Séjour ---------------------------------------------------------------

  @override
  Future<void> checkIn(String reservationId, GuestRegistration registration) {
    final fullName = _required(registration.fullName, 'Le nom', 120);
    final nationality = _required(
      registration.nationality,
      'La nationalité',
      60,
    );
    final idNumber = _required(
      registration.idDocumentNumber,
      'Le numéro de la pièce d’identité',
      40,
    );
    return _db.transaction(() async {
      final row = await _reservationRow(reservationId);
      if (row.status != ReservationStatus.confirmed) {
        throw HotelException(
          'Arrivée impossible : réservation '
          '${row.status.label.toLowerCase()}.',
        );
      }
      final now = _clock.now();
      if (row.arrivalDate.isAfter(StayPeriod.day(now))) {
        throw const HotelException(
          'Arrivée prévue plus tard : modifiez d’abord la date d’arrivée.',
        );
      }
      // Une fiche par réservation : même identifiant sur tous les appareils.
      final card = GuestRegistrationRow(
        id: reservationId,
        reservationId: reservationId,
        fullName: fullName,
        nationality: nationality,
        birthDate: registration.birthDate == null
            ? null
            : StayPeriod.day(registration.birthDate!),
        birthPlace: _blankToNull(registration.birthPlace),
        profession: _blankToNull(registration.profession),
        residence: _blankToNull(registration.residence),
        idDocumentType: registration.idDocumentType,
        idDocumentNumber: idNumber,
        comingFrom: _blankToNull(registration.comingFrom),
        goingTo: _blankToNull(registration.goingTo),
        createdAt: now,
        updatedAt: now,
        originDeviceId: _deviceId,
      );
      await _db.into(_db.guestRegistrations).insertOnConflictUpdate(card);
      await _record(_db.guestRegistrations, card.id, card.toJson());
      final updated = row.copyWith(
        status: ReservationStatus.checkedIn,
        checkedInAt: Value(now),
        updatedAt: now,
      );
      await _db.update(_db.reservations).replace(updated);
      await _record(_db.reservations, row.id, updated.toJson());
    });
  }

  @override
  Future<void> chargeOrderToRoom(String orderId, String reservationId) =>
      _db.transaction(() async {
        final stay = await _reservationRow(reservationId);
        if (stay.status != ReservationStatus.checkedIn) {
          throw const HotelException(
            'Seul un client en séjour peut mettre un ticket sur sa chambre.',
          );
        }
        try {
          var order = await _settlement.activeOrder(orderId);
          await _settlement.ensureNoPendingMobileMoney(orderId);
          final total = await _settlement.payableTotal(orderId);
          if (order.customerId == null && stay.customerId != null) {
            // Le client du séjour gagne ses points sur le ticket.
            order = order.copyWith(
              customerId: Value(stay.customerId),
              updatedAt: _clock.now(),
            );
            await _db.update(_db.orders).replace(order);
            await _settlement.recordOrder(order);
          }
          await _settlement.settle(
            order,
            totalXaf: total,
            method: PaymentMethod.roomCharge,
            reference: stay.reference,
          );
          final now = _clock.now();
          final charge = await _db
              .into(_db.roomCharges)
              .insertReturning(
                RoomChargesCompanion.insert(
                  id: _ids.newId(),
                  reservationId: reservationId,
                  orderId: orderId,
                  amountXaf: total,
                  createdAt: now,
                  updatedAt: now,
                  originDeviceId: _deviceId,
                ),
              );
          await _record(_db.roomCharges, charge.id, charge.toJson());
        } on PosException catch (e) {
          throw HotelException(e.message);
        }
      });

  @override
  Future<void> checkOut(String reservationId) => _db.transaction(() async {
    final folio = await _loadFolio(reservationId);
    if (folio == null) throw const HotelException('Réservation introuvable.');
    if (folio.reservation.status != ReservationStatus.checkedIn) {
      throw const HotelException('Le client n’est pas en séjour.');
    }
    if (folio.balanceXaf > 0) {
      throw HotelException(
        'Note non soldée : reste ${folio.balanceXaf} FCFA à encaisser.',
      );
    }
    final row = await _reservationRow(reservationId);
    final now = _clock.now();
    final updated = row.copyWith(
      status: ReservationStatus.checkedOut,
      checkedOutAt: Value(now),
      updatedAt: now,
    );
    await _db.update(_db.reservations).replace(updated);
    await _record(_db.reservations, row.id, updated.toJson());
  });

  @override
  Stream<List<Reservation>> watchInHouse() => _summaries(
    where: 'r.status = ?',
    args: [Variable.withString(ReservationStatus.checkedIn.name)],
  ).watch().map((rows) => rows.map(_fromSummary).toList());

  @override
  Stream<Folio?> watchFolio(String reservationId) => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          _db.reservations,
          _db.reservationPayments,
          _db.roomCharges,
          _db.guestRegistrations,
          _db.orders,
        },
      )
      .watch()
      .asyncMap((_) => _loadFolio(reservationId));

  Future<Folio?> _loadFolio(String reservationId) async {
    final reservation = await _load(reservationId);
    if (reservation == null) return null;
    final c = _db.roomCharges;
    final charges =
        await (_db.select(c).join([
                innerJoin(_db.orders, _db.orders.id.equalsExp(c.orderId)),
              ])
              ..where(
                c.reservationId.equals(reservationId) & c.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(c.createdAt)]))
            .get();
    final payments = _payments(await _paymentsQuery(reservationId).get());
    final card = await (_db.select(
      _db.guestRegistrations,
    )..where((g) => g.reservationId.equals(reservationId))).getSingleOrNull();
    final n = reservation.stay.nights;
    return Folio(
      reservation: reservation,
      charges: [
        FolioCharge(
          label:
              'Hébergement chambre ${reservation.roomNumber} · $n nuit'
              '${n > 1 ? 's' : ''} × ${reservation.nightlyRateXaf} FCFA',
          amountXaf: reservation.lodgingXaf,
          date: reservation.stay.arrival,
        ),
        for (final row in charges)
          FolioCharge(
            label: 'Ticket ${row.readTable(_db.orders).ticketNumber}',
            amountXaf: row.readTable(c).amountXaf,
            date: row.readTable(c).createdAt,
            orderId: row.readTable(c).orderId,
          ),
      ],
      payments: payments,
      registration: card == null ? null : _registration(card),
    );
  }

  static GuestRegistration _registration(GuestRegistrationRow g) =>
      GuestRegistration(
        fullName: g.fullName,
        nationality: g.nationality,
        idDocumentType: g.idDocumentType,
        idDocumentNumber: g.idDocumentNumber,
        birthDate: g.birthDate,
        birthPlace: g.birthPlace,
        profession: g.profession,
        residence: g.residence,
        comingFrom: g.comingFrom,
        goingTo: g.goingTo,
      );

  // --- Interne --------------------------------------------------------------

  static final List<String> _holding = [
    for (final s in ReservationStatus.values)
      if (s.holdsRoom) s.name,
  ];

  static final String _holdingSql = _holding.map((s) => "'$s'").join(', ');

  Future<_ValidDraft> _validate(
    ReservationDraft draft, {
    String? exceptId,
  }) async {
    final name = _required(draft.guestName, 'Le nom du client', 120);
    String? phone;
    if (_blankToNull(draft.guestPhone) != null) {
      phone = PhoneNumber.normalize(draft.guestPhone!);
      if (phone == null) {
        throw const HotelException(
          'Numéro invalide : 9 chiffres commençant par 6 ou 2.',
        );
      }
    }
    if (draft.adults < 1) {
      throw const HotelException('Au moins un adulte par réservation.');
    }
    if (draft.children < 0) {
      throw const HotelException('Nombre d’enfants invalide.');
    }
    final room = await _roomRow(draft.roomId);
    final type = await _roomTypeRow(room.roomTypeId);
    final guests = draft.adults + draft.children;
    if (guests > type.capacity) {
      throw HotelException(
        'La chambre ${room.number} accueille ${type.capacity} personne(s) '
        'au plus.',
      );
    }
    final rate = draft.nightlyRateXaf ?? type.nightlyRateXaf;
    if (rate < 0) {
      throw const HotelException('Le tarif ne peut pas être négatif.');
    }
    final conflict = await _conflict(
      draft.roomId,
      draft.stay,
      exceptId: exceptId,
    );
    if (conflict != null) {
      throw HotelException(
        'Chambre ${room.number} déjà réservée du '
        '${_short(conflict.arrivalDate)} au ${_short(conflict.departureDate)} '
        '(${conflict.guestName}, ${conflict.reference}).',
      );
    }
    return _ValidDraft(name: name, phone: phone, rate: rate);
  }

  /// Réservation qui bloque déjà la chambre sur au moins une nuit.
  Future<ReservationRow?> _conflict(
    String roomId,
    StayPeriod stay, {
    String? exceptId,
  }) {
    final query = _db.select(_db.reservations)
      ..where(
        (r) =>
            r.roomId.equals(roomId) &
            r.deletedAt.isNull() &
            r.status.isIn(_holding) &
            r.arrivalDate.isSmallerThanValue(stay.departure) &
            r.departureDate.isBiggerThanValue(stay.arrival) &
            (exceptId == null
                ? const Constant(true)
                : r.id.equals(exceptId).not()),
      )
      ..limit(1);
    return query.getSingleOrNull();
  }

  /// Fiche client du CRM pour ce téléphone ; créée si elle n'existe pas.
  Future<String?> _customerFor(String name, String? phone) async {
    if (phone == null) return null;
    final existing =
        await (_db.select(_db.customers)
              ..where((c) => c.phone.equals(phone) & c.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing.id;
    final now = _clock.now();
    final created = await _db
        .into(_db.customers)
        .insertReturning(
          CustomersCompanion.insert(
            id: _ids.newId(),
            fullName: name,
            phone: Value(phone),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _record(_db.customers, created.id, created.toJson());
    return created.id;
  }

  Future<void> _setStatus(ReservationRow row, ReservationStatus status) async {
    final updated = row.copyWith(status: status, updatedAt: _clock.now());
    await _db.update(_db.reservations).replace(updated);
    await _record(_db.reservations, row.id, updated.toJson());
  }

  Future<String> _nextReference() async {
    final prefix =
        await _setting(DriftPosRepository.ticketPrefixKey) ??
        DriftPosRepository.defaultTicketPrefix;
    final sequence =
        int.parse(await _setting(reservationSequenceKey) ?? '0') + 1;
    await _db
        .into(_db.localSettings)
        .insertOnConflictUpdate(
          LocalSettingsCompanion.insert(
            key: reservationSequenceKey,
            value: '$sequence',
          ),
        );
    return 'R$prefix-${sequence.toString().padLeft(4, '0')}';
  }

  Future<String?> _setting(String key) async => (await (_db.select(
    _db.localSettings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<int> _paidXaf(String reservationId) {
    final p = _db.reservationPayments;
    final sum = p.amountXaf.sum();
    return (_db.selectOnly(p)
          ..addColumns([sum])
          ..where(p.reservationId.equals(reservationId) & p.deletedAt.isNull()))
        .map((r) => r.read(sum) ?? 0)
        .getSingle();
  }

  Selectable<QueryRow> _summaries({
    required String where,
    required List<Variable<Object>> args,
  }) => _db.customSelect(
    'SELECT r.*, rm.number AS room_number, '
    '(SELECT COALESCE(SUM(p.amount_xaf), 0) FROM reservation_payments p '
    ' WHERE p.reservation_id = r.id AND p.deleted_at IS NULL) AS paid '
    'FROM reservations r JOIN rooms rm ON rm.id = r.room_id '
    'WHERE r.deleted_at IS NULL AND $where '
    'ORDER BY r.arrival_date, rm.number',
    variables: args,
    readsFrom: {_db.reservations, _db.rooms, _db.reservationPayments},
  );

  Reservation _fromSummary(QueryRow q) {
    final r = _db.reservations.map(q.data);
    return Reservation(
      id: r.id,
      reference: r.reference,
      roomId: r.roomId,
      roomNumber: q.read<String>('room_number'),
      guestName: r.guestName,
      guestPhone: r.guestPhone,
      customerId: r.customerId,
      stay: StayPeriod(r.arrivalDate, r.departureDate),
      adults: r.adults,
      children: r.children,
      status: r.status,
      source: r.source,
      nightlyRateXaf: r.nightlyRateXaf,
      notes: r.notes,
      paidXaf: q.read<int>('paid'),
      createdAt: r.createdAt,
      checkedInAt: r.checkedInAt,
      checkedOutAt: r.checkedOutAt,
    );
  }

  Future<Reservation?> _load(String id) async {
    final rows = await _summaries(
      where: 'r.id = ?',
      args: [Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _fromSummary(rows.first);
  }

  Future<ReservationRow> _reservationRow(String id) async {
    final row = await (_db.select(
      _db.reservations,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const HotelException('Réservation introuvable.');
    return row;
  }

  Future<RoomRow> _roomRow(String id) async {
    final row = await (_db.select(
      _db.rooms,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const HotelException('Chambre introuvable.');
    return row;
  }

  Future<RoomTypeRow> _roomTypeRow(String id) async {
    final row = await (_db.select(
      _db.roomTypes,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (row == null) {
      throw const HotelException('Type de chambre introuvable.');
    }
    return row;
  }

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

  static RoomType _roomType(RoomTypeRow t) => RoomType(
    id: t.id,
    name: t.name,
    description: t.description,
    nightlyRateXaf: t.nightlyRateXaf,
    capacity: t.capacity,
  );

  static Room _room(RoomRow r, RoomTypeRow t) => Room(
    id: r.id,
    number: r.number,
    roomType: _roomType(t),
    floor: r.floor,
    notes: r.notes,
  );

  /// Tri naturel : `2` avant `10`, puis ordre alphabétique.
  static int _compareNumbers(String a, String b) {
    final na = int.tryParse(a);
    final nb = int.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    if (na != null) return -1;
    if (nb != null) return 1;
    return a.compareTo(b);
  }

  static String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  static String _required(String value, String label, int max) {
    final v = value.trim();
    if (v.isEmpty) throw HotelException('$label est obligatoire.');
    if (v.length > max) {
      throw HotelException('$label est trop long ($max caractères au plus).');
    }
    return v;
  }

  static String? _blankToNull(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

class _ValidDraft {
  const _ValidDraft({
    required this.name,
    required this.phone,
    required this.rate,
  });

  final String name;
  final String? phone;
  final int rate;
}
