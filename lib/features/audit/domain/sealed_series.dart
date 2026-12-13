import 'package:gestia/features/audit/domain/audit_chain.dart';
import 'package:meta/meta.dart';

/// Pièce scellée d'une série continue (avoir, rapport Z).
@immutable
class SealedPiece {
  const SealedPiece({
    required this.series,
    required this.sequence,
    required this.number,
    required this.content,
    required this.previousHash,
    required this.contentHash,
  });

  final String series;
  final int sequence;
  final String number;
  final String content;
  final String previousHash;
  final String contentHash;
}

/// Empreinte d'une pièce : contenu canonique + empreinte précédente.
String sealPiece(String content, String previousHash) =>
    sha256Hex('$previousHash\n$content');

/// Vérifie chaque série : numéros continus, chaînage et contenu intacts.
/// Renvoie les numéros en défaut (vide si tout est conforme).
List<String> verifySealedSeries(Iterable<SealedPiece> pieces) {
  final sorted = pieces.toList()
    ..sort(
      (a, b) => a.series == b.series
          ? a.sequence.compareTo(b.sequence)
          : a.series.compareTo(b.series),
    );
  final problems = <String>[];
  String? series;
  var expected = 1;
  var previous = genesisHash;
  for (final p in sorted) {
    if (p.series != series) {
      series = p.series;
      expected = 1;
      previous = genesisHash;
    }
    if (p.sequence != expected) {
      problems.add('${p.number} : numéro manquant avant celui-ci');
    } else if (p.previousHash != previous ||
        sealPiece(p.content, p.previousHash) != p.contentHash) {
      problems.add('${p.number} : contenu ou chaînage altéré');
    }
    expected = p.sequence + 1;
    previous = p.contentHash;
  }
  return problems;
}
