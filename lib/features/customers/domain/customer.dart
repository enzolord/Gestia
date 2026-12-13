import 'package:meta/meta.dart';

/// Client du restaurant (fichier clients du CRM).
@immutable
class Customer {
  const Customer({
    required this.id,
    required this.fullName,
    this.phone,
    this.notes,
    this.loyaltyPoints = 0,
  });

  final String id;
  final String fullName;
  final String? phone;
  final String? notes;
  final int loyaltyPoints;
}

/// Accès aux clients, indépendant du stockage.
abstract interface class CustomerRepository {
  Future<Customer> create({
    required String fullName,
    String? phone,
    String? notes,
  });
  Future<Customer?> findByPhone(String phone);
  Stream<List<Customer>> watchAll();
}
