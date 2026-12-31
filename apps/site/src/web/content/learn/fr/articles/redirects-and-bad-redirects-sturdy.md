---
type: article
slug: redirects-and-bad-redirects-sturdy
locale: fr
translates: 'c6e0ee91e89c'
title: 'Redirections et mauvaises redirections : le cas de Sturdy'
summary: Une mauvaise redirection est un changement de direction d’une seule main, sans l’index. Oxey a inscrit cette règle dans un analyseur, a demandé au générateur d’en faire peu, et a obtenu la disposition Sturdy. Cet article montre pourquoi une note ne va pas sans la définition de ses mesures.
description: Comment la règle « sans l’index » des mauvaises redirections a façonné la disposition Sturdy, et pourquoi une note doit garder la définition de ses mesures.
keywords:
  - mauvaise redirection clavier
  - redirection disposition de clavier
  - trigramme redirection clavier
  - disposition sturdy
  - oxeylyzer redirections
  - réduire les redirections clavier
---

Une [redirection](term:redirect) est une suite de trois touches tapées d’une
seule main, où les doigts changent de direction en chemin. Quand l’index n’y
prend pas part, beaucoup parlent de [mauvaise redirection](term:bad-redirect).
Cette seconde règle a l’air d’un détail, mais ce n’en est pas un. Une
disposition, Sturdy, a été générée par un programme à qui l’on avait demandé
d’éviter précisément ce mouvement, et sa forme découle de cette règle. Cet article
suit le chemin qui mène d’une définition à une disposition.

## Les familles de trigrammes

La plupart des analyseurs modernes rangent chaque [trigramme](term:trigram),
c’est-à-dire chaque suite de trois touches, dans quelques familles :

- **l’alternance des mains** : la main change à chaque mouvement ;
- **le roulement** : deux touches d’une main et une de l’autre, ou trois touches
  d’une main dans la même direction ;
- **la redirection** : trois touches d’une main, avec un changement de
  direction ;
- **le même doigt** : un doigt sert deux fois de suite.

