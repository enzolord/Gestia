import 'dart:typed_data';

/// Commandes ESC/POS minimales, comprises par la quasi-totalité des
/// imprimantes thermiques de caisse (USB, Bluetooth, réseau).
///
/// Le texte est réduit en ASCII (accents retirés) : la table de caractères
/// varie d'un modèle à l'autre et l'ASCII s'imprime partout. Le transport
/// vers l'imprimante (Bluetooth, USB, IP:9100) se branche à part.
abstract final class EscPosEncoder {
  static const _esc = 0x1B;
  static const _gs = 0x1D;

  static Uint8List encode(List<String> lines, {int feedLines = 4}) {
    final bytes = BytesBuilder()..add([_esc, 0x40]); // Initialisation.
    for (final line in lines) {
      bytes
        ..add(toAscii(line).codeUnits)
        ..addByte(0x0A);
    }
    bytes
      ..add([_esc, 0x64, feedLines]) // Avance papier.
      ..add([_gs, 0x56, 0x42, 0x00]); // Coupe partielle.
    return bytes.toBytes();
  }

  static const _folding = {
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'á': 'a',
    'ç': 'c',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'í': 'i',
    'ô': 'o',
    'ö': 'o',
    'ó': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ú': 'u',
    'ÿ': 'y',
    'ñ': 'n',
    'œ': 'oe',
    'æ': 'ae',
    'À': 'A',
    'Â': 'A',
    'Ç': 'C',
    'É': 'E',
    'È': 'E',
    'Ê': 'E',
    'Î': 'I',
    'Ô': 'O',
    'Ù': 'U',
    'Û': 'U',
    'Œ': 'OE',
    '’': "'",
    '‘': "'",
    '«': '"',
    '»': '"',
    '–': '-',
    '—': '-',
    '°': 'o',
    ' ': ' ',
    ' ': ' ',
  };

  /// Texte sans accents ni caractères hors ASCII imprimable.
  static String toAscii(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final folded = _folding[char];
      if (folded != null) {
        out.write(folded);
      } else if (rune >= 0x20 && rune < 0x7F) {
        out.write(char);
      } else {
        out.write('?');
      }
    }
    return out.toString();
  }
}
