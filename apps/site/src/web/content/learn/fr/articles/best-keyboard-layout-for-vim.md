---
type: article
slug: best-keyboard-layout-for-vim
locale: fr
translates: none
title: 'Vim en AZERTY ou en bépo : quelle disposition choisir ?'
summary: 'En AZERTY, les déplacements de Vim tombent bien : H, J, K et L sont côte à côte, comme en QWERTY. Ce sont les signes qui gênent. En bépo, c’est l’inverse, mais une ligne de réglage remet les quatre déplacements en place. Nous l’avons essayée. Vim n’est donc pas une raison de changer de disposition, ni d’y renoncer.'
description: 'Vim avec un clavier AZERTY, bépo ou Ergopti : la place de H, J, K et L, les signes difficiles à atteindre, et un réglage langmap essayé pour le bépo.'
category: layouts
sources:
  - title: 'Aide de Vim : motion.txt'
    url: https://vimhelp.org/motion.txt.html
    publisher: Vim
    accessed: 2026-12-24
  - title: 'Aide de Vim : options.txt (langmap)'
    url: https://vimhelp.org/options.txt.html
    publisher: Vim
    accessed: 2026-12-24
  - title: vi (text editor)
    url: https://en.wikipedia.org/wiki/Vi_(text_editor)
    publisher: Wikipédia en anglais
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - azerty
  - bepo
  - navigation-layer
  - altgr
  - keyboard-layout
related:
  - article:best-keyboard-layout-for-programming
  - article:what-are-keyboard-layers
  - article:is-it-worth-changing-your-keyboard-layout
  - article:symbol-layers-for-programmers
keywords:
  - vim azerty
  - vim bépo
  - vim hjkl azerty
  - vim langmap bépo
  - meilleure disposition clavier vim
pages:
  - lab-compare
---

Vim se pilote avec des lettres et des signes, et il a été pensé pour un clavier américain. Reste à savoir ce que cela change
avec un AZERTY, un bépo ou une autre disposition.

## Pourquoi H, J, K et L ?

À cause d’un terminal. Bill Joy a écrit vi, l’ancêtre de Vim, sur un ADM-3A de Lear Siegler, dont les touches H, J, K et L
portaient des flèches. L’appareil n’avait pas d’autres touches fléchées. Ces quatre commandes désignent donc
**des places** sur un clavier précis.

Les autres commandes suivent au contraire **la lettre**, ou plutôt le mot anglais : `w` pour
<span lang="en">word</span>, `d` pour <span lang="en">delete</span>, `c` pour <span lang="en">change</span>. Elles se
retiennent aussi bien avec toutes les dispositions.

## Vim est-il confortable en AZERTY ?

Pour les lettres, oui : H, J, K et L n’ont pas bougé. Les signes, en revanche, coûtent plus cher que sur un clavier
américain.

| Commande  | Ce qu’elle fait                                         | En AZERTY    |
| --------- | ------------------------------------------------------- | ------------ |
| `/`       | chercher dans le texte                                  | avec Maj     |
| `0` à `9` | répéter une commande, aller à une ligne                 | avec Maj     |
| `{` `}`   | passer d’un paragraphe à l’autre                        | avec AltGr   |
| `[` `]`   | commencer plusieurs commandes                           | avec AltGr   |
| `^`       | aller au premier mot de la ligne                        | touche morte |
| `$` `:`   | aller à la fin de la ligne, ouvrir la ligne de commande | directement  |

Rien d’insurmontable, mais ce sont des gestes quotidiens. Attribuer une touche libre aux deux ou trois signes les plus
utiles change déjà beaucoup de choses.

## Et avec une autre disposition ?

::figure{name="letter-fingers" layouts="azerty,bepo,ergol,ergopti,optimot" letters="hjkl"}

Partout ailleurs, ces quatre lettres sont dispersées. Avec Ergopti, elles se partagent entre les deux mains, et les utiliser telles
quelles n’a pas grand sens. Le bépo n’aide pas davantage : trois d’entre elles vont à la main droite, mais sur deux rangées.

## Est-ce si grave ?

Moins qu’on ne le croit. Ces quatre commandes avancent d’un seul pas à la fois, et ce sont les plus lentes de Vim. Les
déplacements utiles suivent la lettre ou le signe :

- `w` et `b` passent d’un mot à l’autre, `e` va à la fin du mot ;
- `f` suivi d’un caractère y va directement sur la ligne ;
- `/` cherche un texte, et `n` passe au résultat suivant ;
- Ctrl+D et Ctrl+U avancent et reculent d’un demi-écran.

Changer de disposition est une bonne occasion de les apprendre.

## Comment garder les quatre déplacements sous la main ?

**Le plus simple est de ne pas toucher à Vim.** De vraies flèches posées sur une [couche](article:what-are-keyboard-layers), sous
la main droite, marchent dans Vim comme ailleurs. Il n’y a rien à entretenir.

**L’autre moyen est le réglage `langmap` de Vim.** Il traduit les touches en mode Normal, sans toucher au texte écrit. Pour le bépo,
cette ligne du fichier vimrc remet les déplacements là où un AZERTY a H, J, K et L :

```vim
set langmap=ch,tj,sk,rl,hc,jt,ks,lr
```

Nous l’avons essayée avec Vim 9.1 sous Linux : les quatre déplacements et la commande `dd` répondent comme prévu. Elle a un prix.
Le C, le T, le S et le R cèdent leur place, donc « changer » passe sur la touche H. Les commandes se retiennent moins
bien, et chaque tutoriel demande une traduction. Le réglage ne s’applique pas non plus à la ligne de commande, celle qui
commence par deux-points.

La commande `:echo has('langmap')` répond 1 quand le programme installé connaît ce réglage.

## Quelle disposition choisir, finalement ?

- **L’AZERTY convient déjà** : autant le garder, et rapprocher deux ou trois signes.
- **Une autre disposition fait envie** : Vim n’est pas une raison d’y renoncer. Une couche de flèches suffit.
- **Vim sert surtout à programmer** : les signes pèsent alors plus lourd que quatre lettres, et mieux vaut comparer
  [les dispositions pour programmer](article:best-keyboard-layout-for-programming).

Dans tous les cas, il faut compter quelques semaines : les commandes sont dans les doigts autant que les mots, et elles mettent, elles aussi, du temps à revenir.
