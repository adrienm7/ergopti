---
type: article
slug: reading-a-layout-readme-critically
locale: fr
translates: '59653641da43'
title: Lire le README d’une disposition de clavier avec un œil critique
summary: Les pages des dispositions sont pleines de chiffres, dont beaucoup sont invérifiables. Un chiffre fiable donne son outil et sa version, son corpus et ce qu’il compte. De Colemak à Graphite, en passant par Halmak et Focal, on trouve de tout. Quatre questions suffisent pour faire le tri.
description: Quels chiffres publiés sur les dispositions de clavier peut-on vérifier ? Quatre exemples et quatre questions sur l’outil, le corpus et la définition.
keywords:
  - statistiques disposition de clavier
  - comparer des dispositions de clavier
  - colemak plus efficace que qwerty
  - halmak
  - analyseur de disposition de clavier
---

Chaque disposition alternative arrive avec sa page de chiffres : moins de paires
tapées d’un même doigt, plus de roulements, moins de trajet pour les doigts. Certains
de ces chiffres peuvent se vérifier sur n’importe quel ordinateur. D’autres ne
peuvent pas l’être du tout, car la page ne dit pas d’où ils sortent. Cet article
examine quatre vrais README, du plus vague au plus utile, et se termine par une
courte liste de questions qui vaut pour toutes les dispositions.

## Ce qui rend un chiffre vérifiable

Un chiffre sur une disposition est le résultat d’une recette. Pour la refaire, il en
faut tous les ingrédients :

- **l’outil**, avec sa version ou son commit exact, car les outils changent de règles
  au fil du temps ;
- **le corpus**, sous la forme d’un fichier à télécharger, car le texte change le
  résultat (voir [les corpus décident des dispositions](article:corpora-decide-layouts)) ;
- **la définition**, car deux outils peuvent donner le même nom à des comptes
  différents (voir [comment nous mesurons le SFB](article:how-we-measure-sfb), la part
  des bigrammes de même doigt) ;
- **la disposition et le doigté exacts**, car il suffit d’une touche échangée ou d’un
  autre doigt sur la rangée du bas pour tout changer.

Qu’il en manque un, et le chiffre tient du récit plus que de la mesure. Il n’est pas
faux pour autant : il est impossible à vérifier.

## Colemak : des affirmations fortes, pas de recette

Colemak, publiée par Shai Coleman en 2006, est l’une des alternatives au QWERTY les
plus connues. Son site donne des comparaisons frappantes. D’après la page d’accueil,
les doigts bougent « 2,2 fois plus » en QWERTY qu’en Colemak, avec « 16 fois plus de
sauts de rangée d’une même main »{en: 16x more same hand row jumping}. Ni version
d’outil ni corpus n’accompagnent ces chiffres.

La page Ergonomic présente la même comparaison sous une autre forme : en QWERTY,
« 102 % de plus qu’en Colemak »{en: 102% more than Colemak}, là encore sans outil ni
corpus. Or le calcul est vite fait : 102 % de plus, c’est environ 2,02 fois, et non
2,2. Deux pages d’un même site se contredisent donc, et comme aucune ne dit quel
texte a servi, aucune ne peut être revérifiée.

Il faut être juste : ces pages s’adressent à des débutants, et cet article ne conteste
pas le sens de ce qu’elles affirment. C’est l’ampleur de l’écart qui pose problème,
car personne ne peut la retrouver à partir de ce que disent ces pages.

## Halmak : un chiffre précis au sens caché

Halmak a été produite en 2016 par `keyboard-genetics`, l’algorithme génétique de
Nikolay Nemshilov. Son README énumère des gains d’« efficacité » par rapport au
QWERTY, mesurés avec ce projet sur un corpus privé d’articles en ligne. On y lit `+77%`
pour Dvorak, `+84%` pour Colemak, `+101%` pour Workman et `+134%` pour Halmak.

Le README ne définit pas cette « efficacité ». Le code le fait, d’une certaine façon :
le programme tape le texte jusqu’à épuisement d’un budget d’effort fixe, puis classe
les dispositions selon la longueur de texte atteinte. Pour le même effort simulé,
selon le modèle de ce programme, `+134%` signifierait donc que Halmak tape environ 2,34 fois
autant de texte que QWERTY. C’est notre lecture, et non une déclaration de l’auteur.

Trois choses rendent ce chiffre difficile à exploiter :

1. **Le corpus est privé.** Le README du projet indique que l’auteur n’avait pas le
   droit de partager les articles.
2. **Le modèle est celui de l’auteur.** Le tableau d’effort par touche a été établi en
   suivant ses propres mains.
3. **La note ne mesure qu’une chose.** Les roulements, les redirections et les
   skipgrammes n’y entrent pas ; elle n’en dit donc rien.

L’article sur les
[dispositions générées ou faites à la main](article:generated-or-hand-made-layouts)
s’intéresse à la recherche elle-même.

## Focal : des chiffres en images

