import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Enregistre le PDF dans `Documents/Gestia/factures` et renvoie son
/// chemin.
Future<String> saveInvoicePdf(String fileName, Uint8List bytes) async {
  final documents = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(documents.path, 'Gestia', 'factures'));
  await dir.create(recursive: true);
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
