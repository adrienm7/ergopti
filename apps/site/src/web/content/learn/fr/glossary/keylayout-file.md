---
type: term
slug: keylayout-file
locale: fr
translates: 'a30aba56d54f'
title: Fichier .keylayout
term: Fichier .keylayout
aliases: [keylayout, fichier de disposition de clavier macOS, .keylayout file, uchr XML]
summary: Un fichier .keylayout est le fichier XML qui décrit une disposition de clavier personnalisée sur macOS. Il associe à chaque code de touche virtuelle et à chaque combinaison de modificateurs le texte à écrire.
description: Ce que contient un fichier .keylayout de macOS, où l’installer et comment Ergopti crée ses versions ISO et ANSI.
---

Le format est décrit dans la note technique TN2056 d’Apple, archivée mais
toujours la référence pour ces fichiers. Un fichier `.keylayout` est du simple
XML, en UTF-8 ou UTF-16, que le système compile dans son format de clavier
interne, `uchr`.

Il comprend surtout :

- `<modifierMap>`, qui dit quelle combinaison de Maj, Option, Verr. Maj et
  Commande choisit quelle table ;
- `<keyMapSet>` et `<keyMap>`, les tables, où chaque `<key>` relie un code de
  touche virtuelle (`code`, un nombre) à un texte ou à une action ;
- `<actions>` et `<terminators>`, un petit automate à états qui sert aux
  [touches mortes](term:dead-key). Option+E peut par exemple passer dans un état
  « accent aigu », et le E suivant donne alors `é`.

Pour l’installer, il faut placer le fichier, ou un bundle, dans
`~/Library/Keyboard Layouts/` (pour un seul utilisateur) ou dans
`/Library/Keyboard Layouts/` (pour tout le monde). Il reste ensuite à fermer la
session et à la rouvrir. La plupart des gens modifient ces fichiers avec
[Ukelele](term:ukelele) plutôt qu’à la main.

Le générateur d’Ergopti (`packages/layout/generator`) écrit plusieurs fichiers
`.keylayout` et leur bundle, avec des versions [ISO](term:iso-keyboard) et
[ANSI](term:ansi-keyboard) distinctes, puisque les deux claviers n’ont pas les
mêmes touches. Ces fichiers servent aussi de point de départ à ses
convertisseurs [KLC](term:klc-file) et [XKB](term:xkb). La
[page d’installation d’Ergopti](page:ergopti-installation) les propose.
