---
type: post
slug: why-colemak-dh-moved-d-and-h
locale: fr
translates: 'a047229d6e6d'
title: Pourquoi Colemak-DH a déplacé le D et le H
summary: Colemak gardait le D et le H dans les colonnes centrales, que l’index atteint d’un mouvement de côté. L’auteur de Workman l’a critiqué en 2010, et Colemak-DH les a placés en 2014 là où l’index se replie vers le bas. Un modèle d’effort appuie ce choix, qui vaut aussi pour les consonnes du français.
description: Pourquoi Colemak a laissé le D et le H au centre, et ce que Workman et Mod-DH y ont changé. Comment un modèle d’effort en juge, et la leçon pour le français.
keywords:
  - colemak ou colemak-dh
  - différence colemak colemak-dh
  - colemak mod-dh
  - colemak colonnes centrales
  - workman ou colemak
  - modèle d’effort clavier
---

Colemak est l’une des alternatives au QWERTY les plus répandues. Sa variante la plus
connue n’existe pourtant que pour corriger une chose : la présence des lettres `D` et `H`
au milieu du clavier. Les déplacer semble un détail. Il a fallu pour cela une discussion
commencée en 2010, un nouveau modèle d’effort et plusieurs révisions. Ce billet raconte
pourquoi les colonnes centrales sont difficiles, comment
[Colemak-DH](term:colemak-dh) a choisi la place du D et du H, et ce que cela signifie pour
le français.

## La contrainte de Colemak : rester proche du QWERTY

[Colemak](term:colemak), publiée par Shai Coleman en 2006, a été conçue pour s’apprendre
facilement quand on tape déjà en QWERTY. Sa page « Easy to learn » en donne les règles.
Les touches restent « à une touche ou deux de leur position en
QWERTY »{en: a key or two away from their QWERTY position}, sauf E, P et Y. Deux touches
seulement changent de main, et les raccourcis comme Ctrl+Z, X, C et V ne bougent pas.

Avec ces règles, le `H` garde sa touche du QWERTY et le `D` se décale d’une touche, sur le
`G` du QWERTY. Tous deux se retrouvent dans les **colonnes centrales**, celles des touches
intérieures de chaque index (`T G B` et `Y H N` en QWERTY). Les pages de Colemak ne
justifient pas cette place. Elle ressemble à un effet secondaire de la règle « bouger le
moins possible »{fr: move as little as possible}, mais c’est notre lecture, pas celle de
son créateur.

## La critique : un mouvement de côté pour des lettres courantes

En 2010, OJ Bucao passe à Colemak et trouve que ses mains « bougent trop
latéralement »{en: moving too much laterally}. Le billet qui présente la disposition Workman
désigne le coupable : le `H`, à droite du `N` et du `E`. Taper `HE`, écrit Bucao,
« forçait la main à faire, depuis le poignet, un mouvement de torsion latérale très peu
naturel »{en: forced the hand to make a very unnatural sideways twisting motion from the wrist}.
Bucao voit dans `HE` le deuxième bigramme le plus fréquent de l’anglais, après `TH`. La
réponse de Workman a été de refaire toute la disposition, avec des lettres plus rares dans
les colonnes centrales.

Tout le monde n’était pas d’accord. Dans la discussion du forum Colemak sur Workman, Shai
conteste l’argument de la torsion : selon Shai, tordre le poignet, c’est mal taper.

Quatre ans plus tard, un utilisateur de Colemak, SteveP, a entendu la critique sans quitter
Colemak. Son message de novembre 2014, « Mod-DH for Colemak », dit que le `D`, à sa
nouvelle place, « est particulièrement agréable ». La page du projet explique que `D` et `H`
sont les 8e et 10e lettres les plus courantes de l’anglais. Colemak « les place
pourtant dans les colonnes centrales, ce qui impose un mouvement latéral de la
main »{en: places them in the centre columns, which means a lateral motion of the hand is required}.

## La solution : replier l’index au lieu de le tendre de côté

