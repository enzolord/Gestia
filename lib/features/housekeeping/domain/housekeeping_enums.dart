/// État de ménage d'une chambre.
///
/// L'occupation (libre ou occupée) se déduit des réservations ; cet état
/// dit seulement si la chambre peut être vendue. Une chambre libre et
/// prête est « libre » sur le tableau du ménage.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum RoomStatus {
  /// Propre et contrôlée : peut accueillir un client.
  ready,

  /// À nettoyer (départ d'un client, recouche, retour de maintenance).
  dirty,

  /// Une femme de chambre est en train de la nettoyer.
  cleaning,

  /// Hors service (panne, travaux) : ne doit pas être vendue. Motif
  /// obligatoire, inscrit au journal d'audit.
  outOfService;

  String get label => switch (this) {
    ready => 'Prête',
    dirty => 'Sale',
    cleaning => 'En nettoyage',
    outOfService => 'Hors service',
  };
}

/// Nature d'une tâche de ménage.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum HousekeepingTaskKind {
  /// Nettoyage complet après le départ d'un client.
  departure,

  /// Recouche : chambre occupée, client qui reste.
  stayOver,

  /// Grand ménage ou remise en état (retour de maintenance).
  deepClean;

  String get label => switch (this) {
    departure => 'Départ',
    stayOver => 'Recouche',
    deepClean => 'Grand ménage',
  };
}

/// Avancement d'une tâche de ménage.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum HousekeepingTaskStatus {
  pending,
  inProgress,
  done,
  cancelled;

  /// Vrai tant que la tâche reste à faire ou en cours.
  bool get isOpen => this == pending || this == inProgress;

  String get label => switch (this) {
    pending => 'À faire',
    inProgress => 'En cours',
    done => 'Terminée',
    cancelled => 'Annulée',
  };
}
