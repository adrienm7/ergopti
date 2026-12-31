---
type: article
slug: games-on-another-keyboard-layout
locale: fr
translates: none
title: 'Jouer avec un clavier AZERTY, bépo ou Colemak : que faire ?'
summary: Beaucoup de jeux acceptent n’importe quelle disposition sans réglage, car ils lisent la place des touches et non leur lettre. Quand un jeu attend vraiment W, A, S et D, il suffit de changer ses commandes, ou de passer l’ordinateur en QWERTY le temps de la partie. Une disposition rare n’empêche presque jamais de jouer.
description: 'Passer de WASD à ZQSD, jouer en AZERTY, en bépo ou en Colemak : pourquoi certains jeux s’adaptent seuls, et trois solutions pour les autres.'
category: layouts
sources:
  - title: Best keyboard practices in SDL3
    url: https://wiki.libsdl.org/SDL3/BestKeyboardPractices
    publisher: Wiki de SDL
    accessed: 2026-12-24
  - title: Input Manager
    url: https://docs.unity.com/en-us/engine/6000.0/manual/input/legacy/class-input-manager
    publisher: Unity
    accessed: 2026-12-24
  - title: How WASD became the standard PC control scheme
    url: https://www.pcgamer.com/how-wasd-became-the-standard-pc-control-scheme/
    publisher: PC Gamer
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - scancode
  - keycode
  - azerty
  - bepo
  - colemak
related:
  - article:how-to-choose-a-keyboard-layout
  - article:is-it-worth-changing-your-keyboard-layout
  - article:what-are-home-row-mods
keywords:
  - wasd en zqsd
  - jouer en qwerty
  - changer wasd en zqsd
  - jouer en bépo
  - jeux clavier azerty
---

Un jeu annonce « W, A, S, D pour se déplacer », et le personnage part dans tous les sens. Avec un clavier AZERTY, tout
le monde a connu cela un jour. Le remède dépend de la façon dont le jeu lit le clavier.

## Pourquoi certains jeux passent-ils seuls en ZQSD ?

Parce qu’ils ne regardent pas les lettres. Un jeu peut poser deux questions à l’ordinateur.

- **Quelle touche est enfoncée ?** Il reçoit alors [une position](term:scancode), quelle que soit la lettre imprimée.
  SDL, une bibliothèque sur laquelle reposent beaucoup de jeux, conseille cette méthode pour les déplacements, et cite
  justement l’exemple de ZQSD. Unity la propose aussi, sous le nom de <span lang="en">Physical Keys</span>.
- **Quelle lettre est écrite ?** Le jeu attend alors un vrai W, qui se trouve tout en bas à gauche d’un AZERTY.

Pour savoir à quel jeu on a affaire, il suffit de poser la main gauche sur Z, Q, S et D, puis d’essayer de marcher.

## Où sont ces quatre touches avec une autre disposition ?

Les doigts vont toujours au même endroit, seules les lettres changent.

::figure{name="same-keys" layouts="azerty,bepo,ergol,ergopti,colemak,dvorak" letters="wasd"}

Un jeu qui affiche l’un de ces groupes dans ses options a donc tout compris. S’il réclame au contraire les vraies
lettres, voici ce que cela donne en bépo :

::figure{name="letter-keys" layout="bepo" letters="wasd"}

Le jeu devient presque injouable, et il faut alors changer un réglage.

## Que faire quand un jeu attend W, A, S et D ?

1. **Changer les commandes du jeu.** Il suffit, une seule fois par jeu, d’appuyer sur les bonnes touches quand il demande
   chaque direction. La messagerie du jeu garde la disposition habituelle.
2. **Passer l’ordinateur en QWERTY pendant la partie.** Windows, macOS et Linux savent garder plusieurs dispositions et
   passer de l’une à l’autre avec un raccourci. Toutes les commandes se remettent en place d’un coup. En revanche, les
   messages s’écrivent aussi en QWERTY.
3. **Prendre les flèches**, si le jeu les accepte. Elles ne bougent jamais.

La première solution est la meilleure quand le jeu la propose, et la deuxième dépanne dans les autres cas.

## Et les chiffres de l’AZERTY ?

C’est le piège suivant. La rangée du haut d’un AZERTY écrit « & » ou « é », et les chiffres demandent la touche Maj. Un jeu
qui attend le caractère 1 ne voit donc rien quand on appuie sur la première touche. Choisir cette touche dans les options du jeu règle le problème.

Les autres raccourcis bougent aussi. Un I pour l’inventaire se retient bien, mais il peut tomber loin de la main gauche.
Rapprocher les quatre ou cinq actions les plus utiles prend une minute.

## Faut-il couper les outils de frappe pendant une partie ?

C’est préférable. Avec des [modificateurs sur la rangée de repos](article:what-are-home-row-mods), une touche maintenue
pour avancer devient une touche Maj ou Ctrl. Un logiciel d’abréviations peut, lui, remplacer des lettres qui ne
servaient que de boutons. Les mettre en pause avant de jouer évite ces surprises.

## Une disposition rare est-elle un handicap ?

Non, une fois les touches réglées : les doigts appuient aux mêmes endroits que ceux des autres joueurs. La disposition ne
compte plus que dans la messagerie.
