/// Avancement d'une ligne de commande en cuisine.
enum KitchenStatus {
  pending,
  preparing,
  ready,
  served;

  /// Étape suivante, `null` une fois servie.
  KitchenStatus? get next => this == served ? null : values[index + 1];

  /// Étape précédente (correction d'une erreur de saisie), `null` au début.
  KitchenStatus? get previous => this == pending ? null : values[index - 1];

  /// Encore à l'écran de la cuisine.
  bool get isOnBoard => this != served;
}
