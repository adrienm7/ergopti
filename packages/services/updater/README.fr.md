<!-- packages/services/updater/README.fr.md -->

# @ergopti/updater

<!-- translates: 32ca8b6c6a57 -->

Trouve, vérifie et installe les nouvelles versions de l’application sur chaque canal de mise à jour, avec
les fichiers signés et l’ordre des versions que partagent tous les pilotes. Installé depuis npm, il dit si une
version est plus récente qu’une autre et quand chercher la suivante ; le téléchargement et l’installation restent à
l’application qui s’en sert.

## Rôle

<!-- translates: 7cc19d0456ac -->

Chaque pilote cherche à intervalles réguliers les nouvelles versions de son canal, vérifie la signature du
fichier qu’il télécharge, puis l’installe. L’installation se fait directement sur Windows et Linux
(l’AppImage, les archives et leur utilitaire natif de publication), et avec Sparkle sur macOS. Ce paquet
réunit le moteur partagé (lecture des versions publiées, sources, délais maximaux d’installation, canaux,
calendrier) et les données partagées. S’y ajoutent le moteur et les adaptateurs de chaque pilote. La fenêtre de
recherche de mises à jour, celles des nouveautés et du téléchargement et le menu À propos sont des vues. Ils
restent donc dans l’application (plan de restructuration, section 9.2).

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `updater/`
de la partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey, les sceaux des sources Windows et les bundles n’ont
pas changé. Les modifications se font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit
réécrivent.

## API publique

<!-- translates: 33928bdef3b9 -->

Le point d’entrée public est `src/common/data/version.js`, l’ordre des versions qui fait référence et que tous
les pilotes rejouent (`catalog/common/version_vectors.json`). Le calendrier des recherches de mises à jour est
défini dans `src/common/data/schedule.js`. Le moteur Lua partagé se trouve dans `src/common/engine/`, et la
partie propre à chaque pilote dans `src/<os>/engine/` et `src/<os>/adapters/`. L’utilitaire en C qui publie les
archives est dans `src/linux/native/`.

npm ne reçoit que les deux fichiers JavaScript.

## Données

<!-- translates: be743e348036 -->

`catalog/common/` contient les fichiers JSON écrits à la main, accompagnés d’un README :

- `channels.json`, les canaux de mise à jour ;
- `defaults.json` et `asset_signing.json` ;
- les versions figées des outils de publication pour Windows ;
- les bibliothèques que l’AppImage attend de la machine de destination ;
- les vecteurs de test partagés (`*_vectors.json`).

Le script qui prépare les versions sur macOS est `_generated/macos/adapters/release_stage.sh` ; le générateur de
code y écrit les expansions liées au proxy.

## Tests

<!-- translates: 8fe8d0483a58 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:version-compare-contract
```

`test:update-channels-contract`, `test:update-schedule-contract`, `test:release-install-contract` et
`test:update-asset-signature` couvrent le reste du contrat partagé. `tests/common/unit/` contient les flux,
les textes de versions et les sessions de recherche que tous les pilotes rejouent. Les tests de mise à jour
d’un pilote se trouvent encore dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: 0b80ac1a72f7 -->

- Un canal : l’ajouter à `catalog/common/channels.json`, et ses cas à
  `catalog/common/channel_vectors.json`, puis lancer `npm run gen` et
  `npm run test:update-channels-contract`.
- Une règle de version : modifier ensemble `src/common/data/version.js` et l’ordre des versions de chaque
  pilote, avec des cas dans `catalog/common/version_vectors.json`.
