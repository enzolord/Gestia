import 'package:meta/meta.dart';

/// Ligne d'un document imprimable : libellé et montant alignés, ou texte.
@immutable
class PrintRow {
  const PrintRow(this.label, [this.value, this.emphasis = false]);

  final String label;
  final String? value;
  final bool emphasis;
}

/// Bloc titré d'un document imprimable.
@immutable
class PrintSection {
  const PrintSection(this.rows, {this.title});

  final String? title;
  final List<PrintRow> rows;
}

/// Document de caisse (rapport Z, avoir) indépendant du support : rendu en
/// ticket thermique par [ThermalLayout] ou en PDF par `PrintablePdf`.
@immutable
class PrintableDocument {
  const PrintableDocument({
    required this.title,
    required this.header,
    required this.sections,
    required this.footer,
  });

  final String title;

  /// Identité de l'établissement, centrée en tête.
  final List<String> header;
  final List<PrintSection> sections;

  /// Mentions finales (empreinte...), centrées.
  final List<String> footer;
}

/// Mise en page texte à largeur fixe (32 colonnes en 58 mm, 48 en 80 mm).
abstract final class ThermalLayout {
  static List<String> render(PrintableDocument d, {int width = 32}) {
    final out = <String>[];
    final rule = '-' * width;
    void center(String text) {
      for (final line in wrap(text, width)) {
        out.add('${' ' * ((width - line.length) ~/ 2)}$line');
      }
    }

    d.header.forEach(center);
    out.add(rule);
    center(d.title);
    for (final section in d.sections) {
      out.add(rule);
      if (section.title != null) out.add(section.title!.toUpperCase());
      for (final row in section.rows) {
        final value = row.value;
        if (value == null) {
          out.addAll(wrap(row.label, width));
          continue;
        }
        final lines = wrap(row.label, width - value.length - 1);
        out
          ..addAll(lines.take(lines.length - 1))
          ..add('${lines.last.padRight(width - value.length)}$value');
      }
    }
    out.add(rule);
    d.footer.forEach(center);
    return out;
  }

  /// Découpe [text] en lignes d'au plus [width] caractères.
  static List<String> wrap(String text, int width) {
    final w = width < 8 ? 8 : width;
    final lines = <String>[];
    var current = '';
    for (var word in text.split(' ')) {
      while (word.length > w) {
        if (current.isNotEmpty) {
          lines.add(current);
          current = '';
        }
        lines.add(word.substring(0, w));
        word = word.substring(w);
      }
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= w) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
    }
    return lines..add(current);
  }
}
