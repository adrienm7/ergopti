<!-- packages/services/i18n/README.fr.md -->

# @ergopti/i18n

<!-- translates: 91addff36d60 -->

Charge les textes de l’interface dans toutes les langues, avec leur cascade de repli, pour les trois
pilotes et les pages WebView. Installé depuis npm, il donne ces textes en 21 langues à un outil ou à un
portage, qui choisit lui-même les noms de produits.

## Rôle

<!-- translates: 6a41548db9df -->

Un seul catalogue de langues et une seule cascade servent aux pilotes Windows, macOS et Linux ainsi qu’à
toutes les pages WebView de l’application et du site. La cascade cherche un texte dans la langue active, puis
en anglais, puis en français. L’emplacement ★ y est remplacé par le caractère déclencheur choisi par l’utilisateur. L’écriture
des textes eux-mêmes suit la skill i18n (`.agents/skills/i18n/SKILL.md`) : chaque clé dans les 21 langues, la
ponctuation française, les noms de produits insérés par des variables.

Les pilotes et les pages chargent encore ces fichiers depuis l’arborescence de l’application. Ils se trouvent
dans le dossier `core/i18n/` de la partie partagée et de chaque pilote, et dans le fichier `i18n.js` de
l’interface partagée. Ce sont tous des montages générés à partir de ce paquet (`mounts` dans manifest/paths.json, plan de
restructuration, section 9.12). Les fichiers montés sont identiques à l’octet près : les noms des modules Lua
(`core.i18n.engine.core`), les inclusions AutoHotkey et les URL des pages n’ont donc pas changé. Les
modifications se font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 2c6ecfddb218 -->

Le point d’entrée public est `src/common/core.lua`, la cascade partagée : la chaîne de repli, la recherche
des clés et le remplacement de ★. Chaque pilote lui fournit son décodeur JSON et ses chemins de fichiers.
`src/common/scope.lua` et `src/common/label_value.lua` l’assistent. Les pilotes macOS et Linux l’enveloppent
dans `src/<os>/locale.lua` et `src/<os>/i18n.lua`. Windows lit les mêmes fichiers de langue avec son propre
chargeur AutoHotkey, `src/windows/locale.ahk` et `src/windows/i18n.ahk`. Sur le web, `src/web/i18n.js` remplit
les éléments `data-i18n` d’une page à partir des textes fournis d’avance ou des fichiers de langue.

npm reçoit `src/node/index.js` (`listLocales`, `createTranslator`) et les fichiers de langue. C’est la même
cascade en JavaScript, pour un outil extérieur à l’application.

## Données

<!-- translates: d0fd04c2d42e -->

`locales/<code>.json` contient tous les textes de l’interface, avec le même jeu de clés à plat dans chaque
langue ; `en.json` fait référence. L’ordre des langues dans le menu est dans
`catalog/common/locale_order.json`, et leur nom dans leur propre langue dans
`catalog/common/locale_names.json`. C’est ici que les générateurs lisent
les textes qu’ils recopient dans les pilotes (les messages du shell Linux, les titres des fenêtres, les tables
de langues).

## Mots repris des textes des systèmes

<!-- translates: ab21172a3c7f -->

Les mots courts dessinés sur une touche (`layer_short.*`) reprennent ceux que macOS et Windows emploient déjà.
Ils viennent de deux pages, ouvertes dans chaque langue : celle d’Apple sur les raccourcis clavier du Mac
(`support.apple.com/<locale>/102650`) et celle de Microsoft sur les raccourcis clavier de Word. Le mot commun
aux deux l’emporte. Pages lues le 2026-12-23 :

- Allemand, sélectionner jusqu’au début ou à la fin : les deux disent « bis zum Anfang / Ende der Zeile », d’où
  « Ausw. bis Zeil.-Anf. » ; « Zeile ausw. » voudrait dire la ligne entière. Les deux emploient
  « auswählen ».
- Danois et norvégien, sélectionner : « Marker » et « Merk », les verbes de Microsoft. Apple dit « Vælg » en
  danois, mais les deux appellent « markeret » le texte sélectionné ; en norvégien, le « Marker » d’Apple est
  le même mot que « Merk », en plus long.
- Danois et norvégien, supprimer vers l’avant : « Slet frem » et « Slett framover », les noms qu’Apple donne à
  la touche. Comme Apple appelle « Slet » / « Slett » la touche Retour arrière, ce mot seul y désignerait la
  mauvaise touche.
- Flèches en tchèque : « Doleva / Doprava », comme « Šipka doleva » chez Apple. Microsoft écrit
  « šipka vlevo », mais les mots voisins, « Nahoru / Dolů », indiquent eux aussi une direction.
- Turc, sélectionner jusqu’au début ou à la fin : le « satırın başına kadar seç » de Microsoft est trop long pour une
  touche. « Satırda başa seç » dit la même chose avec moins de lettres.
- Russe et ukrainien, sélectionner : le verbe entier, « Выделить » et « Виділити », tiré de « выделение » et de
  « виділення » sur la page de Microsoft. Il tient sur une touche, et « Выд. » n’est pas une abréviation
  courante.

## Tests

<!-- translates: b0d652c62f5c -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:locale-resolution-single-source
```

Le catalogue a les siens, `npm run test:locale-catalogue-complete` et `npm run test:locale-order`, tout comme
le chargeur des pages WebView, `npm run test:i18n-cascade` et `npm run test:i18n-fallback-path`. Ceux des
pilotes se trouvent encore dans le dossier `tests/` de chacun. Les tests Node n’ont besoin que de Node, quelle
que soit la plateforme.

## Comment ajouter…

<!-- translates: 1df11f8ea0cd -->

- Un texte : ajouter sa clé à `locales/en.json` et à tous les autres fichiers de langue, puis lancer
  `npm run gen`.
- Une langue : créer `locales/<code>.json` avec le jeu de clés complet, l’ajouter à
  `catalog/common/locale_order.json` et à `catalog/common/locale_names.json`, puis lancer `npm run gen`.
- Une règle de repli : modifier `src/common/core.lua` et ses cas dans les tests i18n des pilotes.
