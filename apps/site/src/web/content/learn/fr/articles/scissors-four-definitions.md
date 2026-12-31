---
type: article
slug: scissors-four-definitions
locale: fr
translates: 'a3de7bf498b6'
title: 'Ciseaux : un mot, quatre définitions'
summary: 'Tous les analyseurs comptent des « ciseaux », mais pas les mêmes mouvements. Pour les uns, c’est le doigt long qui descend ; pour d’autres, tout saut de deux rangées, ou même d’une seule entre auriculaire et annulaire. Le taux d’une disposition peut être plusieurs fois plus élevé ailleurs, sans qu’aucun outil ait tort.'
description: Pourquoi le taux de ciseaux d’une même disposition varie tant d’un analyseur à l’autre, du guide AKL et d’Oxeylyzer à Ergo-L et Ergopti.
keywords:
  - ciseau clavier définition
  - ciseaux disposition de clavier
  - demi-ciseau clavier
  - bigramme en ciseau
  - analyseur de disposition ciseaux
  - auriculaire annulaire clavier
---

Les doigts n’ont pas tous la même longueur. Quand un doigt court monte pendant qu’un
doigt long de la même main se replie vers le bas, le mouvement paraît crispé : c’est ce
que l’on appelle un [ciseau](term:scissor). Tous les analyseurs sérieux le chiffrent,
mais ils ne sont pas d’accord sur les mouvements à compter. Cet article met côte à côte
quatre définitions et montre pourquoi le chiffre d’une même disposition peut varier de
plusieurs fois d’un outil à l’autre.

## Pourquoi le mot est difficile à cerner

Le Keyboard Layouts Doc, un grand guide écrit par la communauté AKL (dispositions de
clavier alternatives), le dit sans détour. Un simple
[saut de rangée](term:row-jump), où un doigt quelconque monte pendant qu’un autre
descend, est facile à définir. Les ciseaux, eux, « sont intrinsèquement subjectifs, car
tout le monde ne sera pas d’accord sur les mouvements de haut en bas confortables ou non »{en: are intrinsically subjective as not everyone will agree on
which up-down motions are comfortable or not}. On s’entend donc sans peine sur un nombre
de sauts de rangée, mais il sanctionne aussi beaucoup de mouvements qui ne gênent pas.
La plupart des concepteurs ne pénalisent par conséquent que _certains_ de ces
mouvements, et c’est sur ce « certains » que les outils se séparent.

Quatre questions suffisent à fixer une définition :

1. **Combien de rangées d’écart ?** Deux seulement, ou une aussi ?
2. **Dans quel sens ?** Seulement quand le doigt le plus long est en bas, ou dans les
   deux sens ?
3. **Quelles paires de doigts ?** Les voisins seulement, ou aussi des doigts séparés par
   un autre ?
4. **Quels cas particuliers ?** L’auriculaire et l’annulaire ont souvent droit à un
   traitement à part.

## Définition 1 : la règle du « mauvais ordre » (guide AKL)

Pour le guide, un **ciseau complet** réunit deux touches à deux rangées d’écart, où « le
doigt qui préfère être plus haut ne l’est pas »{en: the finger that prefers being higher
is not}. Il énumère les cas : le majeur plus bas que n’importe quel autre doigt, ou
l’annulaire plus bas que l’auriculaire ou l’index. Les paires de doigts non voisins
comptent, mais le guide précise que les voisins importent le plus. La même chose avec une
seule rangée d’écart est un [demi-ciseau](term:half-scissor), « bien moins
problématique »{en: much less problematic}.

Le guide évoque ensuite des mouvements que certains ajouteraient malgré tout, comme
l’auriculaire plus bas que l’annulaire, ou l’annulaire plus bas que le majeur. Il note
aussi que l’angle compte : un ciseau très incliné se ressent comme un ciseau, un ciseau
plus plat plutôt comme une [extension latérale](term:lateral-stretch-bigram).

## Définition 2 : tout saut de deux rangées entre voisins (Oxeylyzer)

Le README d’Oxeylyzer présente les ciseaux comme « un motif un peu
approximatif »{en: kind of a loosey goosey pattern}. Ce sont des touches voisines « qui
sautent de 2 rangées vers le haut ou vers le bas »{en: jumping up or down 2 rows}. Il donne
pour exemples, en QWERTY, `u,`, `ex` et `qx`. L’outil retire quelques paires (`im`, `in` et,
avec l’Angle Mod, `ec` en QWERTY) et en ajoute deux (`qs` et `pl` en QWERTY). Le sens du
saut n’a ici, le plus souvent, aucune importance.

