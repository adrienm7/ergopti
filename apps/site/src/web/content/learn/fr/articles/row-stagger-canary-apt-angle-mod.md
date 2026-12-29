---
type: article
slug: row-stagger-canary-apt-angle-mod
locale: fr
translates: 'ba08f4ea7822'
title: Le décalage des rangées selon Canary, APT et l’Angle Mod
summary: Les rangées de la plupart des claviers sont décalées. Certaines dispositions y voient un défaut à corriger avec l’Angle Mod ; Canary s’en sert aussi, en plaçant des lettres sur les touches que le décalage rapproche. Une disposition faite pour un clavier peut donc moins bien convenir à un autre.
description: Comment Canary et APT tiennent compte des rangées décalées, ce que change l’Angle Mod, et pourquoi une disposition change de score avec le clavier.
keywords:
  - angle mod clavier
  - disposition canary
  - disposition apt
  - clavier rangées décalées
  - clavier orthogonal ou décalé
  - angle mod iso
---

Sur presque tous les claviers d’ordinateurs, portables ou de bureau, les rangées
glissent vers la droite à mesure que l’on descend. Ce [décalage des
rangées](term:row-stagger) vient des machines à écrire. Certains concepteurs de
dispositions y voient un défaut, qu’ils corrigent en changeant de doigté. D’autres en
tirent aussi parti, car quelques touches se retrouvent plus près des doigts que sur une
grille. Cet article présente deux dispositions anglaises qui font les deux, et ce que voit
notre analyseur quand on change de clavier.

## Deux façons de voir ce décalage

Avec les doigts de la main gauche sur la rangée de repos, il suffit de descendre d’une
rangée pour le sentir. Sur un clavier à rangées décalées, celle du bas est déportée
d’une demi-touche ou plus vers la droite. La main gauche doit se tordre vers l’extérieur
pour presser la « bonne » touche, tandis que la main droite va un peu vers l’intérieur.
Pour une même rangée, les deux mains ne font donc pas le même mouvement.

Deux réactions se défendent :

1. **Annuler le problème**, en changeant le doigt qui presse chaque touche en bas à
   gauche, pour que le poignet gauche se redresse. C’est l’idée de
   l’[Angle Mod](term:angle-mod), popularisé par les utilisateurs de Colemak.
2. **Profiter de la forme**, en plaçant des lettres utiles sur les touches que le
   décalage rapproche.

Les dispositions qui suivent font les deux. Elles viennent de la communauté Alternate
Keyboard Layouts (AKL), dont les concepteurs publient leur raisonnement dans leurs
fichiers README.

## Canary : conçue pour le décalage, Angle Mod compris

Canary est une disposition anglaise créée ensemble par des membres de la communauté AKL
et publiée dans le dépôt `Apsu/Canary`. Elle existe en deux formes officielles : une
version pour rangées décalées, à utiliser avec l’Angle Mod, et une version pour claviers
[orthogonaux](term:ortholinear-keyboard) (<span lang="en">ortholinear</span>), dont les
touches forment une grille.

Son README est d’une clarté peu commune sur le décalage, auquel il trouve des effets
négatifs et des effets positifs. Les effets positifs concernent les touches autour de la
position de repos de chaque index :

```text
 T    N
D G  M H
```

