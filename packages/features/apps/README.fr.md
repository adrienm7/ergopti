<!-- packages/features/apps/README.fr.md -->

# @ergopti/apps

<!-- translates: 48eee3916b5b -->

App Cloner et Encryptor, ainsi que la façon dont l’application liste, choisit, ouvre et exclut les autres
applications de l’ordinateur.

## Rôle

<!-- translates: 9a6f7a884f0a -->

- **App Cloner** crée une deuxième copie d’une application, avec son propre nom, sa propre icône et, quand
  l’application le permet, ses propres données.
- **Encryptor** chiffre un fichier avec un mot de passe, et le déchiffre. Un fichier chiffré sur un système
  s’ouvre sur les deux autres.
- **Le choix d’une application** : les listes proposées pour « ouvrir une application » et pour les applications
  que l’utilisateur exclut d’une fonction.
- **Les applications protégées** : les gestionnaires de mots de passe et leurs semblables, dont le texte n’est
  jamais lu.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `apps/` de la
partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent. Les menus et les fenêtres
restent dans l’application, sous `apps/ui/`.

## API publique

<!-- translates: a7fc7b64a709 -->

Le point d’entrée public est `catalog/common/app_cloner/families.json`, qui dit comment App Cloner isole chaque
famille d’applications. `src/common/engine/` contient les règles que partagent macOS et Linux. Chaque système a son
propre App Cloner et son propre Encryptor : deux petites applications sur macOS (`src/macos/*.app`), et
`cloner_core` et `encryptor_core` dans `src/windows/` et `src/linux/`.

## Données

<!-- translates: d8f5933c2b63 -->

`catalog/common/` contient les fichiers écrits à la main :

- `app_cloner/families.json`, les familles d’applications ;
- `encryptor/format.json`, la structure d’un fichier chiffré ;
- `secure_apps.json`, les applications protégées ;
- `linux_app_identities.json`, les autres noms d’une application Linux.

`_generated/engine/` contient la forme Lua des deux derniers. La commande
`node tools/codegen/app/codegen-secure-apps.cjs` l’écrit ; elle ne se modifie jamais à la main.
Il contient aussi les règles de la liste des programmes, dont la source est dans le catalogue des actions.

## Tests

<!-- translates: deb91051a403 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:app-cloner-families
npm run test:encryptor-shared-vectors
npm run test:secure-apps-single-source
```

`tests/common/unit/encryptor/vectors.json` contient les fichiers chiffrés que chaque système doit savoir lire. Les
autres scripts `test:app-cloner-*` et `test:encryptor-*` vérifient les applications macOS. Les tests propres à
chaque pilote se trouvent encore dans son dossier `tests/`.

## Comment ajouter…

<!-- translates: 377bda22cf9b -->

- Une famille d’applications : ajouter ses exécutables et ses arguments à
  `catalog/common/app_cloner/families.json`, et apprendre les mêmes noms à
  `src/macos/App Cloner.app/Contents/Resources/clone_app.sh`.
- Une application protégée : l’ajouter à `catalog/common/secure_apps.json`, puis lancer
  `node tools/codegen/app/codegen-secure-apps.cjs`.
