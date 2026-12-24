---
type: post
slug: same-finger-skipgrams-after-sfb
locale: fr
translates: '3c41669e5bfa'
title: 'Skipgrammes de même doigt : la mesure qui est venue après le SFB'
summary: Longtemps, on n’a regardé que les paires de touches tapées de suite par un même doigt. En 2021, Semimak a aussi pénalisé le doigt qui ressert une touche plus tard. D’où vient cette idée, quel poids genkey et Oxeylyzer donnent aux écarts plus longs, et ce que notre analyseur sait et ne sait pas encore mesurer.
description: Pourquoi Semimak a compté les skipgrammes de même doigt (SFS), comment genkey et Oxeylyzer pèsent les écarts, et ce que mesure l’analyseur d’Ergopti.
keywords:
  - skipgramme de même doigt
  - sfs disposition de clavier
  - différence sfb et sfs
  - semimak
  - genkey
  - oxeylyzer
---

Pendant des années, les concepteurs de dispositions ont couru après un seul chiffre :
la part des [bigrammes de même doigt](term:same-finger-bigram) (SFB). Ce sont les paires
de touches qu’un seul doigt doit taper de suite. Mais un doigt souffre aussi quand il doit
resservir une touche plus tard. En 2021, l’auteur de la disposition Semimak a fait de ce
second problème un objectif à part entière. Aujourd’hui, presque tous les analyseurs
donnent les [skipgrammes de même doigt](term:same-finger-skipgram) (SFS) à côté du SFB.
Voici d’où vient l’idée, et à quel point les outils divergent.

## Pourquoi l’auteur de Semimak a regardé plus loin que le SFB

Semimak est une disposition anglaise publiée le 1er juillet 2021 par semi (semilin).
Dans le billet qui l’annonce, l’auteur juge le simple pourcentage de SFB « quelque peu
superficiel », pour deux raisons :

1. Tous les SFB ne se valent pas. Selon le doigt et la distance qu’il parcourt, ils sont
   plus ou moins pénibles.
2. Pourquoi deux touches d’un même doigt ne compteraient-elles que si elles se suivent
   immédiatement ?

L’auteur prend pour exemple `may` en QWERTY : `m` et `y` sont tous les deux sous l’index
droit, et `a` les sépare. Le doigt doit tout de même sauter de la rangée du bas à celle
du haut, avec une seule frappe d’écart pour y arriver. Le Keyboard Layouts Doc reprend
cet exemple et ajoute `burn`. Le QWERTY le fait taper en passant d’un index à l’autre,
si bien que chaque index fait un long saut.

Pour vérifier son idée, semi a écrit un analyseur et générateur nommé **genkey**. D’après
le billet, Semimak « a été la pionnière du DSFB »{en: was the pioneer of DSFB} « et de la
dextérité pondérée des doigts »{en: and weighted finger dexterity}. Le DSFB, ce sont les
bigrammes de même doigt disjoints, comme les appelle genkey. Plus tard, le README de Recurva,
écrit par un autre concepteur, dira que Semimak a eu le SFS le plus bas de toutes les
dispositions anglaises.

## Combien doit coûter un écart ?

Un skipgramme de même doigt est moins pénible qu’un SFB, car le doigt a un peu plus de
temps. Tous les outils lui donnent donc un poids plus faible. Ils ne s’accordent en
revanche ni sur ce poids, ni sur la longueur à partir de laquelle un écart ne compte
plus.

| Outil                 | Écarts comptés                      | Poids d’un écart                                                                             |
| --------------------- | ----------------------------------- | -------------------------------------------------------------------------------------------- |
| Billet Semimak (2021) | tous                                | écart 0 (un SFB) = 1, écart 1 = ½, écart 2 = ¼, et ainsi de suite ; « arbitraire » et assumé |
| genkey (actuel)       | jusqu’à `MaxSkipgramSize = 10`      | `DSFB = 0.5` à côté de `SFB = 1.0` dans sa vitesse des doigts                                |
| Oxeylyzer (README)    | jusqu’à trois caractères entre deux | un `dsfb_ratio`, 0,11 par défaut, par rapport au SFB                                         |
| Keyboard Layouts Doc  | décrit des sauts de 1, 2 et 3       | suggère 1 ; 0,5 ; 0,25 ; 0,125, comme un barème possible                                     |
| Analyseur d’Ergo-L    | une touche entre les deux           | une part des trigrammes ; le cas d’une même touche (SKS) est compté à part                   |
| Analyseur d’Ergopti   | une touche entre les deux           | `sfs`, une part des trigrammes de touches sans l’espace                                      |

Ce tableau appelle deux remarques.

D’abord, le README d’Oxeylyzer explique son faible rapport. Dans une disposition
normale, les skipgrammes représentent en général environ 6 % du texte et les SFB environ
1 %. Avec 0,11, les skipgrammes sont donc, au total, « à 66 % aussi importants que les
SFB »{en: 66% as important as sfbs}. Un petit poids par occurrence peut ainsi finir par
peser lourd. Le README a d’ailleurs du retard sur l’outil : son fichier de configuration
actuel donne à `sfs` un poids de -1, contre -7 pour `sfbs`, soit un rapport d’un
septième.

Ensuite, ces poids sont des estimations au jugé, et semi le dit franchement. Ils
viennent de l’expérience de l’auteur et de celle de personnes qui tapent plus vite, et non d’une étude fondée sur des mesures.

::demo{name="sfs-highlighter"}

## La distance et la force des doigts entrent en jeu

