---
type: article
slug: best-keyboard-layout-for-programming
locale: fr
translates: none
title: Quelle disposition de clavier choisir pour programmer ?
summary: Sur du vrai code, Ergo-L a de loin le moins de suites d’un même doigt ; l’AZERTY et le QWERTY en ont le plus. Optimot demande le moins de touches Maj et AltGr, et Ergopti le plus. Reste une question que ces chiffres ne tranchent pas, celle des raccourcis.
description: AZERTY, QWERTY, bépo, Ergo-L, Optimot et Ergopti mesurés sur du code JavaScript, Python et Rust, avec ce que ces chiffres ne disent pas.
category: layouts
sources:
  - title: lodash 4.17.21
    url: https://github.com/lodash/lodash/tree/4.17.21
    publisher: lodash
    accessed: 2026-12-24
  - title: rich 13.7.1
    url: https://github.com/Textualize/rich/tree/v13.7.1
    publisher: Textualize
    accessed: 2026-12-24
  - title: ripgrep 14.1.0
    url: https://github.com/BurntSushi/ripgrep/tree/14.1.0
    publisher: Andrew Gallant
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - symbol-layer
  - altgr
  - same-finger-bigram
  - corpus
related:
  - article:symbol-layers-for-programmers
  - article:keeping-shortcuts-on-the-left
  - article:how-to-choose-a-keyboard-layout
  - article:is-it-worth-changing-your-keyboard-layout
keywords:
  - clavier pour programmer
  - disposition clavier développeur
  - azerty ou qwerty pour programmer
  - bépo programmation
  - accolades crochets clavier azerty
pages:
  - lab-compare
  - lab-try
---

Un programme n’est pas un texte français. Nos trois extraits de code le montrent. Les signes autres que les lettres et les chiffres y forment {{data:code_symbols.python}} des caractères en Python, {{data:code_symbols.javascript}} en
JavaScript et {{data:code_symbols.rust}} en Rust. Une disposition réglée sur Wikipédia peut donc décevoir ici.

Nous avons mesuré six dispositions sur trois projets libres connus : lodash pour JavaScript, rich pour Python et ripgrep
pour Rust.

## Laquelle fait le moins travailler un même doigt ?

| Disposition | JavaScript                           | Python                           | Rust                           |
| ----------- | ------------------------------------ | -------------------------------- | ------------------------------ |
| AZERTY      | {{data:code.javascript.azerty.sfb}}  | {{data:code.python.azerty.sfb}}  | {{data:code.rust.azerty.sfb}}  |
| QWERTY      | {{data:code.javascript.qwerty.sfb}}  | {{data:code.python.qwerty.sfb}}  | {{data:code.rust.qwerty.sfb}}  |
| Bépo        | {{data:code.javascript.bepo.sfb}}    | {{data:code.python.bepo.sfb}}    | {{data:code.rust.bepo.sfb}}    |
| Optimot     | {{data:code.javascript.optimot.sfb}} | {{data:code.python.optimot.sfb}} | {{data:code.rust.optimot.sfb}} |
| Ergopti     | {{data:code.javascript.ergopti.sfb}} | {{data:code.python.ergopti.sfb}} | {{data:code.rust.ergopti.sfb}} |
| Ergo-L      | {{data:code.javascript.ergol.sfb}}   | {{data:code.python.ergol.sfb}}   | {{data:code.rust.ergol.sfb}}   |

Ces chiffres sont la part des [suites d’un même doigt](article:how-to-avoid-same-finger-bigrams), ou [bigrammes de même
doigt](term:same-finger-bigram) : moins il y en a, mieux c’est. Ergo-L l’emporte nettement dans les trois langages.
Ergopti et Optimot suivent, et se partagent la deuxième place selon le langage. L’AZERTY et le QWERTY ferment la marche.

## Laquelle demande le moins de Maj et d’AltGr ?

| Disposition | JavaScript                                      | Python                                      | Rust                                      |
| ----------- | ----------------------------------------------- | ------------------------------------------- | ----------------------------------------- |
| AZERTY      | {{data:code.javascript.azerty.modifier_usage}}  | {{data:code.python.azerty.modifier_usage}}  | {{data:code.rust.azerty.modifier_usage}}  |
| QWERTY      | {{data:code.javascript.qwerty.modifier_usage}}  | {{data:code.python.qwerty.modifier_usage}}  | {{data:code.rust.qwerty.modifier_usage}}  |
| Bépo        | {{data:code.javascript.bepo.modifier_usage}}    | {{data:code.python.bepo.modifier_usage}}    | {{data:code.rust.bepo.modifier_usage}}    |
| Optimot     | {{data:code.javascript.optimot.modifier_usage}} | {{data:code.python.optimot.modifier_usage}} | {{data:code.rust.optimot.modifier_usage}} |
| Ergopti     | {{data:code.javascript.ergopti.modifier_usage}} | {{data:code.python.ergopti.modifier_usage}} | {{data:code.rust.ergopti.modifier_usage}} |
| Ergo-L      | {{data:code.javascript.ergol.modifier_usage}}   | {{data:code.python.ergol.modifier_usage}}   | {{data:code.rust.ergol.modifier_usage}}   |

Cette fois, il s’agit de la part des caractères tapés avec Maj ou AltGr. Optimot arrive en tête, mais passe plus
souvent par des touches mortes. L’AZERTY s’en sort bien, car ses parenthèses et plusieurs signes courants se tapent
directement. Ses accolades et ses crochets, eux, demandent AltGr.

Ergopti arrive dernière : presque tous ses symboles sont en AltGr. Ce choix les rapproche de la rangée de repos, au
prix d’une touche à maintenir. L’article [sur les symboles du code](article:symbol-layers-for-programmers) explique les
façons de les placer.

## Le QWERTY est-il meilleur que l’AZERTY pour coder ?

Pas d’après ces mesures. Les deux se tiennent de près pour les suites d’un même doigt, et le QWERTY demande même
davantage de touches Maj. Son vrai avantage est ailleurs : beaucoup de langages et de raccourcis d’éditeurs ont été
pensés avec lui. Un clavier AZERTY place aussi certains signes, comme l’accolade, plus loin des doigts.

Pour écrire du français et du code, une disposition qui sait faire les deux évite de basculer sans cesse.

## Que ne disent pas ces chiffres ?

- **Les raccourcis.** Une disposition qui déplace Z, X, C et V change aussi Ctrl + Z et les autres, sauf si elle ou
  un logiciel [les garde en place](article:keeping-shortcuts-on-the-left). Les éditeurs comme Vim en dépendent encore plus.
- **L’éditeur.** Il ferme souvent les parenthèses et complète les noms. On tape donc moins de caractères que le fichier n’en contient.
- **La vitesse.** Moins de mouvement ne veut pas dire davantage de lignes par heure.
- **Le style.** Trois projets ne représentent pas tous les programmes.

## Comment choisir ?

1. **Mesurer son propre code.** Le [Comparer](page:lab-compare) accepte un texte collé, et le résultat vaudra mieux
   que nos trois exemples.
2. **Essayer avant d’installer**, dans la page [Essayer une disposition](page:lab-try), avec quelques lignes pleines de
   symboles.
3. **Garder sa disposition et n’en changer que les symboles**, si les lettres conviennent. Une couche de symboles compte bien moins de touches à réapprendre qu’un alphabet.
4. **Compter le prix du changement**, que l’article [Changer de disposition en vaut-il la
   peine ?](article:is-it-worth-changing-your-keyboard-layout) détaille.
