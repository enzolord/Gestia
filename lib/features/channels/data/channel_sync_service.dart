import 'dart:async';

import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/channels/data/drift_channel_repository.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/channels/domain/ical.dart';
import 'package:http/http.dart' as http;

/// Téléchargement d'un calendrier iCal.
abstract interface class IcalFetcher {
  Future<String> fetch(Uri url);
}

class HttpIcalFetcher implements IcalFetcher {
  HttpIcalFetcher([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<String> fetch(Uri url) async {
    final response = await _client
        .get(url, headers: {'Accept': 'text/calendar'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw IcalFormatException(
        'Le canal a répondu ${response.statusCode} : vérifiez le lien iCal.',
      );
    }
    return response.body;
  }
}

/// Mise en ligne du calendrier exporté, pour que le canal le lise.
///
/// L'hébergement cloud n'est pas encore choisi (comme le suivi à distance) :
/// l'implémentation par défaut garde le dernier calendrier en mémoire et ne
/// fournit pas encore d'adresse publique.
abstract interface class CalendarPublisher {
  Future<void> publish(String token, String calendar);

  /// Adresse publique du calendrier, ou `null` sans hébergement.
  Uri? urlFor(String token);
}

class InMemoryCalendarPublisher implements CalendarPublisher {
  final calendars = <String, String>{};

  @override
  Future<void> publish(String token, String calendar) async {
    calendars[token] = calendar;
  }

  @override
  Uri? urlFor(String token) => null;
}

/// File de synchronisation des canaux, tolérante aux coupures : chaque lien
/// est importé quand il est dû ; un échec (pas d'Internet, lien invalide)
/// est noté et retenté plus tard avec une attente croissante, sans jamais
/// bloquer la caisse.
class ChannelSyncService {
  ChannelSyncService({
    required this.repository,
    required this.fetcher,
    required this.publisher,
    required this.clock,
  });

  final DriftChannelRepository repository;
  final IcalFetcher fetcher;
  final CalendarPublisher publisher;
  final Clock clock;

  bool _running = false;

  /// Synchronise les liens dus (ou tous si [force]). Rend le bilan par lien.
  Future<Map<String, ImportOutcome>> syncDue({bool force = false}) async {
    if (_running) return const {};
    _running = true;
    try {
      final results = <String, ImportOutcome>{};
      for (final feed in await repository.feeds()) {
        if (!force && !feed.isDue(clock.now())) continue;
        results[feed.id] = await _sync(feed);
      }
      return results;
    } finally {
      _running = false;
    }
  }

  Future<ImportOutcome> _sync(ChannelFeed feed) async {
    try {
      var outcome = const ImportOutcome();
      final url = feed.importUrl;
      if (url != null) {
        final events = Ical.parse(await fetcher.fetch(Uri.parse(url)));
        outcome = await repository.applyImport(feed.id, events);
      }
      await publisher.publish(
        feed.exportToken,
        await repository.exportCalendar(feed.id),
      );
      await repository.recordAttempt(
        feed.id,
        error: outcome.conflicts.isEmpty
            ? null
            : 'Conflit : ${outcome.conflicts.join(' · ')}',
        transient: false,
      );
      return outcome;
    } on Object catch (e) {
      await repository.recordAttempt(feed.id, error: _describe(e));
      return const ImportOutcome();
    }
  }

  static String _describe(Object e) => switch (e) {
    IcalFormatException(:final message) => message,
    TimeoutException() => 'Le canal ne répond pas (délai dépassé).',
    http.ClientException() => 'Pas de connexion Internet.',
    _ => 'Synchronisation impossible : $e',
  };
}
