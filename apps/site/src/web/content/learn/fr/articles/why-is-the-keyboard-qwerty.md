---
type: article
slug: why-is-the-keyboard-qwerty
locale: fr
translates: none
title: Pourquoi les claviers français sont-ils en AZERTY ?
summary: L’AZERTY est une adaptation du QWERTY américain, apparue en France à la fin du XIXe siècle. Personne ne sait qui l’a faite, ni pourquoi le A et le Q ou le Z et le W ont changé de place. Le QWERTY, lui, n’a pas été conçu pour ralentir la frappe. En 1907, un clavier pensé pour le français a échoué.
description: D’où vient le clavier AZERTY, ce qu’il doit au QWERTY, le mythe de la frappe ralentie, et les deux fois où la France a failli en changer.
category: layouts
sources:
  - title: On the Prehistory of QWERTY (Koichi et Motoko Yasuoka, ZINBUN 42, 2009/2010)
    url: https://repository.kulib.kyoto-u.ac.jp/server/api/core/bitstreams/dc434be9-80cd-499b-a984-f9fa35954c3b/content
    publisher: Université de Kyoto
    accessed: 2026-12-24
  - title: AZERTY
    url: https://fr.wikipedia.org/wiki/AZERTY
    publisher: Wikipédia
    accessed: 2026-12-24
  - title: ZHJAYSCPG
    url: https://fr.wikipedia.org/wiki/ZHJAYSCPG
    publisher: Wikipédia
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - qwerty
  - azerty
  - dvorak
  - same-finger-bigram
related:
  - article:dvorak-claims-and-the-fable-of-the-keys
  - article:what-is-keyboard-layout-optimization
  - article:how-to-choose-a-keyboard-layout
  - article:the-afnor-2019-azerty-standard
keywords:
  - pourquoi clavier azerty
  - origine du clavier azerty
  - azerty ou qwerty histoire
  - pourquoi le clavier n’est pas dans l’ordre alphabétique
  - qui a inventé l’azerty
pages:
  - lab-compare
---

L’AZERTY ressemble à un choix français. C’est surtout un QWERTY américain dont quelques lettres ont changé
de place, vers la fin du XIXe siècle, sans que l’on sache pourquoi. Pour le comprendre, il faut commencer
par le modèle.

## D’où vient le QWERTY ?

Deux chercheurs de l’université de Kyoto, Koichi et Motoko Yasuoka, ont suivi son histoire dans les
machines, les brevets et les journaux de l’époque. En 1868, la première machine de Christopher Latham
Sholes est envoyée au directeur d’une école de télégraphie de Chicago. Ses 28 touches sont rangées dans
l’ordre alphabétique, comme celles d’un petit piano.

Les lettres bougent ensuite à plusieurs reprises, en partie selon les besoins des télégraphistes. Remington met la machine
en vente en 1874, avec les lettres QWERTY déjà sur la rangée du haut. L’ordre actuel date de 1882. En 1898,
les grands fabricants américains l’ont tous adopté.

## A-t-il été conçu pour ralentir la frappe ?

Non, et c’est pourtant l’histoire la plus répétée. Les premiers clients recevaient du morse : ils devaient
écrire aussi vite que les messages arrivaient. Un clavier qui les aurait ralentis n’aurait servi à rien.

L’autre version veut que les lettres fréquentes aient été éloignées pour que les tiges ne se coincent pas.
Elle ne tient pas mieux. À l’intérieur de la machine de 1874, les tiges du E et du R étaient voisines. Ces deux lettres
forment pourtant l’une des paires les plus courantes de l’anglais.

## Qu’a changé l’AZERTY ?

Le A et le Q ont été échangés, le Z et le W aussi, et le M est passé à droite du L. D’après Wikipédia,
l’AZERTY apparaît en France dans la dernière décennie du XIXe siècle. Son auteur est inconnu, et la raison
de chacun de ces déplacements l’est aussi.

::figure{name="changes" printed="azerty" active="qwerty"}

On lit souvent que le A, si courant en français, aurait ainsi gagné une meilleure place. Pour une frappe à dix doigts,
c’est l’inverse : il a quitté la rangée de repos pour celle du dessus. Il représente
{{data:key_use.azerty.fr_wikipedia_1m.KeyQ}} des frappes d’un texte français, et la touche Q, qui a pris sa place sous
l’auriculaire, {{data:key_use.azerty.fr_wikipedia_1m.KeyA}}.

## L’AZERTY est-il adapté au français ?

Guère plus qu’un clavier tiré au hasard. Pour le vérifier, ses 26 lettres ont été redistribuées au hasard sur les mêmes
touches, 4 000 fois de suite. Chaque clavier a ensuite tapé le même million de phrases de Wikipédia en
français.

| Mesure                                              | AZERTY                                             | Moyenne des claviers tirés au hasard                      |
| --------------------------------------------------- | -------------------------------------------------- | --------------------------------------------------------- |
| Distance entre deux lettres successives, en touches | {{data:chance.azerty.fr_wikipedia_1m.distance}}    | {{data:chance.azerty.fr_wikipedia_1m.distance_random}}    |
| Paires de lettres tapées par un même doigt          | {{data:chance.azerty.fr_wikipedia_1m.same_finger}} | {{data:chance.azerty.fr_wikipedia_1m.same_finger_random}} |

Pour la distance, l’AZERTY fait un tout petit peu moins bien que la moyenne. Pour les
[suites d’un même doigt](article:how-to-avoid-same-finger-bigrams), ou [bigrammes de même doigt](term:same-finger-bigram), il bat
{{data:chance_rank.azerty.fr_wikipedia_1m.same_finger_beaten}} des claviers tirés au sort. C’est honnête, sans plus : les
dispositions conçues pour le français descendent entre 1 et 2,5 %.

Ce tableau ne compte que les paires de lettres. Les autres articles comptent toutes les touches, ponctuation
comprise, d’où des chiffres un peu différents.

## La France a-t-elle essayé d’en changer ?

Au moins deux fois, toujours d’après Wikipédia.

- **En 1907**, une commission de vingt experts menée par Albert Navarre propose un clavier pensé pour le
  français, le ZHJAY. Il arrive trop tard : les dactylos connaissent déjà le QWERTY et l’AZERTY. Il n’était pourtant pas mauvais. Parmi les {{data:ranks.fr.count}} dispositions pour le français de notre analyseur,
  c’est encore celle qui fait le moins travailler les auriculaires, avec {{data:first.fr.pinky_load.value}} des frappes.
- **En 1976**, l’AFNOR propose une version du QWERTY adaptée au français. Elle ne s’impose pas davantage.

En 2019, l’AFNOR a choisi une autre voie, avec un [AZERTY amélioré](article:the-afnor-2019-azerty-standard) qui
garde les lettres en place et range mieux les symboles. La même norme décrit aussi le [bépo](term:bepo).

## Pourquoi s’en sert-on encore ?

Parce que tout le monde l’a appris, et que chaque machine a repris le clavier de la précédente. Rien dans
un ordinateur ne l’impose. La disposition est un simple réglage, et l’article
[Quelle disposition de clavier choisir ?](article:how-to-choose-a-keyboard-layout) aide à s’y retrouver.
