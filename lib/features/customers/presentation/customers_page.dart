import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

class CustomersPage extends ConsumerWidget {
  const CustomersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = ref.watch(customersProvider);
    return customers.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Erreur : $error')),
      data: (list) => list.isEmpty
          ? const Center(child: Text('Aucun client pour le moment.'))
          : ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => ListTile(
                title: Text(list[i].fullName),
                subtitle: list[i].phone == null ? null : Text(list[i].phone!),
                trailing: Text('${list[i].loyaltyPoints} pts'),
              ),
            ),
    );
  }
}
