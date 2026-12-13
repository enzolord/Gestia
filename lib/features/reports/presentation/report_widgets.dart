import 'package:gestia/app/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Briques communes des rapports du propriétaire.

/// Chiffre clé encadré.
class ReportKpi extends StatelessWidget {
  const ReportKpi({
    required this.label,
    required this.value,
    this.alert = false,
    super.key,
  });

  final String label;
  final String value;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: alert ? p.dangerBg : p.surface,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(GestiaRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: alert ? p.dangerFg : p.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Titre de section.
class ReportSectionTitle extends StatelessWidget {
  const ReportSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

/// Ligne libellé, détail, montant.
class ReportRow extends StatelessWidget {
  const ReportRow(
    this.title,
    this.subtitle,
    this.amount, {
    this.alert = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final String amount;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: Text(
        amount,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: alert ? p.dangerFg : p.ink,
        ),
      ),
    );
  }
}