En bas, `G` est la touche voisine de `T`, et `M` celle de `N`. Comme la rangée est
décalée, toutes deux sont tout près des touches de repos des index. La distance « est
bien plus faible que si les rangées n’étaient pas décalées »{en: is much lower than if
the rows weren't staggered}, dit le README. Canary y place donc des lettres de fréquence
moyenne. Elle met aussi `D` et `H` sur « la plus forte des deux positions de la rangée
du bas »{en: the stronger of the two bottom row positions}, comme dans Colemak-DH.
L’index peut s’y replier un peu. Restent les touches que le README juge les plus
difficiles à atteindre avec des rangées décalées, celles de `B` et de `Y` en QWERTY.
Elles reçoivent les lettres les plus rares, `Q` et `Z`.

L’Angle Mod fait le reste, et le README y insiste en des termes forts : « Il est très
très important d’utiliser le doigté de l’Angle Mod avec Canary. Toute l’optimisation
poussée en dépend entièrement. »{en: It is very very important for you to use the Angle
Mod fingerings on Canary. All of the heavy optimization completely depends on it.} La
page du glossaire sur l’[Angle Mod](term:angle-mod) décrit ce doigté. L’annulaire y
prend le `Z` de QWERTY, le majeur le `X`, et l’index le `C` et le `V`.

La version orthogonale ne se contente pas de reporter les mêmes lettres sur une grille.
Comme les touches de ces « creux » n’y sont plus proches, `G` et `M` remontent sur la
rangée de repos et d’autres touches intérieures permutent. Autrement dit, les auteurs de
Canary ont considéré le clavier comme une partie de la conception. Une lettre bien
placée sur un clavier ne l’est pas forcément sur un autre.

## APT : garder les colonnes, déplacer les lettres

APTv3, d’Apsu, part de deux dispositions plus anciennes, MTGAP et CTGAP. Son README
contient une courte partie sur l’Angle Mod qui en explique très simplement le mécanisme.
Le point de départ est un clavier à rangées décalées. Les touches en bas à gauche y «
peuvent être difficiles à presser avec les doigts des rangées de repos et du haut des
mêmes colonnes »{en: can be difficult to press with the same fingers used for the
home/top row in the same columns}. La modification « décale les 5 premières lettres de
la rangée du bas de 1 place vers la gauche »{en: rotates the first 5 letters in the
bottom row left by 1 spot}. La lettre la plus à gauche passe alors à la place du `B` de
QWERTY.

La phrase décisive vient ensuite : il faut aussi changer de doigts, « pour conserver les
relations entre SFB et colonnes »{en: so the SFB/column relationships are maintained}.
Les SFB sont les bigrammes de même doigt, deux touches tapées à la suite par le même
doigt. Les deux formes d’APTv3, de base et avec l’Angle Mod, le montrent :

```text
Base:                    Angle Mod:
w g d f b  q l u o y     w g d f b q l u o y
r s t h k  j n e a i      r s t h k j n e a i
x c m p v  z , . ' /       c m p v x z , . ' /
```

Dans la seconde forme, `c` revient à l’annulaire, `m` au majeur, et `p`, `v` et `x` à
l’index. Chaque lettre reste sur le doigt qui la tapait avant, sauf le `x`, qui est
rare. Les lettres qui partagent un doigt ne changent donc presque pas, et les [bigrammes
de même doigt](term:same-finger-bigram) non plus. Ce qui change, c’est la distance que
la main parcourt pour les atteindre, et la direction qu’elle prend.

C’est toute l’élégance de l’Angle Mod : il soulage le poignet sans presque rien coûter
dans les statistiques de même doigt. C’est aussi pour cela qu’un analyseur doit
connaître le doigté. Lue avec l’ancien doigté, une disposition adaptée à l’Angle Mod
paraît ratée.

## D’autres concepteurs publient une version par clavier

On retrouve ce raisonnement ailleurs. Gallium, une autre disposition de la communauté
AKL, a une version « Rowstag » et une version « Colstag », pour rangées et pour colonnes
décalées. Son README précise que ces variantes sont « une simple préférence, peut-être
légèrement meilleure sur le type de clavier correspondant »{en: simply a preference that
may be slightly better on their respective keyboard types}. Les deux fonctionnent sur
les deux claviers, ajoute-t-il. Son fichier Kanata contient aussi des versions avec
l’Angle Mod pour les claviers ANSI à rangées décalées.

Rien de tout cela ne dit « quel clavier est le meilleur »{en: which board is best}. La
question à laquelle ces versions répondent est plus étroite : pour quel clavier cette
disposition a-t-elle été réglée ? Un bon README le précise.

## Ce que voit notre analyseur quand le clavier change

Le moteur d’analyse d’[Ergopti Lab](page:lab-compare) place chaque touche selon la
géométrie réelle d’un clavier. Il connaît un clavier ISO, un clavier ANSI et un clavier
`ortho`, la géométrie ISO sans le décalage. S’y ajoute un doigté `iso_angle`, où `Z`
revient à l’annulaire, `X` au majeur et `C` à l’index. Une disposition de la
bibliothèque faite pour l’Angle Mod, comme Canary, est analysée avec ce doigté quand on
choisit ISO.

::demo{name="keyboard-geometry-switcher"}

Parmi les tests de propriétés du moteur, deux montrent ce que le décalage change
vraiment. Ils sont décrits dans l’article [Comment nous testons un analyseur de
dispositions](article:testing-a-layout-analyzer).

- **Le test du miroir** retourne une disposition de 30 touches de gauche à droite. Sur le
  clavier orthogonal, la disposition et son miroir donnent les mêmes mesures, mains
  échangées, à l’exception des raccourcis de la main gauche. Sur ISO, seules la
  [distance parcourue](term:travel-distance) et la distance parcourue par un même doigt
  bougent : le décalage n’est pas symétrique, donc les trajets de la disposition
  retournée sont différents.
- **Le test de l’échange de rangées** intervertit la rangée du haut et celle du bas.
  Toutes les mesures qui ne dépendent que du doigt restent les mêmes. C’est le cas des
  bigrammes et des skipgrammes de même doigt (ces derniers ont une touche entre les
  deux). Les roulements, l’alternance, les redirections et la charge des doigts ne
  changent pas non plus. Seules les mesures qui lisent la géométrie peuvent voir le
  changement.

Mis ensemble, ces tests disent une chose simple. Le décalage ne change pas quel doigt
tape quoi, mais la distance et la direction de chaque trajet. Un score fondé surtout sur
les doigts remarquera à peine le clavier ; un score qui mesure la distance, oui.

## Ergopti sur ISO : un gain de confort que les comptes ne voient pas

[Ergopti](page:ergopti) est une disposition pour le français et l’anglais, conçue pour
les claviers ISO complets. Sa version 2.0 est un bon exemple, en vrai, du test de
l’échange de rangées. Le changement était simple : la rangée inférieure de la main
droite a été intervertie avec la rangée supérieure, ce qui a fait bouger 8 touches.

Le journal des versions ne s’en cache pas : ce changement n’améliore même pas le taux de
SFB, car les touches de chaque doigt restent les mêmes. Il a été fait pour le confort :
`TH` et `SH` sont devenus beaucoup plus confortables sur ISO, `ND` aussi, et `M` s’est
rapproché de `P`. L’explication tient à la longueur des doigts. Le majeur et l’annulaire
sont longs et atteignent plus facilement la rangée du haut que celle du bas. L’index est
un peu plus court, et la rangée du bas lui convient mieux. C’est aussi pour cela que la
touche ★ de la version étendue est sous l’index gauche, sur la rangée du bas et non sur
celle du haut.

Le concepteur d’Ergopti a donc fait un changement que les comptes de même doigt ne
pouvaient pas récompenser. C’était une affaire de forme de la main, sur un type de
clavier précis. C’est le même raisonnement que celui des « creux » de Canary, appliqué
au français et à l’anglais sur ISO.

## Alors, rangées décalées ou grille ?

Il n’y a pas de réponse unique, et les concepteurs cités ici ne prétendent pas en avoir
une. Quelques conseils pratiques se dégagent de leurs README et des tests :

1. **Vérifier pour quel clavier la disposition a été réglée.** La version de Canary pour
   rangées décalées suppose l’Angle Mod ; sa version orthogonale est un autre
   arrangement.
2. **Vérifier le doigté.** D’après le README de Canary, une disposition faite pour
   l’Angle Mod perd ce pour quoi elle a été optimisée si on la tape avec l’ancien doigté.
3. **Ne pas comparer des distances d’un clavier à l’autre.** Une même disposition ne
   fait pas parcourir les mêmes trajets sur ISO et sur une grille, comme le montre le
   test du miroir.
4. **Compter sur les mesures qui ne dépendent que du doigt.** Les bigrammes de même
   doigt, les roulements et la charge des doigts ne dépendent pas du décalage, et se
   comparent donc équitablement entre des claviers de même doigté.

Pour qui passe d’un ordinateur portable à un clavier en deux parties, mieux vaut essayer
la disposition sur les deux dans le Lab avant de se décider. L’article sur les [claviers
orthogonaux et en deux parties](article:what-are-ortholinear-and-split-keyboards)
explique le côté matériel.
