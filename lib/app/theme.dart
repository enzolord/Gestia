import 'package:material_ui/material_ui.dart';

abstract final class GestiaTheme {
  static const _seed = Color(0xFF0B7A4B);

  static ThemeData light() =>
      ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed));

  static ThemeData dark() => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ),
  );
}