En QWERTY, dans `ex`, `E` revient au majeur gauche, sur la rangée du haut, et `X` à
l’annulaire gauche, sur la rangée du bas. Comme le doigt le plus long est en haut, la
règle du mauvais ordre du guide AKL n’y voit pas de ciseau complet. Oxeylyzer, si.

Le guide mentionne aussi keysolve, un outil de la communauté qui s’écarte de sa propre
règle sur un point. Cet outil compte comme ciseau toute paire annulaire–majeur, quel que soit le
doigt le plus haut. Nous n’avons pas pu ouvrir le code source de keysolve et nous nous en
remettons donc à cette description.

## Définition 3 : tout saut de deux rangées, plus auriculaire–annulaire (Ergo-L)

Le glossaire d’Ergo-L définit le ciseau comme un bigramme « nécessitant un changement de
rangée inconfortable »{fr: needing an uncomfortable row change}, avec pour exemple `cr`
en QWERTY ou en AZERTY. Le code de son analyseur ratisse plus large que le guide :

- il compte deux touches quelconques d’une même main, tapées par des doigts différents,
  à deux rangées d’écart ou plus, que ces doigts soient voisins ou non ;
- pour l’auriculaire et l’annulaire, il compte tout changement de rangée, sauf
  l’auriculaire sur la rangée de repos avec l’annulaire sur la rangée du haut. Un
  commentaire du code dit que `aw`, en QWERTY, « ne pose pas de
  problème »{en: is fine} ;
- un ciseau qui oblige en plus à s’étirer vers une colonne extérieure ou intérieure est
  signalé comme **ciseau étendu**.

Sur la page d’Ergo-L, `qs` en QWERTY (auriculaire en haut, annulaire au repos) est donc
un ciseau, alors que `aw` n’en est pas un.

## Définition 4 : le doigt long en bas, entre voisins seulement (Ergopti)

L’analyseur d’Ergopti reprend la règle d’ordre du guide AKL, mais répartit les cas entre
trois mesures :

- `scissors` : une même main, des doigts voisins, et le doigt le plus long placé deux
  rangées ou plus sous le plus court. Du plus long au plus court, ce sont le majeur,
  l’annulaire, l’index et l’auriculaire ;
- `half_scissors` : la même chose, à une rangée d’écart ;
- `pinky_ring` : toute paire auriculaire–annulaire d’une même main, y compris sur la même
  rangée, comme `pinky_ring_bigrams` dans Oxeylyzer.

Un ciseau auriculaire–annulaire d’une rangée compte donc à la fois dans `half_scissors`
et dans `pinky_ring`. Tout ciseau est par ailleurs un saut de rangée.

## Les mêmes paires sous quatre règles

Voici le sort de quelques paires du QWERTY. « Oui » veut dire que la règle compte la
paire comme un ciseau, quel qu’en soit le type.

| Paire en QWERTY | Doigts et rangées                             | Guide AKL     | Oxeylyzer    | Ergo-L          | Ergopti                    |
| --------------- | --------------------------------------------- | ------------- | ------------ | --------------- | -------------------------- |
| `cr`            | majeur en bas, index en haut                  | oui (complet) | oui          | oui             | oui (`scissors`)           |
| `ex`            | majeur en haut, annulaire en bas              | non           | oui          | oui             | non                        |
| `qs`            | auriculaire en haut, annulaire au repos       | oui (demi)    | oui (ajouté) | oui             | oui (demi et `pinky_ring`) |
| `aw`            | auriculaire au repos, annulaire en haut       | non           | non          | non (exception) | `pinky_ring` seulement     |
| `xr`            | annulaire en bas, index en haut (non voisins) | oui (complet) | non          | oui             | non                        |

Chaque colonne, lue de haut en bas, donne un total différent. Une disposition riche en
mouvements comme `ex` paraît bonne selon une règle et mauvaise selon une autre.

::demo{name="scissor-visualiser"}

## Pourquoi un même chiffre peut varier de plusieurs fois

Appliquées à un texte entier, ces règles creusent l’écart. Compter les deux sens double à
peu près le nombre de paires candidates, et compter les doigts non voisins en ajoute
encore. À eux seuls, les mouvements d’une rangée entre auriculaire et annulaire ajoutent
une famille fréquente. En plus, chaque outil divise par un total différent et lit
un corpus différent, comme l’explique
[Comment nous mesurons les SFB](article:how-we-measure-sfb) à propos des bigrammes de même
doigt.

