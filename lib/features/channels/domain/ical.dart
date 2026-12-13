import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:meta/meta.dart';

/// Séjour bloqué dans un calendrier iCalendar (RFC 5545), tel qu'échangé
/// avec Booking.com, Expedia ou Airbnb : un événement par réservation, en
/// dates entières (arrivée incluse, départ exclu).
@immutable
class IcalEvent {
  const IcalEvent({required this.uid, required this.stay, this.summary});

  /// Identifiant stable de l'événement chez le canal.
  final String uid;
  final StayPeriod stay;
  final String? summary;

  @override
  bool operator ==(Object other) =>
      other is IcalEvent &&
      other.uid == uid &&
      other.stay == stay &&
      other.summary == summary;

  @override
  int get hashCode => Object.hash(uid, stay, summary);

  @override
  String toString() => 'IcalEvent($uid, $stay, $summary)';
}

class IcalFormatException implements Exception {
  const IcalFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Lecture et écriture des calendriers iCal de disponibilité.
abstract final class Ical {
  /// Événements du calendrier [source].
  ///
  /// Les événements annulés (`STATUS:CANCELLED`) ou sans date sont ignorés.
  /// Un événement sans `DTEND` dure une nuit.
  static List<IcalEvent> parse(String source) {
    final lines = _unfold(source);
    if (!lines.any((l) => l.toUpperCase() == 'BEGIN:VCALENDAR')) {
      throw const IcalFormatException('Ce lien ne renvoie pas un calendrier.');
    }
    final events = <IcalEvent>[];
    Map<String, (String, String)>? current;
    for (final line in lines) {
      final upper = line.toUpperCase();
      if (upper == 'BEGIN:VEVENT') {
        current = {};
      } else if (upper == 'END:VEVENT') {
        final event = current == null ? null : _toEvent(current);
        if (event != null) events.add(event);
        current = null;
      } else if (current != null) {
        final colon = line.indexOf(':');
        if (colon <= 0) continue;
        final head = line.substring(0, colon);
        final semi = head.indexOf(';');
        final name = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
        final params = semi < 0 ? '' : head.substring(semi + 1);
        current[name] = (params, line.substring(colon + 1));
      }
    }
    return events;
  }

  /// Calendrier des nuits occupées par [events], pour l'export vers un canal.
  static String write({
    required String productId,
    required String calendarName,
    required List<IcalEvent> events,
    required DateTime stamp,
  }) {
    final out = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:${_escape(productId)}',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:${_escape(calendarName)}',
      for (final e in events) ...[
        'BEGIN:VEVENT',
        'UID:${_escape(e.uid)}',
        'DTSTAMP:${_dateTime(stamp)}',
        'DTSTART;VALUE=DATE:${_date(e.stay.arrival)}',
        'DTEND;VALUE=DATE:${_date(e.stay.departure)}',
        'SUMMARY:${_escape(e.summary ?? 'Indisponible')}',
        'TRANSP:OPAQUE',
        'END:VEVENT',
      ],
      'END:VCALENDAR',
    ];
    return '${out.map(_fold).join('\r\n')}\r\n';
  }

  static IcalEvent? _toEvent(Map<String, (String, String)> props) {
    final uid = props['UID']?.$2.trim();
    final start = props['DTSTART'];
    if (uid == null || uid.isEmpty || start == null) return null;
    if (props['STATUS']?.$2.trim().toUpperCase() == 'CANCELLED') return null;
    final arrival = _parseDate(start.$2);
    final end = props['DTEND'];
    var departure = end == null
        ? arrival.add(const Duration(days: 1))
        : _parseDate(end.$2);
    if (!departure.isAfter(arrival)) {
      departure = arrival.add(const Duration(days: 1));
    }
    final summary = props['SUMMARY']?.$2;
    return IcalEvent(
      uid: _unescape(uid),
      stay: StayPeriod(arrival, departure),
      summary: summary == null ? null : _unescape(summary.trim()),
    );
  }

  /// `20261224` ou `20261224T140000Z` : seul le jour compte.
  static DateTime _parseDate(String value) {
    final v = value.trim();
    final match = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(v);
    if (match == null) {
      throw IcalFormatException('Date iCal illisible : $v');
    }
    return DateTime.utc(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  /// Recolle les lignes repliées (une ligne qui commence par un espace ou
  /// une tabulation continue la précédente).
  static List<String> _unfold(String source) {
    final lines = <String>[];
    for (final raw in source.split(RegExp(r'\r?\n'))) {
      if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
        lines.last += raw.substring(1);
      } else if (raw.isNotEmpty) {
        lines.add(raw);
      }
    }
    return lines;
  }

  /// Replie les lignes à 75 octets (RFC 5545 §3.1).
  static String _fold(String line) {
    final runes = line.runes.toList();
    final out = StringBuffer();
    var width = 0;
    for (final r in runes) {
      final bytes = r < 0x80
          ? 1
          : r < 0x800
          ? 2
          : r < 0x10000
          ? 3
          : 4;
      if (width + bytes > 75) {
        out.write('\r\n ');
        width = 1;
      }
      out.writeCharCode(r);
      width += bytes;
    }
    return out.toString();
  }

  static String _escape(String v) => v
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\n', r'\n');

  static String _unescape(String v) => v.replaceAllMapped(
    RegExp(r'\\([\\;,nN])'),
    (m) => m[1]!.toLowerCase() == 'n' ? '\n' : m[1]!,
  );

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}${_two(d.month)}${_two(d.day)}';

  static String _dateTime(DateTime t) {
    final u = t.toUtc();
    return '${_date(u)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
  }
}
