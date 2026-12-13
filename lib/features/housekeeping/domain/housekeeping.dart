import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:meta/meta.dart';

/// Occupation d'une chambre un jour donné, déduite des réservations.
enum RoomOccupancy {
  /// Aucun client en séjour.
  vacant,

  /// Un client est arrivé et n'est pas encore parti.
  occupied;

  String get label => switch (this) {
    vacant => 'Libre',
    occupied => 'Occupée',
  };
}

/// État de ménage effectif d'une chambre.
///
/// Un départ (réservation passée « partie ») enregistré après le dernier
/// changement d'état rend la chambre sale, sans écriture : l'état reste
/// juste même si le départ est saisi sur un autre appareil, hors ligne.
/// Une chambre hors service le reste jusqu'à sa remise en service.
RoomStatus effectiveRoomStatus({
  required RoomStatus? recorded,
  required DateTime? recordedAt,
  required DateTime? lastCheckoutAt,
}) {
  if (recorded == RoomStatus.outOfService) return RoomStatus.outOfService;
  if (lastCheckoutAt != null &&
      (recordedAt == null || lastCheckoutAt.isAfter(recordedAt))) {
    return RoomStatus.dirty;
  }
  return recorded ?? RoomStatus.ready;
}

/// Changements d'état permis à la main (hors service : voir
/// [HousekeepingRepository.setOutOfService]).
bool canChangeStatus(RoomStatus from, RoomStatus to) {
  if (from == to) return false;
  if (from == RoomStatus.outOfService || to == RoomStatus.outOfService) {
    return false;
  }
  return true;
}

/// Une ligne du tableau du ménage : une chambre et son état du jour.
@immutable
class RoomBoardEntry {
  const RoomBoardEntry({
    required this.roomId,
    required this.roomNumber,
    required this.roomTypeName,
    required this.status,
    required this.occupancy,
    this.floor,
    this.arrivalToday = false,
    this.departureToday = false,
    this.statusReason,
    this.openTaskId,
  });

  final String roomId;
  final String roomNumber;
  final String roomTypeName;
  final String? floor;
  final RoomStatus status;
  final RoomOccupancy occupancy;

  /// Un client est attendu aujourd'hui : chambre à préparer en priorité.
  final bool arrivalToday;

  /// Le client en séjour part aujourd'hui.
  final bool departureToday;

  /// Motif de la mise hors service.
  final String? statusReason;

  /// Tâche de ménage ouverte (à faire ou en cours) du jour.
  final String? openTaskId;

  /// Libre, propre et contrôlée : peut être attribuée à un client.
  bool get isAvailable =>
      status == RoomStatus.ready && occupancy == RoomOccupancy.vacant;

  /// Libellé court affiché sur le tableau : « Libre » pour une chambre
  /// vide et prête, sinon l'état de ménage.
  String get label => isAvailable ? 'Libre' : status.label;
}

/// Tâche de ménage d'une chambre pour un jour.
@immutable
class HousekeepingTask {
  const HousekeepingTask({
    required this.id,
    required this.roomId,
    required this.roomNumber,
    required this.day,
    required this.kind,
    required this.status,
    this.floor,
    this.assignedStaffId,
    this.assignedStaffName,
    this.notes,
    this.startedAt,
    this.finishedAt,
    this.arrivalToday = false,
  });

  final String id;
  final String roomId;
  final String roomNumber;
  final String? floor;

  /// Jour de travail, à minuit UTC (comme les dates de séjour).
  final DateTime day;
  final HousekeepingTaskKind kind;
  final HousekeepingTaskStatus status;
  final String? assignedStaffId;
  final String? assignedStaffName;

  /// Remarques de la femme de chambre (objet oublié, panne, linge manquant).
  final String? notes;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// Un client arrive aujourd'hui dans cette chambre : à faire en premier.
  final bool arrivalToday;
}

/// Ordre de travail : en cours, puis arrivées du jour, départs, recouches,
/// puis par numéro de chambre ; les tâches closes en dernier.
int compareTasks(HousekeepingTask a, HousekeepingTask b) {
  int rank(HousekeepingTask t) => switch (t.status) {
    HousekeepingTaskStatus.inProgress => 0,
    HousekeepingTaskStatus.pending => t.arrivalToday ? 1 : 2,
    HousekeepingTaskStatus.done => 3,
    HousekeepingTaskStatus.cancelled => 4,
  };
  final byRank = rank(a).compareTo(rank(b));
  if (byRank != 0) return byRank;
  final byKind = a.kind.index.compareTo(b.kind.index);
  if (byKind != 0) return byKind;
  return compareRoomNumbers(a.roomNumber, b.roomNumber);
}

/// Tri naturel des numéros : `2` avant `10`, puis ordre alphabétique.
int compareRoomNumbers(String a, String b) {
  final na = int.tryParse(a);
  final nb = int.tryParse(b);
  if (na != null && nb != null) return na.compareTo(nb);
  if (na != null) return -1;
  if (nb != null) return 1;
  return a.compareTo(b);
}

/// Erreur métier du ménage. Le message s'affiche tel quel.
@immutable
class HousekeepingException implements Exception {
  const HousekeepingException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class HousekeepingRepository {
  /// Tableau des chambres actives pour le jour [day].
  Stream<List<RoomBoardEntry>> watchBoard(DateTime day);

  /// Change l'état de ménage (sale, en nettoyage, prête).
  Future<void> setStatus(String roomId, RoomStatus status);

  /// Met la chambre hors service. Motif obligatoire ; réservé aux
  /// responsables ; inscrit au journal d'audit.
  Future<void> setOutOfService(
    String roomId, {
    required String reason,
    required String staffId,
  });

  /// Remet la chambre en service : elle repasse « sale » et une tâche de
  /// grand ménage est créée pour le jour [day]. Inscrit au journal d'audit.
  Future<void> returnToService(
    String roomId, {
    required String staffId,
    required DateTime day,
  });

  /// Prépare les tâches du jour : un nettoyage de départ pour chaque
  /// chambre sale, une recouche pour chaque chambre occupée qui ne part
  /// pas. N'ajoute rien pour une chambre qui a déjà une tâche ce jour-là.
  /// Renvoie le nombre de tâches créées.
  Future<int> planDay(DateTime day);

  /// Ajoute une tâche à la main.
  Future<HousekeepingTask> createTask(
    String roomId, {
    required DateTime day,
    required HousekeepingTaskKind kind,
    String? assignedStaffId,
    String? notes,
  });

  /// Attribue la tâche à une femme de chambre (`null` : à personne).
  Future<void> assignTask(String taskId, String? staffId);

  /// Commence la tâche : la chambre passe « en nettoyage ». Sans
  /// attribution, la tâche revient à [staffId].
  Future<void> startTask(String taskId, {String? staffId});

  /// Termine la tâche : la chambre passe « prête ».
  Future<void> finishTask(String taskId, {String? notes});

  Future<void> cancelTask(String taskId);

  /// Tâches du jour, dans l'ordre de travail ; celles de [staffId] et
  /// celles attribuées à personne si [staffId] est donné.
  Stream<List<HousekeepingTask>> watchTasks(DateTime day, {String? staffId});
}