Nos propres chiffres, pour un corpus par ligne et sur le clavier ISO, donnent une idée des
proportions entre les trois parties de notre règle :

| Notre moteur                     | Ciseaux complets                                      | Demi-ciseaux                                               | Auriculaire–annulaire                                   |
| -------------------------------- | ----------------------------------------------------- | ---------------------------------------------------------- | ------------------------------------------------------- |
| QWERTY, Wikipédia en anglais     | {{data:analysis.qwerty.scissors.en_wikipedia_1m}}     | {{data:analysis.qwerty.half_scissors.en_wikipedia_1m}}     | {{data:analysis.qwerty.pinky_ring.en_wikipedia_1m}}     |
| Colemak-DH, Wikipédia en anglais | {{data:analysis.colemak_dh.scissors.en_wikipedia_1m}} | {{data:analysis.colemak_dh.half_scissors.en_wikipedia_1m}} | {{data:analysis.colemak_dh.pinky_ring.en_wikipedia_1m}} |
| AZERTY, Wikipédia en français    | {{data:analysis.azerty.scissors.fr_wikipedia_1m}}     | {{data:analysis.azerty.half_scissors.fr_wikipedia_1m}}     | {{data:analysis.azerty.pinky_ring.fr_wikipedia_1m}}     |
| Ergopti, Wikipédia en français   | {{data:analysis.ergopti.scissors.fr_wikipedia_1m}}    | {{data:analysis.ergopti.half_scissors.fr_wikipedia_1m}}    | {{data:analysis.ergopti.pinky_ring.fr_wikipedia_1m}}    |

Le taux de « ciseaux » d’un autre outil se compare à la colonne qui correspond à sa règle,
et même ainsi, seulement de façon approximative.

## Le clavier change aussi la réponse

Les ciseaux sont une affaire de rangées, et la forme du clavier compte donc. Sur un clavier
aux rangées décalées, la rangée du bas est très inclinée pour la main gauche. Le guide
AKL note que certains ciseaux y sont plus désagréables pour cette raison.
L’[Angle Mod](term:angle-mod) décale d’une touche les lettres en bas à gauche, ce qui
change l’angle d’une paire. Sur un [clavier orthogonal](term:ortholinear-keyboard)
(ortholinear), les mêmes lettres donnent d’autres mouvements.

L’histoire d’Ergopti en est un exemple : en version 2.0, les rangées du haut et du bas de
la main droite ont été interverties. Le majeur et l’annulaire, qui sont longs, atteignent en
effet plus facilement le haut que le bas, alors que l’index, plus court, descend plus
facilement. C’est un raisonnement sur les ciseaux, sans le mot. L’influence du décalage des
rangées sur les dispositions est racontée dans
[Le décalage des rangées n’est pas un défaut](article:row-stagger-canary-apt-angle-mod).

## À quelle définition se fier ?

Aucune n’est fausse. Elles traduisent des opinions différentes sur la main :

- pour le guide AKL et Ergopti, « les doigts longs préfèrent être plus
  haut »{en: longer fingers prefer to be higher} ;
- pour Oxeylyzer, « les grands sauts entre voisins sont désagréables, quel que soit leur
  sens »{en: big jumps between neighbours feel bad, whichever way} ;
- pour Ergo-L, « l’auriculaire et l’annulaire sont fragiles, et tout saut de deux rangées
  fait mal »{en: the pinky and ring finger are fragile, and any two-row jump hurts}.

Quand un taux de ciseaux pèse dans un choix, il faut savoir quelle règle l’a produit. Le
mieux reste de taper soi-même les paires en question, car ce sont les mains qui ont le
dernier mot sur ce qui les crispe.

## Ce qu’il faut retenir

- Les « ciseaux » n’ont pas de définition unique ; quatre règles courantes diffèrent sur
  les rangées, le sens, les paires de doigts et les mouvements auriculaire–annulaire.
- En QWERTY, `ex` est un ciseau pour Oxeylyzer et Ergo-L, mais pas pour le guide AKL ni
  pour Ergopti.
- Ergopti répartit sa règle entre ciseaux complets, demi-ciseaux et paires
  auriculaire–annulaire.
- Les taux de ciseaux ne se comparent qu’avec le même outil, le même corpus et le même
  clavier.
