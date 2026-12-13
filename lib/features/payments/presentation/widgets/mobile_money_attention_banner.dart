import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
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

  Future<void> _reconcile() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
              onPressed: _busy ? null : _reconcile,
              child: const Text('Vérifier'),
            ),
        ],
      ),
    );
  }
}