Mod-DH descend le `D` et le `H` sur la rangée du bas, sous les index :

- le `D` va sur la touche du bas de l’index gauche (le `V` du QWERTY, ou le `C` avec
  l’Angle Mod) ;
- le `H` s’échange avec le `M` et arrive donc sur le `M` du QWERTY, que l’index atteint en se
  repliant un peu depuis sa touche de repos ;
- le `G` retrouve sa place du QWERTY, et le `B` monte.

L’essentiel est là : **aucune lettre ne change de doigt**. Le faible taux de
[bigrammes de même doigt](term:same-finger-bigram) (SFB) de Colemak est conservé, et l’on ne
réapprend que quelques touches en venant de Colemak. D’après le projet, l’usage des colonnes
centrales diminue « d’environ la moitié ». Sur un clavier standard, Mod-DH s’appuie sur
l’[Angle Mod](term:angle-mod) ; le guide de DreymaR appelle ce duo « CurlAngle », « la norme
Colemak-DH des claviers à rangées
décalées »{en: the Colemak-DH standard for row-staggered keyboards}. L’histoire de ces
révisions, de DHm à DHk et retour, est racontée dans
[Le décalage des rangées n’est pas un défaut](post:row-stagger-canary-apt-angle-mod).

## Comment un modèle d’effort tranche

Pour dire « plus facile », il faut une mesure. Le projet Mod-DH a donc écrit un
**Typing Effort Model**, un modèle d’effort de frappe qui classe toutes les touches. En voici
les grandes idées, telles que le projet les présente :

1. **Les doigts ne se posent pas au centre des touches.** Le modèle part de la
   géométrie de l’Atreus, un clavier à colonnes décalées. Il situe le repos naturel de
   l’index environ un tiers de touche sous la rangée de repos, et celui du majeur un peu
   au-dessus. Ainsi, « le majeur atteint un peu plus facilement la rangée du haut, et l’index
   descend nettement plus facilement vers les touches C et
   M »{en: it's slightly easier for the middle finger to reach the upper row, and also significantly easier for the index finger to reach down the C and M keys}.
2. **Aller de côté coûte plus que se replier.** Un mouvement en travers de l’avant-bras
   déplace toute la main. Le modèle multiplie donc la distance latérale par 2,0, davantage
   que n’importe quel facteur de doigt (index 1,0, majeur 1,1, annulaire 1,3, auriculaire
   1,6).
3. **La distance suit la loi de Fitts.** L’effort croît avec le logarithme de la distance,
   mesurée jusqu’au point le plus proche d’une zone d’activation à l’intérieur de la touche,
   et non jusqu’à son centre.

Au total, le modèle préfère un court repli de l’index vers le bas à une extension de côté
vers la colonne centrale. La page de comparaison va jusqu’à dire des nouvelles places du D
et du H qu’elles sont « presque de la qualité d’une touche de
repos »{en: of almost home key quality}. Voilà l’argument en faveur du déplacement du `D` et du
`H`.

Le projet ne cache pas les limites de l’exercice. Sa page de comparaison précise que les
efforts et les pénalités sont des « estimations fondées sur l’expérience personnelle et des
discussions avec d’autres »{en: estimations based on personal experience and discussions with others}.
Elle signale que la notation récompense les emplacements que Mod-DH optimise. « Un
cynique pourrait même dire qu’il est facile de gagner une compétition quand on choisit son
propre système de
notation ! »{en: A cynic might even argue that it is easy to win a competition when you choose your own scoring system!},
ajoute-t-elle. Un modèle écrit par le concepteur de la disposition qu’il juge aura tendance à lui donner
raison. Mieux vaut le lire comme un énoncé clair d’hypothèses, et non comme une mesure des
mains.

::demo{name="lateral-stretch-visualiser"}

## Ce que voit notre analyseur

L’analyseur d’Ergopti n’a pas de grille d’effort par touche et ne peut donc pas reproduire
le modèle de Mod-DH. Il mesure en revanche l’[extension latérale](term:lateral-stretch-bigram),
c’est-à-dire les paires où un doigt va chercher la colonne intérieure de l’index ou les
touches extérieures d’un auriculaire. Sur un corpus anglais et un clavier ISO, cela donne :

| Extrait de Wikipédia en anglais (notre moteur) | Extension latérale                               | Bigrammes de même doigt                          |
| ---------------------------------------------- | ------------------------------------------------ | ------------------------------------------------ |
| QWERTY                                         | {{data:analysis.qwerty.lsb.en_wikipedia_1m}}     | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}     |
| Colemak                                        | {{data:analysis.colemak.lsb.en_wikipedia_1m}}    | {{data:analysis.colemak.sfb.en_wikipedia_1m}}    |
| Colemak-DH                                     | {{data:analysis.colemak_dh.lsb.en_wikipedia_1m}} | {{data:analysis.colemak_dh.sfb.en_wikipedia_1m}} |
| Workman                                        | {{data:analysis.workman.lsb.en_wikipedia_1m}}    | {{data:analysis.workman.sfb.en_wikipedia_1m}}    |

