---
type: article
slug: generated-or-hand-made-layouts
locale: fr
translates: 'ebb7067a3fd6'
title: 'Calculées ou faites à la main ? Halmak, Graphite et Gallium'
summary: Certaines dispositions sortent d’un calcul, d’autres sont faites à la main, et la plupart mêlent les deux. Halmak vient d’un algorithme génétique, Graphite d’un analyseur puis de mois de retouches, Gallium d’un travail sur les colonnes. Le calcul place bien les lettres, l’humain décide du reste.
description: Quelle part de Halmak, de Graphite et de Gallium vient d’un optimiseur, où le travail à la main l’emporte, et ce que l’optimiseur d’Ergopti laisse choisir.
keywords:
  - disposition de clavier générée par ordinateur
  - algorithme génétique disposition clavier
  - halmak clavier
  - graphite clavier oxeylyzer
  - gallium clavier
  - optimiser une disposition de clavier par algorithme
---

Un ordinateur peut-il concevoir une disposition de clavier ? En partie. Un
programme peut essayer des millions d’arrangements de lettres et garder celui
qui obtient la meilleure note, mais il ne connaît que la note qu’on lui a
donnée. Trois dispositions anglaises montrent tout l’éventail. Halmak a été
trouvée par un algorithme génétique, et Graphite est sortie d’un analyseur avant
des mois de retouches à la main. Gallium, elle, a surtout été construite à la
main.
Voici ce que chaque méthode a réussi, et où il a fallu que quelqu’un
intervienne.

## Que fait vraiment un générateur ? {#ce-que-fait-vraiment-un-generateur}

Un [optimiseur de dispositions](term:layout-optimizer) est un programme de
recherche. Il part d’un arrangement, échange des touches, mesure le résultat sur
un [corpus](term:corpus) avec un [analyseur](term:layout-analyzer) et garde les
échanges qui améliorent la note. L’article sur [l’optimisation des dispositions
de clavier](article:what-is-keyboard-layout-optimization) présente les méthodes,
comme le [recuit simulé](term:simulated-annealing) et les algorithmes
génétiques.

L’essentiel est que la recherche ne mesure rien par elle-même : elle suit la
note. Si un défaut échappe à la note, la recherche l’aggravera sans le moindre
scrupule.

## Comment Halmak a-t-elle été trouvée ? {#halmak-une-recherche-genetique-avec-un-but-clair}

Halmak est une disposition anglaise générée en 2016 par Nikolay Nemshilov avec
son projet `keyboard-genetics`. Son README parle d’« une disposition de clavier
conçue par une IA »{en: an AI designed keyboard layout}. Celui du projet se dit « une tentative de découvrir et de concevoir la disposition la plus efficace, avec une IA fondée sur un algorithme d’évolution »{en: an attempt to discover and design the most efficient keyboard
layout by using an evolution algorithm based AI}. Le projet, précise-t-il, « est
officiellement terminé »{en: is officially finished}.

Le code montre ce qu’« efficace » veut dire ici :

- **La valeur d’une disposition est la quantité de texte tapée avec un budget
  donné.** Le programme tape le corpus caractère par caractère, en ajoutant
  l’effort de chaque touche, jusqu’à une limite d’effort fixe. Le résultat de la
  disposition est le point atteint dans le texte.
- **Les paires d’un même doigt ou d’une même main coûtent plus.** Une autre
  touche sous le même doigt entraîne une forte pénalité ; un autre doigt de la
  même main, une petite.
- **Seule cette position sert à la sélection.** La classe `Stats` calcule bien
  une symétrie et une « régularité » des doigts avec des poids de force, mais
  son `total`, qui classe les génomes, ne renvoie que la position. Le bonus est
  mis en commentaire dans le code.
- **La recherche est petite.** La population compte 12 génomes.

Des règles humaines étaient également inscrites dans la recherche. `genome.js`
donne des symboles « qui doivent être sous la même main »{en: that must be under
the same hand}, `t` et `h`. Le fichier actuel verrouille aussi une série de
symboles à leur place dans Halmak avant toute mutation. Quant au tableau des
efforts par touche, il vient d’une expérience de l’auteur, qui a suivi ses
propres mains en vidéo.

Le corpus était « une série d’articles de divers médias en ligne »{en: a series
of articles from various online media}. L’auteur ne pouvait pas le partager pour
des raisons de droit d’auteur : personne ne peut donc refaire la recherche telle
quelle. Le chiffre mis en avant par le README, `+134%` d’efficacité pour Halmak
par rapport à QWERTY, vient de ce corpus privé et de cette façon de compter. L’article sur [la lecture d’un README de
disposition](article:reading-a-layout-readme-critically) examine ce nombre en
détail.

