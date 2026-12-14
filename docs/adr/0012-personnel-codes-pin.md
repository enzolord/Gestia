# ADR 0012 : Personnel, codes PIN et réglages de l'appareil

## Statut

Accepté.

## Contexte

Les actions sensibles (avoirs, clôture Z, carte, chambres hors service) étaient attribuées à un responsable choisi dans une liste, sans authentification. Les tickets étaient rattachés au « premier caissier ». Le préfixe des tickets ne se réglait pas dans l'interface.

## Décision

- **Connexion par code PIN** : l'application s'ouvre sur un écran de verrouillage (choix du compte puis PIN). Au premier lancement, le propriétaire crée son compte et son PIN ; un propriétaire créé avant ce module reçoit son PIN à ce moment. La session vit en mémoire (`currentStaffProvider`) : un redémarrage verrouille. « Changer d'utilisateur » et le verrouillage automatique après inactivité (réglable, désactivé par défaut) reverrouillent le poste sans perdre l'état des écrans.
- **PIN haché** : PBKDF2-HMAC-SHA256, sel aléatoire de 16 octets, 20 000 itérations, comparaison en temps constant. Format `pbkdf2-sha256$itérations$sel$empreinte` dans la colonne existante `staff_members.pin_hash` : **aucune migration de schéma**. `!` reste la valeur des comptes sans PIN (femme de chambre, valet), qui ne peuvent pas se connecter. PIN de 4 à 6 chiffres, ni répétitif (`0000`) ni suite (`1234`, `9876`).
- **Verrouillage après échecs** : 5 échecs consécutifs verrouillent le compte 1 min, puis la durée double à chaque nouvel échec (plafond 1 h). Le compteur est propre à l'appareil (`local_settings`, clé `staff_pin_lockout:<id>`), donc non synchronisé. Un PIN correct ou une réinitialisation par un responsable le remet à zéro.
- **Rôles et droits** : propriétaire, gérant, caissier, serveur, cuisinier, ménage. Chaque rôle ne voit que ses modules (`AppDestination.roles`). Le propriétaire gère tous les comptes ; le gérant gère les équipes mais ni les gérants ni le propriétaire. On ne change pas son propre rôle, on ne désactive ni soi-même ni le propriétaire, qui reste unique. Les comptes sont désactivés, jamais supprimés (historique conservé).
- **Validation responsable** : `ResponsiblePicker` retient d'office le membre connecté s'il a le droit ; sinon un responsable valide sur place avec son PIN. Personne ne peut être choisi sans s'être authentifié.
- **Tickets** : `openOrder` rattache le ticket au membre connecté.
- **Préfixe des tickets** (Paramètres > Cet appareil, responsables) : une lettre puis jusqu'à 3 lettres ou chiffres. Refusé si des tickets d'un autre appareil portent déjà ce préfixe. La numérotation continue ; factures, avoirs et Z démarrent une nouvelle série, les documents émis restent intacts.
- **Audit** : création, modification (avant/après), PIN modifié (jamais le PIN), désactivation, réactivation, connexion, verrouillage après échecs et réglage de l'appareil sont inscrits au journal inaltérable.

## Conséquences

- Les tests d'interface ouvrent une session avec `signedInAs` (`test/helpers/staff_session.dart`) ou passent par l'écran de verrouillage (`signInWithPin`).
- Plusieurs propriétaires (associés) ne sont pas gérés en V1.
