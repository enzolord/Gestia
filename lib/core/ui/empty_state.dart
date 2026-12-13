import 'package:gestia/app/theme.dart';
import 'package:material_ui/material_ui.dart';

/// État vide commun : pictogramme dans une pastille, titre, explication et
/// action éventuelle. Utilisé partout où une liste ou un écran est vide,
/// pour que l'utilisateur sache toujours quoi faire ensuite.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.badge,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  /// Petite étiquette au-dessus du titre (ex. « Bientôt disponible »).
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final message = this.message;
    final badge = this.badge;
    final action = this.action;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: p.successBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 34, color: p.successFg),
              ),
              const SizedBox(height: 16),
              if (badge != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.warningBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      color: p.warningFg,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: 15, height: 1.4),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 20), action],
            ],
          ),
        ),
      ),
    );
  }
}
