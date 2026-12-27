<!-- packages/services/clipboard/README.fr.md -->

# @ergopti/clipboard

<!-- translates: d67f8bfa203c -->

Lit, écrit et restitue le presse-papiers sur chaque système, pour qu’une fonction puisse l’emprunter sans perdre
ce que l’utilisateur avait copié.

## Rôle

<!-- translates: 8187f24264cc -->

Plusieurs fonctions de l’application utilisent le presse-papiers un instant : copier le texte sélectionné, coller
un texte que la disposition ne peut pas taper, chercher une sélection. Chacune garde ce que l’utilisateur avait
copié, se sert du presse-papiers, puis le remet en place, images et fichiers compris quand le système le permet.
Ce paquet réunit cet accès pour les trois systèmes. Il ne décide pas quand copier ou coller : c’est le rôle des
fonctions qui l’empruntent.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans leur dossier `clipboard/`.
Chacun de ces dossiers est un montage généré à partir de ce paquet (`mounts` dans manifest/paths.json, plan de
restructuration, section 9.12). Comme il est identique à l’octet près, les noms des modules Lua, les inclusions
AutoHotkey et les bundles n’ont pas changé. Les modifications se font ici, jamais dans un montage, que
`npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 3486a4b40a7c -->

Dans chaque pilote, `adapters/clipboard` réalise le port `Clipboard` : lire, écrire, garder, remettre. Ce port est
défini dans `{ergoptia.shared}/core/ports/Clipboard.spec.js`.

Sur macOS, `src/macos/borrowers.lua` dit quelle fonction tient le presse-papiers. Aucune ne prend ainsi le texte
provisoire d’une autre pour celui de l’utilisateur.

## Données

<!-- translates: b6a1d6720881 -->

`catalog/common/clipboard.json` contient les règles de l’historique des copies, que gardent les claviers de téléphone. Il
dit combien de temps, jusqu’à quelle taille, et comment reconnaître un lien, une adresse, une couleur ou un code. Une copie
signalée comme sensible, ou faite dans un champ de mot de passe, part au bout d’une heure sauf autre choix, et n’est écrite que chiffrée. Les ordinateurs ne tiennent pas
d’historique : aucun pilote ne monte ce fichier.

## Tests

<!-- translates: d17dded01b20 -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:port-compliance
```

Il tient les trois pilotes au même port. Le comportement se teste sur chaque système, dans le dossier `tests/` du
pilote.

## Comment ajouter…

<!-- translates: 1058b7ca2905 -->

- Une fonction qui emprunte le presse-papiers : garder, utiliser, puis remettre avec `adapters/clipboard` ; sur
  macOS, la déclarer aussi dans `src/macos/borrowers.lua`.
- Un format à restituer : modifier l’adaptateur du système concerné, et l’essayer avec une vraie application sur ce
  système.
