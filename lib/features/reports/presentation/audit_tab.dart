import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/reports/presentation/reports_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Journal d'audit et état de la chaîne d'empreintes.
class AuditTab extends ConsumerWidget {
  const AuditTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final verification = ref.watch(auditVerificationProvider).value;
    final entries = ref.watch(auditEntriesProvider).value ?? const [];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (verification != null)
          Container(
            key: const Key('audit-status'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: verification.isIntact ? p.successBg : p.dangerBg,
              borderRadius: BorderRadius.circular(GestiaRadii.md),
            ),
            child: Row(
              children: [
                Icon(
                  verification.isIntact ? Icons.verified : Icons.gpp_bad,
                  color: verification.isIntact ? p.successFg : p.dangerFg,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    verification.isIntact
                        ? 'Journal intact : ${verification.entryCount} '
                              'entrée(s) vérifiée(s).'
                        : 'Journal altéré : '
                              '${verification.breaks.join(' ; ')}',
                    style: TextStyle(
                      color: verification.isIntact ? p.successFg : p.dangerFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          const EmptyState(
            icon: Icons.verified_user_outlined,
            title: 'Aucune action sensible enregistrée.',
            message:
                'Annulations, remises et factures apparaîtront ici, '
                'scellées et impossibles à modifier.',
          ),
        for (final e in entries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_outline),
            title: Text(
              e.action.label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                _time(e.createdAt),
                ?_ticket(e.details),
                ?e.reason,
                '#${e.sequence} · ${e.hash.substring(0, 10)}',
              ].join(' · '),
            ),
            trailing: e.amountXaf == null
                ? null
                : Text(
                    formatXaf(e.amountXaf!),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
      ],
    );
  }

  static String? _ticket(String details) {
    final json = jsonDecode(details) as Map<String, dynamic>;
    final number = json['number'] ?? json['ticketNumber'];
    return number == null ? null : '$number';
  }

  static String _time(DateTime utc) {
    final l = utc.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }
}
