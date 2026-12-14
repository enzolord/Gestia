import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/domain/messaging.dart';

/// File d'attente des SMS / WhatsApp, propre à l'appareil.
///
/// Un message est d'abord écrit en base (fonctionne hors ligne), puis
/// envoyé par [dispatch] dès que le fournisseur répond. Un message
/// promotionnel exige le consentement marketing du client.
class MessageOutbox {
  MessageOutbox({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
    this.maxAttempts = 5,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  /// Au-delà, un message en échec passagère est abandonné.
  final int maxAttempts;

  Future<OutboundMessage> enqueue({
    required String customerId,
    required MessageChannel channel,
    required MessagePurpose purpose,
    required String body,
  }) async {
    final text = body.trim();
    if (text.isEmpty) {
      throw const MessagingException('Le message est vide.');
    }
    if (text.length > 1000) {
      throw const MessagingException('Message trop long (1000 caractères).');
    }
    return await _db.transaction(() async {
      final customer =
          await (_db.select(_db.customers)
                ..where((c) => c.id.equals(customerId) & c.deletedAt.isNull()))
              .getSingleOrNull();
      if (customer == null) {
        throw const MessagingException('Client introuvable.');
      }
      final phone = customer.phone;
      if (phone == null) {
        throw const MessagingException('Ce client n’a pas de numéro.');
      }
      if (purpose == MessagePurpose.marketing && !customer.marketingConsent) {
        throw const MessagingException(
          'Ce client n’a pas accepté de recevoir des offres.',
        );
      }
      final now = _clock.now();
      final row = await _db
          .into(_db.outboundMessages)
          .insertReturning(
            OutboundMessagesCompanion.insert(
              id: _ids.newId(),
              customerId: customerId,
              channel: channel,
              purpose: purpose,
              phone: phone,
              body: text,
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      return _toDomain(row);
    });
  }

  /// Envoie les messages en attente, du plus ancien au plus récent.
  ///
  /// S'arrête au premier échec passager (fournisseur injoignable) : les
  /// messages restants attendent le prochain passage.
  ///
  /// Un seul passage à la fois : un appel pendant un envoi en cours attend
  /// et reçoit le même bilan, sans envoyer deux fois le même message.
  Future<DispatchReport> dispatch(MessagingProvider provider) {
    final running = _running;
    if (running != null) return running;
    final run = _dispatch(provider).whenComplete(() => _running = null);
    return _running = run;
  }

  Future<DispatchReport>? _running;

  Future<DispatchReport> _dispatch(MessagingProvider provider) async {
    final pending =
        await (_db.select(_db.outboundMessages)
              ..where(
                (m) =>
                    m.status.equals(MessageStatus.queued.name) &
                    m.deletedAt.isNull(),
              )
              ..orderBy([(m) => OrderingTerm.asc(m.createdAt)]))
            .get();
    var sent = 0;
    var failed = 0;
    for (final (i, m) in pending.indexed) {
      ProviderResult result;
      try {
        result = await provider.send(
          channel: m.channel,
          to: m.phone,
          body: m.body,
        );
      } on Object catch (e) {
        result = ProviderResult.failed('$e');
      }
      final now = _clock.now();
      final attempts = m.attempts + 1;
      if (result.isSent) {
        sent++;
        await _db
            .update(_db.outboundMessages)
            .replace(
              m.copyWith(
                status: MessageStatus.sent,
                attempts: attempts,
                providerMessageId: Value(result.providerMessageId),
                lastError: const Value(null),
                sentAt: Value(now),
                updatedAt: now,
              ),
            );
        continue;
      }
      final giveUp = !result.retryable || attempts >= maxAttempts;
      if (giveUp) failed++;
      await _db
          .update(_db.outboundMessages)
          .replace(
            m.copyWith(
              status: giveUp ? MessageStatus.failed : MessageStatus.queued,
              attempts: attempts,
              lastError: Value(result.error),
              updatedAt: now,
            ),
          );
      if (!giveUp) {
        return DispatchReport(
          sent: sent,
          failed: failed,
          remaining: pending.length - i,
        );
      }
    }
    return DispatchReport(sent: sent, failed: failed);
  }

  /// Remet en file un message en échec (crédit rechargé, réglages
  /// corrigés...). Le compteur d'essais repart de zéro.
  Future<void> retry(String id) async {
    await (_db.update(_db.outboundMessages)..where(
          (m) =>
              m.id.equals(id) &
              m.status.equals(MessageStatus.failed.name) &
              m.deletedAt.isNull(),
        ))
        .write(
          OutboundMessagesCompanion(
            status: const Value(MessageStatus.queued),
            attempts: const Value(0),
            updatedAt: Value(_clock.now()),
          ),
        );
  }

  /// Remet en file tous les messages en échec ; renvoie leur nombre.
  Future<int> retryAllFailed() async {
    return await (_db.update(_db.outboundMessages)..where(
          (m) =>
              m.status.equals(MessageStatus.failed.name) & m.deletedAt.isNull(),
        ))
        .write(
          OutboundMessagesCompanion(
            status: const Value(MessageStatus.queued),
            attempts: const Value(0),
            updatedAt: Value(_clock.now()),
          ),
        );
  }

  /// Nombre de messages en échec définitif.
  Stream<int> watchFailedCount() => _watchCount(MessageStatus.failed);

  /// Nombre de messages en attente d'envoi.
  Stream<int> watchPendingCount() => _watchCount(MessageStatus.queued);

  Stream<int> _watchCount(MessageStatus status) {
    final t = _db.outboundMessages;
    final count = t.id.count();
    return (_db.selectOnly(t)
          ..addColumns([count])
          ..where(t.status.equals(status.name) & t.deletedAt.isNull()))
        .map((r) => r.read(count) ?? 0)
        .watchSingle();
  }

  Stream<List<OutboundMessage>> watchForCustomer(String customerId) {
    final query = _db.select(_db.outboundMessages)
      ..where((m) => m.customerId.equals(customerId) & m.deletedAt.isNull())
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]);
    return query.watch().map((rows) => rows.map(_toDomain).toList());
  }

  static OutboundMessage _toDomain(OutboundMessageRow m) => OutboundMessage(
    id: m.id,
    customerId: m.customerId,
    channel: m.channel,
    purpose: m.purpose,
    phone: m.phone,
    body: m.body,
    status: m.status,
    attempts: m.attempts,
    createdAt: m.createdAt,
    lastError: m.lastError,
    sentAt: m.sentAt,
  );
}
