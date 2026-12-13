import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Création ou modification d'un client ; renvoie le client enregistré.
class CustomerFormDialog extends ConsumerStatefulWidget {
  const CustomerFormDialog({this.customer, this.initialPhone, super.key});

  /// Client à modifier ; `null` pour une création.
  final Customer? customer;
  final String? initialPhone;

  @override
  ConsumerState<CustomerFormDialog> createState() => _CustomerFormDialogState();
}

class _CustomerFormDialogState extends ConsumerState<CustomerFormDialog> {
  late final _name = TextEditingController(text: widget.customer?.fullName);
  late final _phone = TextEditingController(
    text: widget.customer?.phone ?? widget.initialPhone,
  );
  late final _notes = TextEditingController(text: widget.customer?.notes);
  bool _consent = false;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.customer == null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (PhoneNumber.normalize(_phone.text) == null) {
      setState(() => _error = 'Numéro camerounais invalide (9 chiffres).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repository = await ref.read(customerRepositoryProvider.future);
      final saved = _isNew
          ? await repository.create(
              fullName: _name.text,
              phone: _phone.text,
              notes: _notes.text,
              marketingConsent: _consent,
            )
          : await repository.update(
              widget.customer!.id,
              fullName: _name.text,
              phone: _phone.text,
              notes: _notes.text,
            );
      if (mounted) Navigator.of(context).pop(saved);
    } on CustomerException catch (e) {
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isNew ? 'Nouveau client' : 'Modifier le client'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('customer-name'),
                controller: _name,
                autofocus: _isNew,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nom'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('customer-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Téléphone',
                  prefixText: '+237 ',
                  hintText: '6 99 12 34 56',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (allergies, préférences...)',
                ),
              ),
              if (_isNew)
                CheckboxListTile(
                  key: const Key('customer-consent'),
                  contentPadding: EdgeInsets.zero,
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                  title: const Text('Accepte de recevoir nos offres'),
                  subtitle: const Text(
                    'SMS / WhatsApp promotionnels. Modifiable à tout moment.',
                  ),
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
