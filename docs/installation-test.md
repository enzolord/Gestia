# Installer Gestia sur les appareils de test

Les fichiers sont publiés dans les [Releases GitHub](https://github.com/enzolord/Gestia/releases) (workflow `release.yml`, lancé par un tag `v*` ou à la main depuis l'onglet Actions).

| Appareil | Rôle conseillé | Fichier |
|---|---|---|
| Ordinateur Windows | Caisse principale (serveur) | `Gestia-Restaurant-windows.zip` |
| Ordinateur Mac | Caisse principale (serveur) | `Gestia-Restaurant-macos.zip` |
| Ordinateur Linux | Caisse principale (serveur) | `Gestia-Restaurant-linux.tar.gz` |
| Android | Serveur en salle | `Gestia-Restaurant-android.apk` |
| iPhone | Écran cuisine, puis patron | `Gestia-Restaurant-ios-non-signee.ipa` |
| Navigateur | Démonstration seule (pas de synchro) | `Gestia-Restaurant-web.zip` |

**Gestia Hôtel** est une application séparée : mêmes plateformes, fichiers `Gestia-Hotel-*` (ex. `Gestia-Hotel-windows.zip` pour le PC de réception, `Gestia-Hotel-android.apk` pour le ménage). Elle a sa propre base et son propre réseau local : ses appareils ne se connectent qu'entre eux, jamais à la caisse du restaurant.

Les trois appareils doivent être sur le **même Wi-Fi** (internet non nécessaire ; un partage de connexion suffit) et utiliser le **même code réseau**.

## Ordinateur (caisse)

**Windows** : décompressez le zip, lancez `gestia.exe`. Si Windows SmartScreen s'affiche : « Informations complémentaires » puis « Exécuter quand même ». Au premier lancement, autorisez Gestia sur les **réseaux privés** dans le pare-feu (ports 47600 TCP et 47601 UDP), sinon les téléphones ne verront pas la caisse.

**Mac** : décompressez, glissez `gestia.app` dans Applications, puis clic droit sur l'app et « Ouvrir » (l'app n'est pas signée). Sinon : Réglages système, Confidentialité et sécurité, « Ouvrir quand même ».

Dans Gestia, ouvrez « Réseau local » depuis la pastille d'état, choisissez le rôle **serveur** et définissez le code réseau. Notez l'adresse IP affichée.

## Android (serveur en salle)

Téléchargez `Gestia-Restaurant-android.apk` sur le téléphone, ouvrez-le et autorisez l'installation depuis cette source quand Android le demande. Dans « Réseau local », choisissez **appareil connecté** et saisissez le même code réseau. La caisse est trouvée automatiquement ; sinon, saisissez son adresse IP.

## iPhone (cuisine, patron)

Apple n'autorise pas l'installation directe d'une app non signée. Deux possibilités :

1. **Pour tester tout de suite, gratuitement** : avec [Sideloadly](https://sideloadly.io) sur l'ordinateur (Windows avec iTunes installé, ou Mac), branchez l'iPhone en USB, glissez `Gestia-Restaurant-ios-non-signee.ipa` et connectez-vous avec votre identifiant Apple. Sur l'iPhone : Réglages, Général, VPN et gestion de l'appareil, faites confiance à votre identifiant ; puis activez le **mode développeur** (Réglages, Confidentialité et sécurité). L'app reste valable **7 jours**, ensuite il faut la réinstaller.
2. **Pour une vraie diffusion** : un compte Apple Developer (99 USD par an) permet de signer l'app et de la distribuer par TestFlight. Il faut alors fournir à la CI un certificat et un profil de provisionnement (secrets GitHub, jamais dans une discussion).

Au premier lancement, acceptez l'accès au **réseau local**. La découverte automatique est limitée sur iPhone : saisissez l'**adresse IP de la caisse** dans « Réseau local ».

## Version web

`Gestia-Restaurant-web.zip` s'ouvre dans un navigateur (à servir en HTTP, par exemple `python3 -m http.server` dans le dossier décompressé). Elle garde ses données dans le navigateur mais **ne se synchronise pas** avec la caisse : le réseau local n'est pas encore disponible dans la version web. Elle sert uniquement à une démonstration.