Focal, publiée en 2024 par Keyhabit, se présente dans son README comme « une
alternative très performante à Gallium, Sturdy et autres dispositions de clavier
personnalisées »{en: a high-performing alternative to Gallium, Sturdy and other custom keyboard layouts}.
Ce README est presque entièrement fait d’images : la disposition, une capture d’écran
d’analyseur et trois tableaux de tableur. Le texte y ajoute deux courtes notes.

Ces tableaux sont honnêtes sur un point : chaque ligne dit d’où vient sa valeur, avec la
mention `[source: Oxey's]` ou `[source: Keysolve]`. Le tableau général montre
aussi les poids choisis par le concepteur, dont la somme fait 100. Les bigrammes de
même doigt y comptent pour 25 %, les skipgrammes pour 10 % et les « auriculaires hors
du repos » pour 20 %. Viennent ensuite les roulements vers l’intérieur (10 %), le
rapport entre roulements et redirections (20 %) et les ciseaux (15 %). Plusieurs
catégories sont à 0 %, comme les extensions latérales, les colonnes centrales et le
total des redirections.

Cette franchise sur les poids est utile, car elle montre sur quels critères la
disposition a été faite pour gagner. Mais les images ont leurs limites :

- on ne peut ni copier les valeurs, ni y faire une recherche, ni comparer deux
  versions ;
- le corpus des lignes « Oxey’s » n’est pas nommé ;
- le classement final est la note pondérée du concepteur lui-même, et d’autres poids
  donneraient un autre classement.

L’auteur de Semimak, semi, a bien résumé le problème. Quand un analyseur optimise une
disposition pour certaines mesures, « elle fera mieux que les autres sur ces
mesures-là »{en: it's going to do better than other layouts in those metrics}. Un
classement dont on fixe soi-même les poids énonce des objectifs ; ce n’est pas un
verdict.

## Graphite : un modèle à imiter

Le README de Graphite va bien plus loin que la plupart. Il reproduit côte à côte les
résultats complets de plusieurs analyseurs, et il énumère un par un les bigrammes de
même doigt qui restent, avec la part de chacun. En tête viennent des paires comme
`sc`, `ue`, `rl`, `oa` et `ph`.

Rien de ce qu’un README peut publier n’est plus vérifiable qu’une liste par paire :

- on peut compter ces paires dans n’importe quel texte et voir si elles y pèsent
  vraiment ;
- un test peut comparer chaque paire, et pas seulement un total qui cache d’où il
  vient ;
- les compromis du concepteur sont visibles. Le README a sa propre section de
  « défauts », qui cite `BR`, `PH`, `MB`, `SC`, `SW` et `GS` avec des moyens de les
  contourner.

Graphite n’est pas parfaite non plus. Son README ne nomme pas le corpus de ses
chiffres d’Oxeylyzer et de genkey. La ponctuation varie aussi légèrement dans la
description de la disposition donnée à chaque analyseur, ce qui change leurs chiffres.
Mais le lecteur peut voir tout cela, et c’est justement l’intérêt.

## Un piège plus discret : quelle disposition a été mesurée ?

La disposition elle-même peut s’écarter de l’original. Le README de Canary ne nomme ni
analyseur ni corpus pour ses propres chiffres. En préparant cet article, nous avons
aussi découvert qu’un site public de dispositions enregistre une version de Canary où
deux lettres sont inversées par rapport à l’officielle. Pour retrouver les chiffres de
Canary, mieux vaut donc prendre la disposition dans son propre README.

## Quatre questions à se poser

Avant de se fier à un chiffre, il faut savoir :

1. **Quel outil, et dans quelle version ?** « Mesuré avec genkey » ne suffit pas si
   genkey a changé de règles depuis.
2. **Quel corpus, et peut-on le télécharger ?** Un fichier nommé, à une version figée,
   vaut mieux qu’« un corpus anglais ».
3. **Qu’est-ce qui est compté, exactement ?** Les répétitions d’une touche entrent-elles
   dans le chiffre de même doigt ? L’espace fait-elle partie des trigrammes ? Par quel
   total divise-t-on ?
4. **Quelle disposition, sur quel clavier et avec quel doigté ?** Les lettres sont à
   comparer au fichier du concepteur, sans oublier un éventuel Angle Mod ou un clavier
   en deux parties.

Un chiffre qui échoue à deux de ces questions est un indice, pas un fait. Et un chiffre
ne se compare jamais à celui d’un autre outil : les définitions diffèrent, même quand
les noms sont les mêmes.

## Comment Ergopti essaie de réussir son propre test

Nous appliquons la même exigence à Ergopti. Le moteur d’analyse
d’[Ergopti Lab](page:lab-compare) est décrit dans un document de conception public, avec
la définition de chaque mesure. Ses corpus intégrés sont indiqués avec leur source et
leur licence. Aucun chiffre de ces pages n’est saisi à la main : l’analyseur les
produit, et ils changent donc avec le corpus ou la disposition. La
[page de comparaison](page:ergopti-benchmarks) et l’article
[Comment tester un analyseur de disposition](article:testing-a-layout-analyzer) expliquent
comment le moteur est confronté à d’autres outils.

Nos chiffres n’en deviennent pas comparables à ceux d’un autre analyseur. Ils
deviennent vérifiables, et c’est le plus qu’un README puisse honnêtement promettre.
