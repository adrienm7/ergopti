<!-- packages/core/ergopti-core/README.fr.md -->

# @ergopti/ergopti-core

<!-- translates: f3dfb96aa21b -->

L’unique implémentation de chaque moteur que partagent les systèmes, en Rust : les sommes d’abord, appelées par JNI, une bibliothèque statique, une DLL, un module Lua, LuaJIT FFI et WebAssembly.

## Rôle

<!-- translates: ccf3b6539810 -->

Le mainteneur a décidé le 27 décembre 2026 que chaque moteur est écrit une seule
fois (skill `shared-first`, `docs/plans/shared-core.md`). Ce crate,
`ergopti_core`, est cette implémentation unique ; chaque système l’appelle par un
adaptateur mince et ne garde que ses propres entrées et sorties. Il contient
aujourd’hui les sommes « = » : le résultat de ce qui est écrit avant « = », en
décimales exactes. Le moteur de mots est sa prochaine migration. Aucun pilote ne
l’appelle encore.

## API publique

<!-- translates: 89876fc6ab40 -->

L’interface C de `src/common/lib.rs`, la même sur chaque système :

- `ergopti_core_abi_version()` : la version de l’interface, qu’un adaptateur vérifie d’abord.
- `ergopti_sum(text, length, separator, out, capacity)` : de l’UTF-8 en entrée et
  en sortie, aucune mémoire ne traverse la frontière. Elle renvoie le nombre
  d’octets écrits, ou -1 (pas de somme), -2 (entrée invalide), -3 (tampon trop petit).

L’adaptateur de chaque système l’enveloppe :

- `src/linux/index.lua` : LuaJIT FFI, `require("index").open(path).sum(text, separator)`.
- `src/windows/index.ahk` : `ErgoptiCoreSums(DllPath).Sum(Text, Separator, &Found)`.
- `src/macos/index.c` : un module C Lua 5.4 pour Hammerspoon, `require("ergopti_core").sum(text, separator)`.
- `src/android/jni.rs` : l’entrée JNI `keyboard.SumCore.of`, construite avec la fonctionnalité `jni`.
- `src/web/index.mjs` : `await openSums(wasmBytes)`, puis `sum(text, separator)`.

## Données

<!-- translates: 4714aff0ffd4 -->

Aucune. Les cas partagés sont des tests : `tests/common/unit/sum_vectors.json`.

## Tests

<!-- translates: 28fb385a2752 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:ergopti-core
```

`tests/common/unit/` contient les cas partagés et le test Rust qui les rejoue
(`cargo test`, sur tout système qui a Rust). `tests/common/integration/`
rejoue les mêmes cas par chaque adaptateur. Il affiche aussi la taille et la
vitesse de chacun.
Sous Linux, la commande est
`bash packages/core/ergopti-core/tests/common/integration/run-bindings.sh`.
L’option `--with-android` demande le NDK Android (`NDK=`). L’option
`--with-wine` demande l’AutoHotkey de l’hôte cloud et un utilisateur qui n’est
pas root.

## Comment ajouter…

<!-- translates: 3b228c9d398d -->

- Pour ajouter un moteur : l’écrire dans `src/common/` et exporter une fonction
  C qui prend et rend des octets UTF-8. Ajouter ensuite son fichier de cas
  partagés dans `tests/common/unit/`, puis une fonction d’adaptateur par
  dossier de système.
- Pour changer un résultat : changer d’abord le cas partagé, puis le moteur ;
  chaque test d’adaptateur rejoue le même fichier.
