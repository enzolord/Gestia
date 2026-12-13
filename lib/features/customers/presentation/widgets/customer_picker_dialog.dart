import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/customers/presentation/widgets/customer_form_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Recherche d'un client par numéro ou nom depuis la caisse, avec
/// création à la volée. Renvoie le client choisi.
class CustomerPickerDialog extends ConsumerStatefulWidget {
  const CustomerPickerDialog({super.key});

  @override
  ConsumerState<CustomerPickerDialog> createState() =>
      _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends ConsumerState<CustomerPickerDialog> {
  final _query = TextEditingController();
  String _text = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final digits = _text.replaceAll(RegExp(r'\D'), '');
    final created = await showDialog<Customer>(
      context: context,
      builder: (_) => CustomerFormDialog(
        initialPhone: PhoneNumber.normalize(_text) == null ? null : digits,
      ),
    );
    if (created != null && mounted) Navigator.of(context).pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final results = _text.trim().isEmpty
        ? const AsyncValue<List<Customer>>.data([])
        : ref.watch(customerSearchProvider(_text.trim()));
    final list = results.value ?? const <Customer>[];
    return AlertDialog(
      title: const Text('Client du ticket'),
      content: SizedBox(
        width: 400,
        height: 360,
        child: Column(
          children: [
            TextField(
              key: const Key('customer-search'),
              controller: _query,
              autofocus: true,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Numéro ou nom',
              ),
              onChanged: (v) => setState(() => _text = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Text(
                        _text.trim().isEmpty
                            ? 'Saisissez le numéro du client.'
                            : 'Aucun client trouvé.',
                      ),
                    )
                  : ListView(
                      children: [
                        for (final c in list)
                          ListTile(
                            title: Text(c.fullName),
                            subtitle: Text(
                              c.phone == null
                                  ? '—'
                                  : PhoneNumber.format(c.phone!),
                            ),
                            trailing: Text(
                              '${c.loyaltyPoints} pts · '
                              '${formatXaf(c.totalSpentXaf)}',
                            ),
                            onTap: () => Navigator.of(context).pop(c),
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
        FilledButton.icon(
          key: const Key('customer-create'),
          onPressed: _create,
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Nouveau client'),
        ),
      ],
    );
  }
}
