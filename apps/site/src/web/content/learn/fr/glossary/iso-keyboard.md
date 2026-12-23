---
type: term
slug: iso-keyboard
locale: fr
translates: '27eb36f19eae'
title: Clavier ISO
term: Clavier ISO
aliases: [clavier européen, format ISO, clavier ISO 105 touches, ISO keyboard]
summary: Un clavier ISO a l’arrangement de touches courant en Europe, avec une touche Entrée haute de deux rangées et une touche de plus entre Maj de gauche et Z.
description: Ce qui distingue un clavier ISO des claviers ANSI et JIS, la norme qui le décrit et pourquoi les dispositions ont des versions ISO et ANSI.
---

« ISO » désigne ici la forme du clavier, et non les lettres imprimées dessus.
L’[AZERTY](term:azerty) français, le [QWERTZ](term:qwertz) allemand et le
clavier britannique sont en général tous des claviers ISO.

Deux détails suffisent à le reconnaître :

- **La touche Entrée** est haute : elle occupe deux rangées, et son contour
  ressemble à un L retourné.
- **La touche Maj de gauche** est courte, car une touche supplémentaire la
  sépare de Z (ou de W en AZERTY). Sur l’AZERTY français, cette touche donne `<`
  et `>`.

La série de normes ISO/IEC 9995 décrit les claviers destinés au texte et au
bureau. Sa grille nomme chaque emplacement par sa rangée et sa colonne ; la
touche supplémentaire y est B00, celle que la disposition américaine utilise
pour élargir Maj à gauche. Les ordinateurs la connaissent aussi : l’USB
l’appelle <span lang="en">Keyboard Non-US \ and |</span> et la situe en général
près de Maj de gauche. Windows lui donne le
[code de touche virtuelle](term:virtual-key-code) `VK_OEM_102`.

Une touche de plus compte beaucoup pour concevoir une disposition. Faite pour
l’ISO, elle peut y mettre une lettre ou un symbole, mais un
[clavier ANSI](term:ansi-keyboard) n’a pas cette touche. C’est pourquoi Ergopti
a des [fichiers .keylayout](term:keylayout-file) distincts pour l’ISO et pour
l’ANSI sur macOS, présentés sur la
[page d’installation d’Ergopti](page:ergopti-installation).
