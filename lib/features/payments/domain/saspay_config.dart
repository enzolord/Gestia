import 'package:meta/meta.dart';

/// Qui paie la commission SasPay sur un encaissement.
enum SasPayFeeMode {
  /// Le client paie le montant du ticket plus la commission.
  addOn('ADD_ON', 'Payée par le client (ajoutée au montant)'),

  /// Le client paie le montant exact du ticket ; la commission est retenue
  /// sur la somme reversée au restaurant.
  deducted('DEDUCTED', 'Absorbée par le restaurant (retenue)');

  SasPayFeeMode(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

/// Réglages SasPay de la caisse serveur.
///
/// La clé secrète n'est jamais écrite dans le code ni synchronisée : elle
/// est saisie dans les réglages de l'appareil et rangée dans le coffre
/// sécurisé du système (Keychain, Keystore, libsecret, DPAPI).
@immutable
class SasPayConfig {
  const SasPayConfig({
    required this.secretKey,
    required this.contactEmail,
    this.feeMode = SasPayFeeMode.deducted,
  });

  /// Clé secrète `sk_test_…` ou `sk_live_…`, de portée PAYIN de préférence.
  final String secretKey;

  /// E-mail transmis à SasPay pour le client (champ obligatoire de l'API ;
  /// la caisse ne connaît pas l'e-mail du client attablé).
  final String contactEmail;

  final SasPayFeeMode feeMode;

  static final _keyPattern = RegExp(r'^sk_(test|live)_[A-Za-z0-9_\-]{8,}$');
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  bool get isLive => secretKey.startsWith('sk_live_');

  /// Message d'erreur si la clé n'a pas le format SasPay, sinon `null`.
  static String? validateKey(String key) => _keyPattern.hasMatch(key.trim())
      ? null
      : 'Clé attendue : sk_test_… ou sk_live_…';

  static String? validateEmail(String email) =>
      _emailPattern.hasMatch(email.trim()) ? null : 'E-mail invalide.';

  /// Clé masquée pour l'affichage (`sk_live_••••abcd`).
  String get maskedKey {
    final prefix = isLive ? 'sk_live_' : 'sk_test_';
    final tail = secretKey.length > 4
        ? secretKey.substring(secretKey.length - 4)
        : '';
    return '$prefix••••$tail';
  }
}
