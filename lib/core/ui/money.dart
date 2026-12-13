/// Formate un montant XAF : `6500` → `6 500 FCFA`.
String formatXaf(int amount, {bool withCurrency = true}) {
  final digits = amount.abs().toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  final sign = amount < 0 ? '-' : '';
  return withCurrency ? '$sign$grouped FCFA' : '$sign$grouped';
}
