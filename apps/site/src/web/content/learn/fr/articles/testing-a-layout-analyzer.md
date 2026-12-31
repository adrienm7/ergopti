---
type: article
slug: testing-a-layout-analyzer
locale: fr
translates: '4b2f284a2bf8'
title: Comment nous testons un analyseur de dispositions
summary: L’erreur d’un analyseur se cache derrière un pourcentage crédible. Pour vérifier celui d’Ergopti, nous comptons à la main de tout petits textes. Nous retournons aussi une disposition ou un texte, pour contrôler ce qui doit rester identique. Enfin, nous comparons avec les valeurs publiées par d’autres outils.
description: Comment nous vérifions l’analyseur d’Ergopti avec des exemples comptés à la main, des dispositions en miroir, des textes à l’envers et d’autres outils.
keywords:
  - analyseur de disposition de clavier
  - fiabilité analyseur clavier
  - tester un analyseur de clavier
  - test métamorphique
  - calcul sfb clavier
  - pourquoi les analyseurs de clavier diffèrent
---

Un [analyseur de dispositions](term:layout-analyzer) affiche des chiffres comme « 1,2 %
de bigrammes de même doigt »{en: 1.2 % same-finger bigrams}. Il s’agit de paires de
touches différentes, tapées à la suite par le même doigt. Personne ne peut vérifier un
tel chiffre à l’œil. Si le code range une paire de touches dans la mauvaise classe, le
résultat reste un pourcentage crédible, mais faux. Comment savoir, alors, que
l’analyseur d’Ergopti compte bien ce qu’il prétend compter ? Nous le testons à trois
niveaux, du plus petit au plus grand.

## Niveau 1 : de tout petits textes comptés à la main

Le premier niveau est un fichier de courts exemples, dont la réponse a été calculée à la
main à partir de la définition de la mesure. Il en contient quelques dizaines. En voici
trois, tous réels, en QWERTY sur un clavier ISO :

| Texte | Résultat attendu                                                  | Pourquoi                                                |
| ----- | ----------------------------------------------------------------- | ------------------------------------------------------- |
| `ed`  | 100 % de [bigrammes de même doigt](term:same-finger-bigram) (SFB) | `e` et `d` sont tous deux sous le majeur gauche         |
| `ee`  | 0 % de SFB, 100 % de répétitions de touche                        | deux fois la même touche est une répétition, pas un SFB |
| `as`  | 100 % de roulements vers l’intérieur                              | auriculaire gauche puis annulaire gauche, vers l’index  |

Ces exemples fixent chaque définition sur un cas où tout le monde voit la réponse. Ils
attrapent les erreurs simples : un mauvais doigt, une répétition comptée comme un SFB, un
roulement dans le mauvais sens. Ce qu’ils ne peuvent pas attraper, c’est une règle qui ne
se trompe que sur des paires rares, absentes d’un texte aussi court.

## Niveau 2 : des tests qui savent ce qui ne doit pas changer

