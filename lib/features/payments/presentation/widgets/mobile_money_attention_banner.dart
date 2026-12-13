import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/presentation/payment_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Signale les paiements Mobile Money à vérifier auprès des opérateurs
/// (références saisies hors ligne) et ceux qu'un opérateur a refusés.
class MobileMoneyAttentionBanner extends ConsumerStatefulWidget {
  const MobileMoneyAttentionBanner({super.key});

  @override
  ConsumerState<MobileMoneyAttentionBanner> createState() =>
      _MobileMoneyAttentionBannerState();
}

class _MobileMoneyAttentionBannerState
    extends ConsumerState<MobileMoneyAttentionBanner> {
  var _busy = false;

  Future<void> _verify() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (ref.read(effectiveMobileMoneyChannelProvider) !=
          MobileMoneyChannel.manual) {
        final repository = await ref.read(mobileMoneyRepositoryProvider.future);
        final report = await repository.reconcile();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              [
                '${report.confirmed} confirmé(s)',
                if (report.rejected > 0) '${report.rejected} refusé(s)',
                if (report.unreachable > 0)
                  '${report.unreachable} non vérifié(s), réseau indisponible',
              ].join(' · '),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    // Ce qu'aucun opérateur n'a pu confirmer se contrôle à la main.
    final remaining = (ref.read(mobileMoneyAttentionProvider).value ?? [])
        .where((t) => t.status == MobileMoneyStatus.toReconcile);
    if (remaining.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (_) => const MobileMoneyReviewDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(mobileMoneyAttentionProvider).value ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    final rejected = items
        .where((t) => t.status == MobileMoneyStatus.rejected)
        .length;
    final toCheck = items.length - rejected;
    final p = GestiaPalette.of(context);
    final danger = rejected > 0;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: danger ? p.dangerBg : p.warningBg,
        borderRadius: BorderRadius.circular(GestiaRadii.sm),
      ),
      child: Row(
        children: [
          Icon(
            danger ? Icons.error_outline : Icons.phone_android,
            size: 20,
            color: danger ? p.dangerFg : p.warningFg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              [
                if (toCheck > 0) '$toCheck paiement(s) Mobile Money à vérifier',
                if (rejected > 0) '$rejected refusé(s) par l’opérateur',
              ].join(' · '),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: danger ? p.dangerFg : p.warningFg,
              ),
            ),
          ),
          if (toCheck > 0)
            TextButton(
              onPressed: _busy ? null : _verify,
              child: const Text('Vérifier'),
            ),
        ],
      ),
    );
  }
}

/// Contrôle à la main des références saisies : le gérant compare chaque
/// ligne aux SMS reçus sur le téléphone marchand.
class MobileMoneyReviewDialog extends ConsumerWidget {
  const MobileMoneyReviewDialog({super.key});

  Future<void> _resolve(
    BuildContext context,
    WidgetRef ref,
    MobileMoneyTransaction tx, {
    required bool received,
  }) async {
    final repository = await ref.read(mobileMoneyRepositoryProvider.future);
    await repository.verifyByHand(tx.id, received: received);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = (ref.watch(mobileMoneyAttentionProvider).value ?? const [])
        .where((t) => t.status == MobileMoneyStatus.toReconcile)
        .toList();
    return AlertDialog(
      title: const Text('Paiements Mobile Money à vérifier'),
      content: SizedBox(
        width: 520,
        child: items.isEmpty
            ? const Text('Tout est vérifié.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Cherchez chaque référence dans les SMS du téléphone '
                    'marchand et vérifiez le montant.',
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final tx in items)
                          ListTile(
                            key: Key('momo-review-${tx.id}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${tx.providerReference} · '
                              '${formatXaf(tx.amountXaf)}',
                            ),
                            subtitle: Text(
                              '${tx.operator.label} · '
                              '${_time(tx.createdAt.toLocal())}',
                            ),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: () => _resolve(
                                    context,
                                    ref,
                                    tx,
                                    received: false,
                                  ),
                                  child: const Text('Pas reçu'),
                                ),
                                FilledButton(
                                  onPressed: () => _resolve(
                                    context,
                                    ref,
                                    tx,
                                    received: true,
                                  ),
                                  child: const Text('Reçu'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    );
  }

  static String _time(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }
}