Le Keyboard Layouts Doc, un document de la communauté AKL (celle des
dispositions alternatives), explique pourquoi il les compte sur des trigrammes
et non sur des paires. Sur des paires, une suite comme `dfdfdf` passerait pour
une série de roulements, « alors que ce n’est en réalité qu’une longue séquence
d’une seule main »{en: when it's really just a long one-handed sequence}. Une
redirection n’apparaît que si l’on regarde trois touches.

## La règle de l’index

Les sources que nous avons lues et qui définissent les « mauvaises »
redirections s’accordent sur l’essentiel. Pour le README d’Oxeylyzer, les
mauvaises redirections sont celles où « aucune des touches ne fait appel à
l’index, ce qui les rend pires »{en: none of the keys include index, which makes
them worse}. Le glossaire d’Ergo-L va plus loin et y voit « l’un des pires
enchainements »{fr: one of the worst sequences} que l’on puisse taper sur un
clavier. Le Keyboard Layouts Doc dit qu’on les appelle « parfois » faibles ou
mauvaises, et ajoute une réserve honnête. Les personnes dont les doigts sont
bien indépendants, parce qu’elles jouent d’un instrument par exemple, « n’en
seront probablement pas gênées »{en: will probably not mind}.

Pourquoi l’index ? C’est le doigt le plus agile, et c’est généralement lui qui
commence ou termine un changement de direction. Sans lui, l’auriculaire,
l’annulaire et le majeur doivent faire demi-tour entre eux.

## Sturdy, une disposition construite autour de cette règle

Sturdy est une disposition anglaise d’Oxey, l’auteur d’Oxeylyzer, à la fois
analyseur et générateur. Sa page énonce le but d’un trait : « des roulements
très nombreux, tout en réduisant au minimum les redirections. Cela vaut surtout
pour les mauvaises redirections (définies comme toute redirection sans
l’index) »{en: very high rolls while at the same time minimizing redirects,
and then bad redirects (defined as any redirect not involving index)
especially}. Le troisième objectif était de peu solliciter l’auriculaire.

La page ne cache pas sa méthode : « l’essentiel du travail sur cette disposition a été de faire sortir de mon analyseur ce que je voulais »{en: most of the work going into this layout was getting my analyzer to
output what I wanted}. Sturdy doit donc autant aux définitions et aux poids
d’Oxeylyzer qu’à des choix faits à la main. Voici sa couche de base, telle que
la page la présente :

```text
v m l c p  x f o u j
s t r d y  . n a e i
z k q g w  b h ' ; ,
```

La règle s’y voit à plusieurs endroits :

- **Les voyelles sont regroupées à droite**, sous l’annulaire, le majeur et
  l’auriculaire, avec `n` et `.` sous l’index. Le Keyboard Layouts Doc explique
  en quoi cela aide : la plupart des trigrammes mêlent voyelles et consonnes.
  Il suffit alors de garder les voyelles sous le majeur, l’annulaire et
  l’auriculaire d’une même main. Un trigramme de cette main qui mêle les deux passe par son index,
  et n’est donc pas une mauvaise redirection.
- **L’index gauche travaille beaucoup.** Oxey remarque qu’à cause de la colonne
  `lr` du majeur, l’index gauche doit « compenser en grande partie »{en: a lot
  of the slack}, autour de `d` et de `y`. Ce n’est, écrit Oxey, « pas toujours
  une bonne chose »{en: is not always good}.
- **Certaines options ont été rejetées.** Le générateur a aussi trouvé des
  rangées de repos comme `rnts` et `stnd`. Oxey les a écartées : l’une imposait
  une colonne `rn` au majeur, l’autre chargeait encore plus l’index gauche.

La page d’Oxey donne les chiffres d’Oxeylyzer, mais ne précise ni le corpus ni
la version de l’outil : nous ne les reprenons donc pas ici. Voici ce que calcule
notre moteur sur un corpus anglais :

| Échantillon de Wikipédia en anglais (notre moteur) | Redirections                                       | Mauvaises redirections                                 |
| -------------------------------------------------- | -------------------------------------------------- | ------------------------------------------------------ |
| QWERTY                                             | {{data:analysis.qwerty.redirect.en_wikipedia_1m}}  | {{data:analysis.qwerty.redirect_bad.en_wikipedia_1m}}  |
| Colemak                                            | {{data:analysis.colemak.redirect.en_wikipedia_1m}} | {{data:analysis.colemak.redirect_bad.en_wikipedia_1m}} |
| Ergopti                                            | {{data:analysis.ergopti.redirect.en_wikipedia_1m}} | {{data:analysis.ergopti.redirect_bad.en_wikipedia_1m}} |

Sturdy et Graphite font partie de la bibliothèque de l’analyseur, et le
[Lab](page:lab-compare) permet de les ajouter à cette comparaison.

::demo{name="roll-visualiser"}

## La descendance de Sturdy

Sturdy n’est pas restée seule. Le README de Graphite indique que « dans sa
configuration par défaut, Oxeylyzer génère la disposition Sturdy »{en: in its
default configuration, Oxeylyzer generates the Sturdy layout}. L’auteur de
Graphite a créé sa propre version de l’analyseur pour écarter quelques bigrammes
qui lui déplaisaient dans Sturdy, et c’est cette version qui a produit Graphite.
Son README la range parmi les dispositions à taux de redirections
« ultra-faible ». Une seule définition a donc nourri un générateur, puis son
résultat, puis toute une famille de dispositions. L’article [Calculées ou faites
à la main ?](article:generated-or-hand-made-layouts) en dit plus sur cette lignée.

Les redirections comptent aussi pour d’autres créateurs. L’auteur de Semimak,
une disposition issue d’un autre générateur, a écrit que le premier résultat
avait « un taux de redirections extrêmement élevé »{en: an extremely high
redirect rate}. Il a donc échangé des colonnes à la main pour augmenter
l’alternance, tout en avouant : « je ne suis pas un amoureux de
l’alternance »{en: I am no alternation lover}.

## Roulements et redirections vont de pair

Les roulements et les redirections sont liés. Le Keyboard Layouts Doc le dit
simplement : « les redirections sont le résultat d’une augmentation des
roulements dans une disposition »{en: redirects are the result of increasing
rolling in a layout}. Si l’on met plus de lettres sous une main pour créer des
roulements, certaines de ces suites d’une main changeront de direction. Pour
limiter les redirections, le document conseille de réunir les voyelles d’un
côté, avec des consonnes qui ne les rencontrent que dans un sens. Il cite `H`,
qui rencontre presque toujours les voyelles dans le même sens, comme une bonne
lettre à leur associer. À l’inverse, `R` et `T`, qui les rencontrent dans les
deux sens, y augmentent les redirections.

Ce compromis entre roulement et alternance est le sujet de l’article [Roulements ou
alternance ?](article:rolls-or-alternation).

## Pourquoi une note ne va pas sans sa définition

Voici la leçon de Sturdy pour qui construit un analyseur. Supposons que
« mauvaise veut dire sans l’index »{en: bad means no index} devienne « mauvaise
veut dire sans l’index _ou_ avec un demi-tour du majeur »{en: bad means no index
_or_ a middle-finger turn}. La même disposition reçoit un nouveau chiffre, et un
générateur trouverait une nouvelle disposition. Sans sa règle, le chiffre seul
ne veut rien dire.

Dans le détail, les outils ne font pas tous la même chose. Certains n’ont pas du
tout de catégorie « mauvaise ». D’autres mettent à part les redirections dont la
première et la troisième touche se tapent du même doigt. La page de Sturdy a
ainsi des lignes séparées, <span lang="en">Redirects Sfs</span> et
<span lang="en">Bad Redirects Sfs</span>. L’analyseur d’Ergopti compte :

- `redirect` : une seule main, aucun doigt qui tape deux touches de suite, et un
  changement de direction ;
- `redirect_bad` : une redirection de ce type sans l’index ; chacune est aussi
  comptée dans `redirect`.

Les deux font baisser la note. Les définitions sont écrites dans le document de
conception du dépôt, à côté des poids. Les tests du dépôt fixent aussi des valeurs
de référence, qui changent dès qu’une définition change. On peut ainsi savoir de
quelle règle vient un chiffre. C’est la même habitude qui guide [la note d’une
disposition dans Ergopti](article:how-ergopti-scores-a-layout).

Pour essayer le côté générateur, il suffit d’ouvrir [Optimiser une
disposition](page:lab-optimise), de changer ce que la note récompense et de
regarder où vont les lettres.

## Ce qu’il faut retenir

- Une redirection est un trigramme d’une seule main qui change de direction ;
  elle est « mauvaise » quand l’index n’y participe pas.
- Sturdy a été générée par Oxeylyzer avec cette règle pour objectif principal,
  et son index gauche chargé comme ses voyelles d’un seul côté en découlent.
- Graphite vient du même générateur, avec quelques filtres en plus.
- Plus de roulements, c’est souvent plus de redirections.
- Une note n’a de sens qu’à côté de la définition exacte qui l’a produite.
