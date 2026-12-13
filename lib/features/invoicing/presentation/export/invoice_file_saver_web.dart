import 'dart:typed_data';

/// Version web : l'enregistrement de fichiers n'est pas encore pris en
/// charge (l'application installée l'est).
Future<String> saveInvoicePdf(String fileName, Uint8List bytes) =>
    throw UnsupportedError(
      'Export PDF disponible dans l’application installée (Android, '
      'Windows, macOS, Linux).',
    );
