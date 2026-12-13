import 'package:material_ui/material_ui.dart';

/// Couleurs de la marque, reprises des maquettes V1.
///
/// Les tons « succès » et « attente » servent aux états de synchro et aux
/// statuts de commande ; ils restent lisibles (contraste ≥ 4,5:1) sur leur
/// fond respectif, en clair comme en sombre.
@immutable
class GestiaPalette extends ThemeExtension<GestiaPalette> {
  const GestiaPalette({
    required this.brand,
    required this.brandStrong,
    required this.ink,
    required this.muted,
    required this.canvas,
    required this.surface,
    required this.border,
    required this.successBg,
    required this.successFg,
    required this.warningBg,
    required this.warningFg,
    required this.dangerBg,
    required this.dangerFg,
  });

  static const light = GestiaPalette(
    brand: Color(0xFF1F7A4D),
    brandStrong: Color(0xFF155C39),
    ink: Color(0xFF1C1F1A),
    muted: Color(0xFF5A5F56),
    canvas: Color(0xFFF6F5F2),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE4E2DC),
    successBg: Color(0xFFE3F3EA),
    successFg: Color(0xFF155C39),
    warningBg: Color(0xFFFFF1E0),
    warningFg: Color(0xFF8A4100),
    dangerBg: Color(0xFFFDE8E6),
    dangerFg: Color(0xFFA3261B),
  );

  static const dark = GestiaPalette(
    brand: Color(0xFF5CC48D),
    brandStrong: Color(0xFF8AD9AE),
    ink: Color(0xFFEDEEE9),
    muted: Color(0xFFA9AEA4),
    canvas: Color(0xFF121411),
    surface: Color(0xFF1B1E1A),
    border: Color(0xFF30342E),
    successBg: Color(0xFF173A28),
    successFg: Color(0xFF9BE3BB),
    warningBg: Color(0xFF3D2A12),
    warningFg: Color(0xFFFFC98A),
    dangerBg: Color(0xFF451A16),
    dangerFg: Color(0xFFFFB4AB),
  );

  final Color brand;
  final Color brandStrong;
  final Color ink;
  final Color muted;
  final Color canvas;
  final Color surface;
  final Color border;
  final Color successBg;
  final Color successFg;
  final Color warningBg;
  final Color warningFg;
  final Color dangerBg;
  final Color dangerFg;

  /// Palette du thème courant (claire par défaut).
  static GestiaPalette of(BuildContext context) =>
      Theme.of(context).extension<GestiaPalette>() ?? light;

  @override
  GestiaPalette copyWith({Color? brand}) => brand == null
      ? this
      : GestiaPalette(
          brand: brand,
          brandStrong: brandStrong,
          ink: ink,
          muted: muted,
          canvas: canvas,
          surface: surface,
          border: border,
          successBg: successBg,
          successFg: successFg,
          warningBg: warningBg,
          warningFg: warningFg,
          dangerBg: dangerBg,
          dangerFg: dangerFg,
        );

  @override
  GestiaPalette lerp(GestiaPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return GestiaPalette(
      brand: l(brand, other.brand),
      brandStrong: l(brandStrong, other.brandStrong),
      ink: l(ink, other.ink),
      muted: l(muted, other.muted),
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      border: l(border, other.border),
      successBg: l(successBg, other.successBg),
      successFg: l(successFg, other.successFg),
      warningBg: l(warningBg, other.warningBg),
      warningFg: l(warningFg, other.warningFg),
      dangerBg: l(dangerBg, other.dangerBg),
      dangerFg: l(dangerFg, other.dangerFg),
    );
  }
}

/// Rayons et espacements communs.
abstract final class GestiaRadii {
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
}

/// Thème Gestia : police Inter embarquée (aucun téléchargement, marche hors
/// ligne), cibles tactiles d'au moins 48 px, surfaces plates bordées plutôt
/// qu'ombrées, pour rester lisible sur les écrans d'entrée de gamme.
abstract final class GestiaTheme {
  static const fontFamily = 'Inter';

  static ThemeData light() => _build(GestiaPalette.light, Brightness.light);

  static ThemeData dark() => _build(GestiaPalette.dark, Brightness.dark);

  static ThemeData _build(GestiaPalette p, Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: GestiaPalette.light.brand,
          brightness: brightness,
        ).copyWith(
          primary: p.brand,
          onPrimary: brightness == Brightness.light
              ? Colors.white
              : const Color(0xFF06210F),
          surface: p.surface,
          onSurface: p.ink,
          onSurfaceVariant: p.muted,
          outline: p.border,
          outlineVariant: p.border,
          error: p.dangerFg,
          surfaceContainerLowest: p.canvas,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GestiaRadii.md),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: p.canvas,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [p],
    );
    const buttonText = TextStyle(
      fontFamily: fontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    return base.copyWith(
      textTheme: base.textTheme
          .apply(fontFamily: fontFamily, bodyColor: p.ink, displayColor: p.ink)
          .copyWith(
            bodySmall: base.textTheme.bodySmall?.copyWith(
              fontFamily: fontFamily,
              color: p.muted,
              fontSize: 13,
            ),
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: -0.3,
        ),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.md),
          side: BorderSide(color: p.border),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(64, 52),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              foregroundColor: p.brand,
              shape: shape,
              textStyle: buttonText,
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => BorderSide(
                  color: states.contains(WidgetState.disabled)
                      ? p.border
                      : p.brand,
                  width: 2,
                ),
              ),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: p.brand,
          textStyle: buttonText.copyWith(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GestiaRadii.sm),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GestiaRadii.sm),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surface,
        selectedColor: p.ink,
        secondarySelectedColor: p.ink,
        checkmarkColor: p.canvas,
        side: BorderSide(color: p.border),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.ink,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.canvas,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
        ),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: buttonText.copyWith(fontSize: 15),
          selectedBackgroundColor: p.successBg,
          selectedForegroundColor: p.successFg,
          side: BorderSide(color: p.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
          borderSide: BorderSide(color: p.brand, width: 2),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.lg),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: p.ink,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(GestiaRadii.lg),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ink,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.canvas,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.surface,
        indicatorColor: p.successBg,
        selectedIconTheme: IconThemeData(color: p.successFg),
        unselectedIconTheme: IconThemeData(color: p.muted),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: p.successFg,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.muted,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.successBg,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? p.successFg
                : p.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? p.successFg
                : p.muted,
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        selectedColor: p.successFg,
        selectedTileColor: p.successBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GestiaRadii.sm),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: p.ink,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          color: p.canvas,
        ),
      ),
    );
  }
}
