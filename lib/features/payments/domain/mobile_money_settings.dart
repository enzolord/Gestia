/// Comment cet appareil encaisse le Mobile Money.
enum MobileMoneyChannel {
  /// Opérateur simulé : démonstration et formation, aucun argent réel.
  demo('Démonstration', 'Aucun argent réel : pour former le personnel.'),

  /// Le client paie par USSD sur le compte marchand du restaurant ; la
  /// caisse saisit la référence du SMS et le gérant la vérifie à la main
  /// sur le téléphone marchand. Aucun agrégateur, aucune commission.
  manual(
    'Manuel (USSD et SMS)',
    'Le client paie sur votre numéro marchand ; vous vérifiez les SMS.',
  ),

  /// Demandes de paiement et vérifications automatiques par SasPay.
  sasPay('SasPay', 'Demande sur le téléphone du client, vérifiée par SasPay.');

  MobileMoneyChannel(this.label, this.description);

  final String label;
  final String description;
}
