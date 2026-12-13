import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/payments/domain/cameroon_phone.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_repository.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/presentation/payment_providers.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:material_ui/material_ui.dart';

/// Encaissement Orange Money / MTN MoMo d'un ticket.
///
/// Deux voies : demande envoyée sur le téléphone du client (Internet
/// requis), ou saisie de la référence du SMS quand le réseau est coupé.
/// Renvoie la transaction encaissée, ou `null`.
class MobileMoneyPaymentDialog extends ConsumerStatefulWidget {
  const MobileMoneyPaymentDialog({
    required this.orderId,
    required this.ticketNumber,
    required this.totalXaf,
    this.initialOperator = MobileMoneyOperator.orangeMoney,
    this.pollInterval = const Duration(seconds: 5),
    super.key,
  });

  final String orderId;
  final String ticketNumber;
  final int totalXaf;
  final MobileMoneyOperator initialOperator;

  /// Fréquence de consultation de l'opérateur pendant l'attente.
  final Duration pollInterval;

  @override
  ConsumerState<MobileMoneyPaymentDialog> createState() =>
      _MobileMoneyPaymentDialogState();
}

class _MobileMoneyPaymentDialogState
    extends ConsumerState<MobileMoneyPaymentDialog> {
  late MobileMoneyOperator _operator = widget.initialOperator;
  final _phone = TextEditingController();
  final _reference = TextEditingController();
  var _manual = false;
  var _busy = false;
  String? _error;
  MobileMoneyTransaction? _pending;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    _phone.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<MobileMoneyRepository> get _repository =>
      ref.read(mobileMoneyRepositoryProvider.future);

  Future<void> _run(
    Future<void> Function(MobileMoneyRepository r) action,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(await _repository);
    } on PosException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onPhoneChanged(String value) {
    final detected = CameroonPhone.operatorOf(value);
    setState(() {
      if (detected != null) _operator = detected;
    });
  }

  Future<void> _sendRequest() => _run((r) async {
    final tx = await r.requestPayment(
      widget.orderId,
      operator: _operator,
      phone: _phone.text,
    );
    if (!mounted) return;
    setState(() => _pending = tx);
    _poll = Timer.periodic(widget.pollInterval, (_) => _check(quiet: true));
  });

  Future<void> _check({bool quiet = false}) async {
    final pending = _pending;
    if (pending == null || (quiet && _busy)) return;
    await _run((r) async => _handle(await r.refresh(pending.id)));
  }

  Future<void> _cancel() async {
    final pending = _pending;
    if (pending == null) return;
    await _run((r) async => _handle(await r.cancelRequest(pending.id)));
    if (mounted && _pending == null) Navigator.of(context).pop();
  }

  void _handle(MobileMoneyTransaction tx) {
    if (!mounted) return;
    switch (tx.status) {
      case MobileMoneyStatus.pending:
        setState(() => _pending = tx);
      case MobileMoneyStatus.failed:
        _poll?.cancel();
        setState(() {
          _pending = null;
          _error = 'Paiement non abouti : ${tx.failureReason ?? 'refusé'}';
        });
      case MobileMoneyStatus.successful ||
          MobileMoneyStatus.toReconcile ||
          MobileMoneyStatus.rejected:
        _poll?.cancel();
        Navigator.of(context).pop(tx);
    }
  }

  Future<void> _confirmManually() => _run((r) async {
    final tx = await r.confirmManually(
      widget.orderId,
      operator: _operator,
      reference: _reference.text,
      phone: _phone.text,
    );
    _handle(tx);
  });

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    final manualOnly =
        ref.watch(effectiveMobileMoneyChannelProvider) ==
        MobileMoneyChannel.manual;
    if (manualOnly) _manual = true;
    return AlertDialog(
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      title: Text('Mobile Money · ${formatXaf(widget.totalXaf)}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ref.watch(mobileMoneySimulatedProvider)) ...[
              const _Notice(
                'Mode démonstration : aucun argent réel. Choisissez le mode '
                'manuel ou SasPay dans Réseau local › Paiements Mobile Money.',
                danger: true,
              ),
              const SizedBox(height: 12),
            ],
            if (pending != null)
              _Waiting(transaction: pending)
            else
              ..._form(context, manualOnly: manualOnly),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              _Notice(error, danger: true),
            ],
          ],
        ),
      ),
      actions: pending != null
          ? [
              TextButton(
                onPressed: _busy ? null : _cancel,
                child: const Text('Annuler la demande'),
              ),
              FilledButton(
                onPressed: _busy ? null : _check,
                child: const Text('Vérifier le paiement'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Retour'),
              ),
              FilledButton(
                onPressed: _busy
                    ? null
                    : _manual
                    ? _confirmManually
                    : _sendRequest,
                child: Text(
                  _manual ? 'Valider avec la référence' : 'Envoyer la demande',
                ),
              ),
            ],
    );
  }

  List<Widget> _form(BuildContext context, {required bool manualOnly}) => [
    SegmentedButton<MobileMoneyOperator>(
      segments: [
        for (final op in MobileMoneyOperator.values)
          ButtonSegment(value: op, label: Text(op.label)),
      ],
      selected: {_operator},
      onSelectionChanged: (s) => setState(() => _operator = s.single),
    ),
    const SizedBox(height: 16),
    TextField(
      key: const Key('momo-phone'),
      controller: _phone,
      autofocus: true,
      keyboardType: TextInputType.phone,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9+ ]'))],
      decoration: InputDecoration(
        labelText: _manual
            ? 'Numéro du client (facultatif)'
            : 'Numéro du client',
        prefixText: '+237 ',
        hintText: '6XX XX XX XX',
      ),
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      onChanged: _onPhoneChanged,
    ),
    if (_manual) ...[
      const SizedBox(height: 12),
      TextField(
        key: const Key('momo-reference'),
        controller: _reference,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          labelText: 'Référence de la transaction (SMS)',
        ),
      ),
      const SizedBox(height: 12),
      _Notice(
        manualOnly
            ? 'Le client paie par ${_operator.ussd} au numéro marchand du '
                  'restaurant. Vérifiez le SMS reçu sur le téléphone marchand '
                  '(montant et référence), pas seulement l’écran du client.'
            : 'Le client paie par ${_operator.ussd} au compte marchand du '
                  'restaurant, puis montre le SMS de confirmation. La '
                  'référence sera vérifiée au retour d’Internet.',
      ),
    ] else ...[
      const SizedBox(height: 12),
      _Notice(
        'Le client reçoit la demande sur son téléphone et la valide avec '
        'son code secret. Le ticket ${widget.ticketNumber} passe payé dès '
        'la confirmation.',
      ),
    ],
    if (!manualOnly)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() {
            _manual = !_manual;
            _error = null;
          }),
          child: Text(
            _manual
                ? 'Envoyer plutôt une demande au client'
                : 'Pas d’Internet ? Saisir la référence du SMS',
          ),
        ),
      ),
  ];
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.transaction});

  final MobileMoneyTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final phone = transaction.phone;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        const SizedBox.square(
          dimension: 48,
          child: CircularProgressIndicator(strokeWidth: 4),
        ),
        const SizedBox(height: 16),
        const Text(
          'En attente de validation par le client',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          [
            transaction.operator.label,
            if (phone != null) CameroonPhone.format(phone),
            if (transaction.providerReference case final ref?) 'réf. $ref',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(color: p.muted),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: danger ? p.dangerBg : p.successBg,
        borderRadius: BorderRadius.circular(GestiaRadii.sm),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: danger ? p.dangerFg : p.successFg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
