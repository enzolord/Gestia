import 'package:gestia/features/menu/domain/menu.dart';

/// Gestion de la carte, indépendante du stockage.
///
/// Toute écriture exige un membre du personnel autorisé (`staffId`) :
/// responsables pour le contenu et les prix, caisse et cuisine en plus pour
/// les ruptures. Chaque écriture va dans la base locale et dans le journal
/// de synchronisation, dans une même transaction ; les changements de prix
/// et les retraits d'articles sont inscrits au journal d'audit.
///
/// Rien n'est supprimé : un élément retiré reçoit `deletedAt`, et les
/// tickets passés gardent leur copie du nom et du prix.
abstract interface class MenuRepository {
  /// Carte complète (catégories, articles, groupes d'options), en direct.
  Stream<MenuCatalog> watchCatalog();

  // --- Catégories ----------------------------------------------------------

  Future<String> createCategory(String name, {required String staffId});

  Future<void> renameCategory(
    String id,
    String name, {
    required String staffId,
  });

  /// Monte ([delta] < 0) ou descend ([delta] > 0) la catégorie d'un cran.
  Future<void> moveCategory(String id, int delta, {required String staffId});

  /// Retire une catégorie. Refusé si elle contient encore des articles,
  /// sauf avec [withItems] : ses articles sont alors retirés aussi.
  /// Renvoie le nombre d'articles retirés.
  Future<int> archiveCategory(
    String id, {
    required String staffId,
    bool withItems = false,
  });

  // --- Articles ------------------------------------------------------------

  /// Crée ([MenuItemDraft.id] nul) ou modifie un article, ses variantes et
  /// ses groupes d'options. Renvoie l'identifiant de l'article.
  Future<String> saveItem(MenuItemDraft draft, {required String staffId});

  /// Copie un article (variantes, options et fiche technique comprises).
  Future<String> duplicateItem(String id, {required String staffId});

  /// Met en rupture ou remet en vente un article.
  Future<void> setItemAvailability(
    String id, {
    required bool available,
    required String staffId,
  });

  Future<void> setVariantAvailability(
    String variantId, {
    required bool available,
    required String staffId,
  });

  Future<void> setOptionAvailability(
    String optionId, {
    required bool available,
    required String staffId,
  });

  /// Monte ou descend l'article d'un cran dans sa catégorie.
  Future<void> moveItem(String id, int delta, {required String staffId});

  /// Retire un article de la carte (journal d'audit).
  Future<void> archiveItem(String id, {required String staffId});

  // --- Options -------------------------------------------------------------

  Future<String> saveOptionGroup(
    OptionGroupDraft draft, {
    required String staffId,
  });

  /// Retire un groupe d'options et le détache des articles.
  Future<void> archiveOptionGroup(String id, {required String staffId});

  // --- Import --------------------------------------------------------------

  /// Importe une carte collée (voir `MenuImportParser`) : crée les
  /// catégories et articles manquants, met à jour le prix des articles
  /// existants (même nom dans la même catégorie).
  Future<MenuImportResult> importMenu(String text, {required String staffId});
}