Semimak ne s’est pas contentée de compter les skipgrammes. Sa note, que genkey appelle la
**vitesse des doigts**, multiplie chaque occurrence de même doigt par la distance
parcourue et par la lenteur du doigt. L’auteur a chronométré ses propres doigts avec un
petit script, par exemple en tapant `eded` en QWERTY encore et encore, pour relever le
nombre de touches par seconde. Les réglages actuels de genkey contiennent toujours quatre
vitesses, de l’auriculaire à l’index.

L’analyseur d’Ergopti reprend cette idée avec la
[distance parcourue par un même doigt](term:same-finger-travel). Chaque SFB et chaque SFS
y est pondéré par la distance entre ses touches et par un facteur propre au doigt. Les
règles de comptage complètes, et la raison pour laquelle nous ne comptons que l’écart
d’une touche, sont dans [Comment nous mesurons le SFB](post:how-we-measure-sfb).

## Ce que nous pouvons montrer, et ce que nous ne pouvons pas

Notre moteur lit un corpus sous la forme de comptes de caractères, de paires et de
triplets. Un skipgramme d’écart 1, ce sont les deux bouts d’un triplet : il ne demande
donc rien de plus. Un écart de 2 ou 3 exigerait des fenêtres plus longues, que notre
format de corpus n’enregistre pas aujourd’hui. Nous ne pouvons donc pas encore reclasser
les dispositions « avec et sans les écarts plus longs »{fr: with and without longer gaps}
à partir de nos propres données. C’est un manque connu du moteur, consigné dans les
recherches du dépôt sur les mesures, et non un choix passé sous silence.

Nous pouvons en revanche montrer ce que donne l’écart 1, sur un corpus et un clavier :

| Extrait de Wikipédia en anglais (notre moteur) | SFB                                           | SFS (écart 1)                                 |
| ---------------------------------------------- | --------------------------------------------- | --------------------------------------------- |
| QWERTY                                         | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}  | {{data:analysis.qwerty.sfs.en_wikipedia_1m}}  |
| Dvorak                                         | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}  | {{data:analysis.dvorak.sfs.en_wikipedia_1m}}  |
| Colemak                                        | {{data:analysis.colemak.sfb.en_wikipedia_1m}} | {{data:analysis.colemak.sfs.en_wikipedia_1m}} |
| Ergopti                                        | {{data:analysis.ergopti.sfb.en_wikipedia_1m}} | {{data:analysis.ergopti.sfs.en_wikipedia_1m}} |

Pour toutes les dispositions, la colonne SFS est nettement plus élevée que la colonne SFB.
C’est tout l’intérêt de cette mesure : une fois les SFB devenus rares, les skipgrammes
deviennent le premier coût de même doigt. Dans la note globale d’Ergopti, `sfs` pèse
{{data:analysis.weights.sfs}} points par point de pourcentage, contre
{{data:analysis.weights.sfb}} pour `sfb`.

Semimak et Sturdy sont dans la bibliothèque de l’analyseur, et s’ajoutent dans le
[Lab](page:lab-compare). Ces valeurs sont les nôtres : un outil, un corpus, un clavier
ISO. Un pourcentage de skipgrammes tiré de genkey ou d’Oxeylyzer compte d’autres écarts
sur un autre texte, et n’a donc pas sa place dans la même colonne. Pour voir les paires
derrière les chiffres, il suffit d’ouvrir [le comparateur](page:lab-compare) et de suivre
le tracé d’une phrase courte.

## Un SFS bas façonne la disposition

Réduire les skipgrammes change les lettres qui peuvent partager un doigt. Certaines
lettres sont souvent séparées par une seule autre, comme `y` et `u` dans le mot anglais
<span lang="en">you</span>. Même si elles se suivent rarement, elles ne devraient pas être
dans la même colonne. Le Keyboard Layouts Doc fait remarquer qu’une paire `YU` ne cause aucun
SFB, mais crée un skipgramme dans <span lang="en">you</span>. La question n’est donc plus
« quelles paires se suivent ? », mais « quelles lettres vivent ensemble sur un
doigt ? »{fr: which letters live together on a finger?} C’est le sujet de
[la composition des colonnes](post:column-composition).

## La leçon qu’en a tirée l’auteur

Les réflexions publiées plus tard par semi méritent la lecture pour leur franchise. Au
bout de trois mois, l’auteur voyait dans les colonnes chargées de l’annulaire le « plus
gros oubli » de la disposition. Les poids avaient été réglés sur ses propres annulaires,
qui sont forts. En 2022, la dernière réflexion prévenait qu’un analyseur favorisera
toujours une disposition optimisée pour ses propres mesures. « Ce qui compte n’est pas
que la disposition convienne aux mesures, mais que les mesures conviennent à la personne
qui tape. »{en: What matters is not how well the layout fits the metrics, it's how well the metrics fit you.}

Cela vaut aussi pour le SFS. C’est un vrai coût, et un chiffre utile, mais les poids des
écarts sont des choix. Avant de comparer les résultats d’un outil, il faut donc savoir
lesquels il utilise. Les poids des doigts posent la même question, abordée dans
[Les poids de force des doigts](post:finger-strength-weights).

## Ce qu’il faut retenir

- Un skipgramme de même doigt, c’est un doigt qui ressert une ou plusieurs touches plus
  tard.
- L’auteur de Semimak en a fait un objectif de notation en 2021, avec des poids divisés
  par deux à chaque écart supplémentaire.
- genkey, Oxeylyzer et le document de l’AKL ne pèsent pas les écarts de la même façon :
  leurs valeurs de SFS ne sont pas interchangeables.
- L’analyseur d’Ergopti ne compte que l’écart d’une touche, et il le dit.
- Une fois les SFB devenus rares, les skipgrammes sont souvent le plus gros coût de même
  doigt.
