<!-- packages/layout/generator/README.fr.md -->

# @ergopti/generator

<!-- translates: 1d576c3846ee -->

Transforme une disposition de clavier en fichiers à installer sur chaque système. Ce sont le KLC et les DLL de
disposition de Windows, auxquels s’ajoutent les générateurs des autres formats à mesure qu’ils rejoignent
le paquet. Installé depuis npm, il construit les DLL de Windows à partir d’un fichier `.klc` et les relit, sur
n’importe quel système, sans MSKLC ni compilateur.

## Rôle

<!-- translates: 9945977c38db -->

À partir d’une disposition, le générateur écrit ce qu’un système d’exploitation installe :

- Windows : le générateur KLC (du `.keylayout` au fichier MSKLC et aux sources de la DLL du clavier) et le
  module d’écriture des DLL (`src/common/`). Ce dernier construit sur n’importe quel système les images x86,
  x64, ARM64 et WOW64, ainsi que leur programme d’installation ;
- macOS : le générateur Python qui, d’un export KbdEdit, tire les fichiers `.keylayout` corrigés (ISO,
  ANSI et Plus) et leur `.bundle` (`src/macos/`), avec ses utilitaires Python partagés
  (`src/common/utilities/`) ;
- Linux : le convertisseur Python qui passe d’un `.keylayout` aux symboles et types XKB et aux fichiers
  XCompose, avec les données de conversion livrées dans l’application Linux
  (`src/linux/xkb_generation/`). Il écrit les dossiers de version de `@ergopti/layouts`
  (`catalog/platforms/linux/`), que l’installeur XKB de l’application
  (`ergopti.linux.xkb_installation`) met en place.

Les données des dispositions se trouvent dans `@ergopti/layouts`, et le format source dans
`@ergopti/format`. Les compilateurs de cibles du modèle pour navigateur rejoindront le paquet lors d’une
prochaine étape (plan de restructuration, section 9.8).

## API publique

<!-- translates: ca9bf5c27c79 -->

Le point d’entrée public est `src/common/index.js`. Il exporte `windowsKeyboardLayout` (`buildModel`,
`generate`, `encodeKlc` et les autres) et `kbdDll`. Celui-ci contient un objet par module d’écriture des DLL
(`klc`, `model`, `source`, `peWriter`, `build`, `installer`, `reader`, `compare` et les autres). Aucun
module ne lit de fichier du dépôt : `kbdDll.source.toSource` et `fromSource` reçoivent le registre des
touches physiques dans `physicalKeys`. Dans ce dépôt, c’est `tools/lib/layouts/generator.cjs` qui fait le lien. Ces
modules ne dépendent que les uns des autres, car la page de l’éditeur de dispositions embarque les mêmes
fichiers au moyen de son générateur de code.

npm reçoit `src/node/index.js` : la partie Windows, liée à une copie du registre (`readKlc`,
`readDll`, `buildDlls`, `checkLayout`, `fromSource`, `toSource`).

PyPI reçoit le convertisseur pour Linux sous le nom `ergopti` (`pip install "ergopti[xkb]"`). Ses fichiers sont
listés dans `pyproject.toml`, son point d’entrée est `src/linux/xkb_package/` et sa page est
[docs/pypi.md](docs/pypi.md).

Le générateur pour macOS est `src/macos/generate_keylayouts.py` : sa fonction `main()` prend le dossier des
exports KbdEdit et le dossier où écrire le bundle. Dans ce dépôt,
`python3 tools/build/generators/generate_macos_keylayouts.py` lui passe les exports de `@ergopti/layouts` et le dossier
de bundles vers lequel pointe le site.

## Données

<!-- translates: 68deec74e746 -->

Aucune. L’appelant fournit les tables que lit le générateur (le registre des touches physiques et les
valeurs par défaut des dispositions).

## Tests

<!-- translates: 4a5d9a4c7688 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/generator
```

`tests/common/unit/` vérifie le paquet seul : le convertisseur de sources refuse un appel sans le registre
des touches physiques, et tous les modules se chargent sans aucun fichier du dépôt. Les vérifications
complètes (octets des DLL, tables KLC, allers-retours) sont faites par les contrôles du dépôt, comme
`node tools/test/test-kbd-dll.cjs` et `node tools/test/test-windows-keyboard-layout-codegen.cjs`.

## Comment ajouter…

<!-- translates: 1cde4ba45519 -->

- Pour changer le contenu de la DLL Windows : modifier `src/common/kbd-dll/model.cjs` et `emit-c.cjs`, puis
  lancer `npm run codegen:layout-editor-kbd-dll:js` afin que la page de l’éditeur écrive les mêmes octets.
- Pour changer le résultat sur macOS : modifier `src/macos/keylayout_generation/`, puis lancer
  `python3 tools/build/generators/generate_macos_keylayouts.py`. Ce script vérifie chaque fichier qu’il écrit avec
  `src/macos/keylayout_generation/tests/` et réécrit le bundle (chaque exécution tire de nouveaux
  identifiants de clavier).
- Pour changer le KLC produit : modifier `src/common/windows-keyboard-layout.cjs`, puis lancer
  `npm run codegen:windows-keyboard-layout`.
