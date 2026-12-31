<!-- packages/services/clipboard/README.fr.md -->

# @ergopti/clipboard

<!-- translates: d67f8bfa203c -->

Lit, écrit et restitue le presse-papiers sur chaque système, pour qu’une fonction puisse l’emprunter sans perdre
ce que l’utilisateur avait copié.

## Rôle

<!-- translates: 7abaf103ae07 -->

Plusieurs fonctions de l’application utilisent le presse-papiers un instant : copier le texte sélectionné, coller
un texte que la disposition ne peut pas taper, chercher une sélection. Chacune garde ce que l’utilisateur avait
copié, se sert du presse-papiers, puis le remet en place, images et fichiers compris quand le système le permet.
Ce paquet réunit cet accès pour les trois systèmes. Il ne décide pas quand copier ou coller : c’est le rôle des
fonctions qui l’empruntent.

Il tient aussi l’historique des copies des ordinateurs, dans `src/common/` :

- `history.lua` dit ce qui est gardé et combien de temps ;
- `service.lua` écrit le fichier chiffré ;
- `settings.lua` lit les réglages ;
- `page_session.lua` répond à la fenêtre.

`src/web/` est cette fenêtre, une seule page pour les trois systèmes. Windows porte les règles Lua en AutoHotkey. La
conception est dans `{ergoptia.docs}/design/clipboard-history.md`.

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

<!-- translates: d43b6ba1b651 -->

`catalog/common/clipboard.json` contient les règles de l’historique des copies, pour les claviers de téléphone et les
ordinateurs. Il dit combien de temps, jusqu’à quelle taille, et comment reconnaître un lien, une adresse, une couleur ou
un code. Une copie signalée comme sensible, ou faite dans un champ de mot de passe, part au bout d’une heure sauf autre
choix, et n’est écrite que chiffrée. Sur un ordinateur, tout l’historique est chiffré, et la copie d’un gestionnaire de
mots de passe n’est jamais gardée. `tests/common/unit/history_vectors.json` dit ce que chaque version doit répondre.

## Tests

<!-- translates: 76b65650ae5e -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:port-compliance
```

Il tient les trois pilotes au même port. Le comportement se teste sur chaque système, dans le dossier `tests/` du
pilote. `npm run test:clipboard-history-rules` et `npm run test:clipboard-history-page` testent les règles de
l’historique et sa fenêtre.

## Comment ajouter…

<!-- translates: 1058b7ca2905 -->

- Une fonction qui emprunte le presse-papiers : garder, utiliser, puis remettre avec `adapters/clipboard` ; sur
  macOS, la déclarer aussi dans `src/macos/borrowers.lua`.
- Un format à restituer : modifier l’adaptateur du système concerné, et l’essayer avec une vraie application sur ce
  système.
