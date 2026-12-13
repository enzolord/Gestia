import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/domain/customer.dart';

final customerRepositoryProvider = FutureProvider<CustomerRepository>((
  ref,
) async {
  return DriftCustomerRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final customersProvider = StreamProvider<List<Customer>>((ref) async* {
  final repository = await ref.watch(customerRepositoryProvider.future);
  yield* repository.watchAll();
});