Qu’est-ce que la recherche a réussi ? Exactement ce qu’elle mesurait : le
trajet, pondéré par l’effort. Et qu’est-ce qui lui a échappé ? Les roulements,
les skipgrammes et les redirections, absents du calcul. Plusieurs analyseurs
indépendants ont ensuite trouvé à Halmak un taux d’enchaînements d’un même doigt
bien plus élevé qu’aux dispositions récentes de la communauté. Halmak échange
aussi `C` et `V` par rapport à QWERTY, ce qui dérègle les raccourcis pour copier
et coller. Rien dans la note ne connaissait les raccourcis.

## Qu’ont décidé l’analyseur et l’humain dans Graphite ? {#graphite-l-analyseur-gagne-sur-les-lettres-l-humain-sur-la-ponctuation}

Graphite est l’œuvre de `rdavison`, sur GitHub. D’après son README, elle « a été
générée par un algorithme »{en: was generated through an algorithm}, celui
d’Oxeylyzer, l’analyseur d’Oxey. Avec ses réglages par défaut, Oxeylyzer produit
la disposition Sturdy. L’auteur avait « quelques petits reproches »{en: a few
nitpicks} à faire à Sturdy. Il a donc créé sa propre version d’Oxeylyzer et
modifié son code « pour essayer d’écarter quelques bigrammes que je trouvais
problématiques »{en: to try to filter out a few bigrams I felt were
problematic}. Après plusieurs essais, cela a donné le précurseur de Graphite.