Comme Mod-DH ne fait passer aucune lettre à un autre doigt, son SFB devrait être le même que
celui de Colemak. C’est dans l’extension latérale que le changement se voit. Quant à la part
des colonnes centrales, le chiffre que citent à la fois Mod-DH et Workman, notre moteur ne la
mesure pas encore.

## Ce que cela signifie pour le français

Le français n’utilise pas les mêmes consonnes que l’anglais. Les lettres changent donc, mais
le raisonnement tient toujours. Une consonne fréquente n’a rien à faire là où la main doit se
déplacer de côté, et l’index descend plus facilement qu’il ne monte.

Le site d’Ergopti développe le même argument. En AZERTY et en QWERTY, dit-il, la touche `C`
est plus accessible que la touche `R`. « Il est en effet plus aisé de déplacer l’index gauche
vers le bas que vers le haut »{fr: the left index moves down more easily than up}. Pour la
même raison, sa version 2.0 a interverti la rangée du haut et celle du bas de la main droite.
Le majeur et l’annulaire, qui sont longs, montent plus facilement, et l’index, plus court,
descend mieux. Dans la disposition actuelle, le `D` est sur la touche `M` du QWERTY, l’endroit
même que Mod-DH a choisi pour le `H`. Les colonnes centrales restent à des touches moins
fréquentes comme `B`, `F`, `V`, `K`, `M` et le point.

Voici ce que donne la comparaison sur notre corpus français :

| Extrait de Wikipédia en français (notre moteur) | Extension latérale                               |
| ----------------------------------------------- | ------------------------------------------------ |
| AZERTY                                          | {{data:analysis.azerty.lsb.fr_wikipedia_1m}}     |
| Colemak-DH                                      | {{data:analysis.colemak_dh.lsb.fr_wikipedia_1m}} |
| Bépo                                            | {{data:analysis.bepo.lsb.fr_wikipedia_1m}}       |
| Ergopti                                         | {{data:analysis.ergopti.lsb.fr_wikipedia_1m}}    |

Colemak-DH a été conçue pour l’anglais, et sa ligne en français n’est donc qu’une curiosité.
Le billet [Ce que le français demande à une disposition](post:what-french-needs-from-a-layout)
traite la question dans son ensemble.

## Ce qu’il faut retenir

- Colemak a laissé le `D` et le `H` dans les colonnes centrales, très probablement pour rester
  proche du QWERTY.
- L’auteur de Workman a critiqué en 2010 le mouvement de côté de `HE` ; Mod-DH l’a corrigé en
  2014 sans sortir de Colemak ni faire changer une lettre de doigt.
- Le modèle d’effort de Mod-DH place les touches du bas de l’index devant les colonnes
  centrales, et son auteur reconnaît qu’il favorise les choix du mod.
- La même idée, l’index vers le bas plutôt que de côté, a façonné la place des consonnes
  françaises dans Ergopti.
