---
type: term
slug: symbol-layer
locale: fr
translates: '1af03588cefb'
title: Couche de symboles
term: Couche de symboles
aliases: [couche des symboles, couche de ponctuation, symbol layer, sym layer]
summary: Une couche de symboles est une couche qui place les crochets, les opérateurs et d’autres signes sur les touches principales. On les tape ainsi sans aller jusqu’à la rangée des chiffres.
description: Ce qu’est une couche de symboles, comment AltGr en donne déjà une, et comment on crée la sienne avec un micrologiciel.
---

La programmation et l’écriture demandent beaucoup de symboles :
`{ } [ ] ( ) < > = + - * / \ | & @ #`. Sur une disposition classique, la plupart se
trouvent sur la rangée des chiffres ou derrière Maj, sur les bords. Une couche de
symboles les amène sur les lettres tant qu’une touche est maintenue.

Il y a deux façons courantes d’en avoir une :

- **Le niveau AltGr.** Tous les grands systèmes ont déjà un troisième
  [niveau](term:shift-level) derrière [AltGr](term:altgr) (Option sur un Mac). Une
  [disposition de clavier](term:keyboard-layout) peut le remplir de symboles, qui
  fonctionnent alors partout sans logiciel supplémentaire. C’est ce que fait
  l’[AZERTY](term:azerty) français sur la rangée des chiffres (AltGr+à donne `@`), et
  [Ergopti](term:ergopti) comme le [bépo](term:bepo) y mettent beaucoup de symboles.
- **Une couche de micrologiciel.** Avec [QMK](term:qmk) ou [ZMK](term:zmk), on définit
  une [couche](term:layer) accessible par une touche de pouce, et on y place chaque
  symbole où l’on veut. La liberté est totale, mais cette couche n’existe que sur ce
  clavier.

Une bonne couche de symboles regroupe les paires, comme `(` à côté de `)`, et confie les
symboles les plus fréquents aux doigts les plus forts. Reste que la fréquence dépend de
ce qu’on écrit : du code, de la prose ou des mathématiques.

L’article [sur les symboles du code](article:symbol-layers-for-programmers) compare les
choix d’Arensito, de la norme française de l’AFNOR et d’Ergopti.

::demo{name="altgr-layer-demo"}