Est venue ensuite l’épreuve de la pratique. L’auteur a appris la disposition, puis
essayé des échanges de lettres pendant « les quelques mois suivants »{en: the next
few months}. C’était « pour voir si les décisions d’Oxeylyzer étaient
justifiées »{en: to see whether Oxeylyzer's decisions were justified}. La
conclusion est frappante : « J’en ai conclu que je n’étais _pas_ plus malin
qu’Oxeylyzer, et j’ai fini par annuler presque tous mes échanges. »{en: I
concluded that I was _not_ smarter than Oxeylyzer, and ended up reverting nearly
all my swaps.}

Presque tous, mais pas tous. Le README relève deux limites de l’analyseur. Il
« ne tient pas compte des couches de ponctuation »{en: does not consider
punctuation layers}. De plus, il « ne tient pas compte de l’effet des touches de
modification comme `shift` »{en: does not consider the impact of modifier keys
such as `shift`}. Deux exemples en ont découlé :

1. Vers 70 mots par minute sur de la prose, `."` (un point, puis un guillemet
   qui demande Maj) s’est révélé être une paire fréquente et désagréable.
   L’analyseur ne pouvait pas la voir, puisqu’il ignore Maj.
2. Déplacer `.` sous l’auriculaire a réglé ce problème, mais en a créé un autre
   dans le code. Dans `Belt.List.Set`, `.` est suivi d’une majuscule :
   l’auriculaire devait donc passer directement de `.` à la touche Maj de
   droite. L’auteur a remis `.` sous le majeur.

L’auteur a aussi laissé chaque symbole au même niveau de Maj que sur QWERTY. Une
disposition entièrement optimisée, utilisée auparavant, plaçait `{` sous `3`, et
le raccourci de navigateur `Cmd + {` devenait `Cmd + Shift + 3`, qui fait une
capture d’écran sur macOS. Voilà encore une chose que ne mesure pas une note
fondée sur les lettres.

Graphite illustre donc bien le partage des tâches actuel : le générateur a placé
les lettres, et l’humain a corrigé ce que le modèle laissait de côté.

## Comment Gallium a-t-elle été conçue ? {#gallium-une-conception-colonne-par-colonne}

Gallium, de GalileoBlues, « s’inspire de nerps et essaie de l’améliorer en
confort et en vitesse »{en: takes inspiration from nerps and tries to improve on
it in comfort and speed}. Son README ne nomme ni analyseur ni corpus, et
présente ses décisions comme des raisonnements, et non comme le résultat d’un
optimiseur. Par exemple, `H` devient la lettre d’index de la main des voyelles
pour réduire les roulements, augmenter l’alternance des mains et rapprocher les
deux mains de l’équilibre. D’autres échanges, plus tardifs, s’appuient sur les
fréquences : `X` et `Q` ont été échangés parce que `QX` « n’arrive jamais » et
que `XQ` « arrive rarement ».

Recurva, la disposition suivante du même créateur, montre comment se passe ce
genre de travail. Elle a été trouvée « par accident, en explorant différentes
compositions sur le Layout Playground d’Oxey »{en: accidently while exploring
different composition's on Oxey's Layout Playground}. Sur ce site, on échange des
lettres en voyant les statistiques changer en direct. C’est donc un travail
à la main, mais avec une calculatrice rapide à côté de soi. La façon de choisir
les lettres qui partagent un doigt fait l’objet de l’article sur [la composition
des colonnes](article:column-composition).

Le README de Gallium dit aussi clairement ce que les autres laissent deviner :
le résultat est « extrêmement proche » de Graphite. Deux méthodes différentes,
l’une par calcul, l’autre à la main autour des colonnes, sont arrivées presque
au même endroit. Notre interprétation, qui n’est pas une affirmation des
créateurs, est qu’avec des buts et des données semblables, les deux méthodes se
dirigent vers les mêmes quelques bons arrangements.

## Que laisse décider l’optimiseur d’Ergopti ? {#ce-que-l-optimiseur-d-ergopti-laisse-decider}

L’[optimiseur d’Ergopti Lab](page:lab-optimise) tire parti de ces leçons. Il
note chaque arrangement avec le même moteur et les mêmes réglages que le
comparateur : il ne mesure donc rien par lui-même. L’article sur [la note d’une
disposition dans Ergopti](article:how-ergopti-scores-a-layout) décrit cette note.
Plusieurs choix sont volontairement laissés à la personne qui conçoit la
disposition :

- **Ce qui peut bouger.** Par défaut, seules les lettres bougent. Les chiffres,
  la ponctuation, les symboles, le niveau AltGr et la couche d’une touche morte
  ont chacun leur interrupteur, désactivé au départ. On y retrouve l’expérience
  de Graphite : la ponctuation est le point faible des analyseurs.
- **Ce qui doit rester.** Il est possible de figer des touches, ou de garder des
  lettres comme `z x c v` sur leurs touches de QWERTY. Une lettre peut aussi se
  déplacer en laissant son raccourci Ctrl sur sa touche de QWERTY. Halmak a payé cher de ne pas l’avoir fait.
- **Jusqu’où aller.** Une pénalité de changement peut faire payer à la recherche
  chaque écart avec sa disposition de départ. Elle sait ainsi répondre à une
  demande comme « la meilleure disposition dérivée d’AZERTY avec le moins de
  changements »{en: the best layout derived from AZERTY with the fewest
  changes}. Le nombre de touches déplacées peut aussi recevoir une limite
  stricte.
- **Si le jeu en vaut la chandelle.** À la fin d’une recherche, la page note les
  dispositions existantes de sa bibliothèque sur le même corpus. Elle dit si
  l’une d’elles ferait déjà l’affaire, ou quelle avance a la disposition
  optimisée.

Parmi les méthodes de recherche figurent l’acceptation tardive (par défaut), le
recuit simulé, l’escalade, la recherche tabou et un algorithme génétique. Avec
le même point de départ, les mêmes options, le même corpus, la même graine et le
même nombre d’itérations, une recherche donne partout le même résultat. On peut
donc le vérifier.

Ergopti elle-même n’a pas été générée. L’article sur [ses
débuts](article:how-ergopti-began) raconte une longue évolution à la main, partie d’Optimot
et passée par de nombreuses versions numérotées. Le journal des versions cite même la
2.1, où `C` et `G` ont été échangés alors que les analyseurs notaient ce changement un
peu moins bien. Son créateur le trouvait plus confortable à l’usage.

## Alors, calcul ou travail à la main ?

Les générateurs sont très bons pour ce qu’ils mesurent : placer des lettres
selon une note claire, sur un corpus fixe. Les trois dispositions de cet article
montrent où l’humain garde l’avantage :

1. **Le choix de la note.** Le résultat de Halmak découle de sa façon de
   compter, pour le meilleur et pour le pire.
2. **Ce que le modèle oublie.** Dans Graphite, Maj, les couches de ponctuation
   et le code ont été traités à la main.
3. **Les raccourcis et l’apprentissage.** Aucune note fondée sur les lettres ne
   voit `Cmd + Shift + 3`.
4. **Le goût, et les mains de la personne qui tape.** Les colonnes de Gallium et
   l’échange de la v2.1 d’Ergopti relèvent du jugement.

Une bonne démarche se sert des deux : elle laisse les comptes à la recherche, et
consigne à côté chaque décision humaine.
