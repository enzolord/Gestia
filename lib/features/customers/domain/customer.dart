import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:meta/meta.dart';

/// Client du restaurant (fichier clients du CRM), identifié par son
/// numéro de téléphone.
@immutable
class Customer {
  const Customer({
    required this.id,
    required this.fullName,
    this.phone,
    this.notes,
    this.loyaltyPoints = 0,
    this.marketingConsent = false,
    this.consentUpdatedAt,
    this.visitCount = 0,
    this.totalSpentXaf = 0,
    this.lastVisitAt,
  });

  final String id;
  final String fullName;

  /// Format E.164 (`+2376XXXXXXXX`).
  final String? phone;
  final String? notes;

  /// Solde de points (somme du journal).
  final int loyaltyPoints;

  /// Accord pour les messages promotionnels.
  final bool marketingConsent;
  final DateTime? consentUpdatedAt;

  /// Tickets payés et montant cumulé.
  final int visitCount;
  final int totalSpentXaf;
  final DateTime? lastVisitAt;
}

/// Ticket de l'historique d'achats d'un client.
@immutable
class CustomerTicket {
  const CustomerTicket({
    required this.orderId,
    required this.ticketNumber,
    required this.status,
    required this.totalXaf,
    required this.createdAt,
    this.closedAt,
  });

  final String orderId;
  final String ticketNumber;
  final OrderStatus status;
  final int totalXaf;
  final DateTime createdAt;
  final DateTime? closedAt;
}

/// Règle du fichier clients non respectée. Le message s'affiche tel quel.
@immutable
class CustomerException implements Exception {
  const CustomerException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Accès aux clients, indépendant du stockage.
abstract interface class CustomerRepository {
  /// Crée un client. Le numéro est normalisé (+237) et doit être unique.
  Future<Customer> create({
    required String fullName,
    required String phone,
    String? notes,
    bool marketingConsent = false,
  });

  Future<Customer> update(
    String id, {
    required String fullName,
    required String phone,
    String? notes,
  });

  /// Enregistre l'accord (ou le retrait) du client pour le marketing.
  Future<void> setMarketingConsent(String id, {required bool consent});

  /// Recherche par numéro, quelle que soit la façon de le saisir.
  Future<Customer?> findByPhone(String phone);
  Future<Customer?> findById(String id);

  /// Tous les clients, filtrés par nom ou numéro si [query] est donné.
  Stream<List<Customer>> watchAll({String query = ''});
  Stream<Customer?> watchCustomer(String id);
  Stream<List<CustomerTicket>> watchTickets(String customerId);
  Stream<List<LoyaltyEntry>> watchLoyalty(String customerId);
}