Pour un texte entier, impossible de calculer la réponse à la main. En revanche, on sait
souvent comment elle doit se comporter quand on modifie l’entrée de façon contrôlée. T.
Y. Chen et ses collègues ont appelé cela le [test
métamorphique](https://arxiv.org/abs/2002.12543). Notre test de propriétés l’applique au
premier chapitre d’_Alice au pays des merveilles_, en anglais. Le texte est passé en
minuscules et réduit aux 30 touches du bloc principal de lettres, sur lequel sont
placées QWERTY et Colemak-DH.

### Le miroir

On prend une disposition et on la retourne de gauche à droite : les touches de
l’auriculaire gauche passent à l’auriculaire droit, et ainsi de suite. Sur un clavier
[orthogonal](term:ortholinear-keyboard) (<span lang="en">ortholinear</span>), où les deux
mains ont la même géométrie, toutes les mesures doivent rester égales, les parts des deux
mains étant échangées.

Une exception est prévue : `shortcut_left`, qui récompense les raccourcis avec Ctrl sous
la main gauche ([pourquoi](article:keeping-shortcuts-on-the-left)). Le test exige que cette
mesure change, si bien qu’un miroir qui ne modifierait rien échouerait.

Sur un clavier ISO ordinaire, les rangées sont décalées et ne sont pas symétriques. Seules
les deux mesures de distance parcourue, en millimètres, ont alors le droit de différer. Si
autre chose bougeait, c’est qu’une règle dépendrait de la main sans raison.

### L’échange de rangées

On intervertit cette fois la rangée du haut et celle du bas dans chaque colonne. Chaque
touche garde son doigt, donc toutes les mesures qui dépendent seulement du doigt utilisé
doivent rester les mêmes. C’est vrai des bigrammes et des skipgrammes de même doigt (ces
derniers ont une touche entre les deux), des répétitions et des changements de main.
C’est vrai aussi des roulements, de l’[alternance](term:alternation), des redirections
et de la charge des doigts.

Le test vérifie aussi qu’une mesure qui dépend de la rangée, comme l’usage de la rangée de
repos ou les ciseaux, a bien bougé. Comme le dit son propre commentaire, une vérification
qui ne peut pas échouer ne prouve rien.

### Le texte à l’envers

On lit le texte de la fin vers le début. Un [roulement](term:roll) vers l’intérieur comme
`as` devient `sa`, vers l’extérieur : les deux sens doivent donc s’échanger exactement.
Toutes les autres mesures de bigrammes et de trigrammes doivent rester les mêmes, car
retourner un texte ne change pas les doigts qui se suivent, seulement leur ordre.

Une mesure bouge pourtant : `hand_run`, celle des [suites tapées d’une même
main](term:same-hand-run). Ce n’est pas un bug, et la raison mérite quelques lignes.

### Pourquoi ces suites ne sont pas symétriques dans le temps

L’analyseur ne garde pas le texte entier, mais des tables de [n-grammes](term:n-gram) :
combien de fois apparaît chaque caractère, chaque paire et chaque triplet. Or une suite
tapée d’une même main peut compter six ou dix touches, donc plus qu’un triplet.
L’analyseur estime sa longueur en enchaînant les tables : à partir de chaque paire et de
chaque triplet, il évalue la probabilité que la suite continue. Cette chaîne se construit
vers l’avant, d’une touche à la suivante. Lu à l’envers, le même texte donne des
estimations un peu différentes. Pour des longueurs exactes, il faudrait des n-grammes plus
longs, que le format du corpus n’enregistre pas. Le test laisse donc `hand_run` bouger de
2 % au plus entre un texte et son inverse, et considère tout écart plus grand comme un
échec.

### Les partitions et un second comptage tout simple

Deux autres vérifications complètent ce niveau :

- **Les partitions.** Chaque paire de touches entre dans une seule classe : bigramme de
  même doigt, répétition, changement de main, roulement vers l’intérieur ou roulement
  vers l’extérieur. La somme de ces cinq parts doit faire 100 %, et celle des six
  classes de trigrammes aussi.
- **L’oracle.** Un petit code séparé, dans le test, compte directement dans le texte les
  SFB, les répétitions, les changements de main et l’alternance. Il le fait de la façon
  la plus simple possible, selon les définitions du Keyboard Layouts Doc de la
  communauté. L’analyseur doit retrouver ses résultats à la précision des nombres à
  virgule flottante.

Ce second comptage a servi. Notre alternance comprend les trigrammes de type
gauche-droite-gauche dont la première et la dernière touche partagent un doigt. Certains
outils, comme cmini et Oxeylyzer, les affichent à part. La formulation de notre document
de conception laissait le doute ; il le dit maintenant clairement. Le test n’a pas
trouvé un bug dans le code, mais un trou dans les mots.

## Niveau 3 : les chiffres des autres outils

Le dernier niveau compare avec d’autres analyseurs. Pour notre étude des analyseurs
publics, nous en avons fait tourner beaucoup sur les mêmes textes, puis nous avons comparé
leurs résultats à nos reproductions de leurs mesures. Pour plusieurs d’entre eux, dont
cmini et a200, la reproduction est identique à la précision des nombres à virgule
flottante. Pour les autres, l’écart qui reste est expliqué, par exemple par l’arrondi
affiché par l’outil ou par une fonction approchée à partir de n-grammes plus courts.

Le test de propriétés ajoute une vérification sur des valeurs publiées. L’analyseur
d’Ergo-L calcule ses statistiques à partir de ses propres tables pour l’anglais et le
français. Nous chargeons ces mêmes tables dans notre analyseur et nous mesurons QWERTY.
Nos parts de SFB et de répétitions doivent rester à une distance limitée des valeurs
publiées par Ergo-L. Elles ne sont pas égales et n’ont pas à l’être. Ergo-L divise par
toutes les paires de caractères, y compris celles que la disposition ne sait pas taper,
alors que notre analyseur écarte ces dernières. Un écart au-delà de cette limite
voudrait dire qu’une de nos définitions a bougé.

C’est pour cela que nous ne comparons jamais directement le chiffre d’un outil à celui
d’un autre. Chacun divise par un total différent et trace ses classes autrement
([comment nous mesurons les SFB](article:how-we-measure-sfb)).

## Ce que les tests ne peuvent pas dire

Ces tests prouvent que le code fait ce que disent ses définitions. Ils ne prouvent pas
que ces définitions correspondent au confort. Faut-il compter un ciseau quand les
rangées n’ont qu’un cran d’écart ? Combien doit peser un SFB ? Ce sont des choix de
conception. Les tests obligent l’analyseur à les respecter ; ils ne peuvent pas les
faire à notre place ([quatre façons de définir un
ciseau](article:scissors-four-definitions)).

## Ce qu’il faut retenir

- Les exemples comptés à la main fixent chaque définition sur un cas que tout le monde
  peut vérifier.
- Les tests métamorphiques contrôlent des textes entiers grâce à ce qui doit rester
  identique : une disposition en miroir, des rangées échangées, un texte à l’envers.
- Les suites tapées d’une même main bougent un peu quand on retourne le texte, parce
  qu’elles sont estimées à partir de n-grammes courts ; le test limite cet écart.
- Pour que la comparaison avec d’autres outils ait un sens, il faut d’abord le même
  dénominateur. Les résultats de l’analyseur se consultent dans le [Lab](page:lab).
