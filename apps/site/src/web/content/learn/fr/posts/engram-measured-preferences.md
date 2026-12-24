---
type: post
slug: engram-measured-preferences
locale: fr
translates: '317fa164c617'
title: Engram, une disposition née de préférences mesurées
summary: En 2021, Engram reposait sur des pénalités que son auteur avait choisies à la main. En 2025, il l’a refaite à partir de données, en demandant quelles paires de touches on préfère taper et en cherchant les meilleurs compromis. Ce billet compare les deux méthodes, leurs critiques et leur portée pour d’autres langues.
description: Comment Engram est passée de pénalités fixées à la main en 2021 à des préférences de frappe mesurées en 2025, et ce que cela change pour d’autres langues.
keywords:
  - disposition engram
  - clavier engram avis
  - engram-en
  - étude préférences de frappe clavier
  - disposition de clavier fondée sur des données
  - arno klein engram
---

La plupart des dispositions sont notées avec des règles choisies par leurs concepteurs :
une paire de même doigt coûte tant, un roulement vers l’extérieur coûte tant. Arno
Klein, l’auteur d’Engram, a fait de même en 2021, puis il a changé de méthode. Les
dispositions Engram de 2025 partent de données : des personnes ont dit quelles paires de
touches elles préféraient. Un optimiseur a ensuite cherché les dispositions qui
respectent le mieux ces préférences. Qu’est-ce que cela change ?

## Engram 2021 : onze règles et un modèle de notation

Le README de 2021 énumère onze critères. Aucune lettre ne doit par exemple demander de
déplacer un doigt sur le côté, et les lettres les plus fréquentes vont sur les touches
les plus confortables. Les roulements vers l’intérieur (de l’auriculaire vers l’index)
valent mieux que les roulements vers l’extérieur. Mieux vaut aussi éviter de réutiliser
le même doigt et de sauter par-dessus la rangée de repos. Enfin, la ponctuation la plus
courante se place au milieu du clavier.

Pour classer les dispositions, Arno Klein a écrit un modèle de notation. Chaque
paire de touches y reçoit un facteur inférieur à 1 pour chaque type de gêne, et tous
ces facteurs sont des puissances de 0,9 :

| Gêne dans le modèle de 2021                  | Facteur     |
| -------------------------------------------- | ----------- |
| Roulement vers l’extérieur                   | 0,9         |
| Même doigt, touche différente                | 0,9⁵ ≈ 0,59 |
| Même doigt, en sautant la rangée de repos    | 0,9⁴ ≈ 0,66 |
| Deux doigts qui sautent la rangée de repos   | 0,9 à 0,9⁵  |
| Déplacement latéral en dehors des 8 colonnes | 0,9         |

Une matrice de force des doigts complétait le tout, avec un minimum de 0,9 pour
l’auriculaire. Les notes des paires étaient pondérées par la fréquence des lettres et
des bigrammes, tirée de l’analyse des livres de Google Books par Peter Norvig. La
disposition a ensuite été construite par étapes, avec les voyelles sur une main et les
consonnes les plus fréquentes sur l’autre. Tous les arrangements possibles des lettres
restantes ont alors été essayés tour à tour.

Un détail du tableau publié dans ce README frappe. Sur les bigrammes de Google
compilés par Norvig, le modèle donne 62,48 à Engram v2.0 et 62,19 à QWERTY (notes
× 100, modèle de notation d’Engram, README de 2021). Un écart de 0,29 point, voilà
tout ce qui sépare la « gagnante » de la disposition qu’elle devait remplacer. Ces
chiffres n’ont de sens que dans ce modèle et ne se comparent à ceux d’aucun autre
outil ([pourquoi les outils ne sont pas d’accord](post:how-we-measure-sfb)).

## Ce qu’en ont dit les critiques

Arno Klein a présenté Engram sur le forum de Colemak en mars 2021. La discussion
mérite d’être lue, car les critiques venaient elles-mêmes d’auteurs de dispositions.

- **Shai Coleman**, l’auteur de Colemak, a relevé des paires de même doigt sur des
  doigts faibles. À elle seule, a-t-il noté, la paire `GH`, sur l’auriculaire, est deux
  fois plus fréquente que la paire `LS`/`SL` de Dvorak. Or cette dernière « était l’une
  des raisons »{en: was one of the reasons} de la création de Colemak.
- **stevep99**, l’auteur de Colemak Mod-DH, a vu dans cette paire `GH` un défaut
  important et a dit que la place du `L` serait rédhibitoire pour lui. Engram lui
  rappelait aussi Halmak, classée juste derrière par le système de notation d’Arno
  Klein. Il a conclu que « les préférences personnelles dans les paramètres du modèle
  influencent ce qui fait une bonne disposition »{en: personal preferences in the model
  parameters influence what makes a good layout}.

Les réponses d’Arno Klein sont instructives, elles aussi. Répartir l’effort sur tous les
doigts, a-t-il expliqué, réduit les paires de même doigt mais sollicite davantage
l’auriculaire. En pondérant les doigts selon leur force, il obtenait au contraire plus
de paires de même doigt. C’est un vrai compromis, et non une erreur ([les mains de qui
sont dans le modèle ?](post:finger-strength-weights)).

La leçon de fond est là : un modèle dont les facteurs sont fixés à la main traduit
les convictions de son auteur. Si les convictions changent, le classement change.

## Engram 2025 : des préférences au lieu de pénalités

La génération de 2025 répond à cette critique avec des données. La méthode d’Arno
Klein comprend trois parties, toutes publiées :

1. **Une étude des préférences de frappe.** Les participants ont tapé des paires de
   lettres, et l’étude a enregistré leurs temps de frappe et les préférences qu’ils
   déclaraient. Une chaîne d’analyse filtre ensuite les participants et met en
   relation vitesse, préférence et fréquence.
2. **Des notes de confort.** Les préférences deviennent une note de confort pour chaque
   paire de touches. L’outil de notation propose un score composite « Engram » et un
   score « Comfort » construit sur les données de préférence. Un troisième, « Dvorak-7
   », applique les sept principes de frappe de Dvorak.
3. **Un optimiseur à plusieurs objectifs.** Au lieu de calculer un seul total, il note
   chaque disposition sur plusieurs objectifs (touches, rangées, colonnes et ordre).
   Seules restent les dispositions optimales au sens de Pareto, c’est-à-dire celles
   qu’aucune autre ne bat sur tous les objectifs à la fois.

Deux choix se remarquent. D’abord, l’outil de notation présente les mesures de
distance et de vitesse comme « expérimentales » et les désactive par défaut. La
distance, explique-t-il, simplifie trop la biomécanique, car elle ignore la
différence entre étendre et replier un doigt. Quant aux données de vitesse, elles
sont biaisées par la pratique de QWERTY : des années d’habitude rendent rapides les
paires qui conviennent à cette disposition. Ensuite, la méthode est décrite dans un
article relu par des pairs de l’<span lang="en">International Journal of
Human-Computer Interaction</span>, sous le nom de <span lang="en">the Engram
Study</span>.

La disposition qui en résulte, Engram-en, version 2025.10.31, garde les huit colonnes
de lettres et la ponctuation au milieu. Sa rangée de repos est passée de `CIEA HTSN`
dans la v2.0 à `HIAE TRSC`.

## Les mêmes préférences pour plusieurs langues

Le README explique que la méthode utilise « des fréquences de n-grammes qui dépendent
de la langue et des préférences de frappe qui n’en dépendent pas »{en: language-dependent
n-gram frequencies and language-independent typing preferences}.
En clair, le confort d’une paire de touches ne dépend pas de la langue, mais la
fréquence de chaque paire de lettres, si. On peut donc associer les mêmes données de
confort à un autre [corpus](term:corpus) pour construire une disposition dans une
autre langue.

Engram-es en est l’exemple. Sa version de 2025 reprend « la même nouvelle approche,
avec des n-grammes espagnols »{en: same new approach, Spanish n-grams}. Le README
remercie Ian Douglas d’avoir nettoyé un corpus espagnol et calculé ses fréquences de
lettres et de bigrammes.

Pour qui conçoit une disposition française, l’idée est intéressante : en principe, on
pourrait associer les données de préférence à des n-grammes du français. Nous ne l’avons
pas essayé. De plus, c’est l’auteur de l’étude qui affirme que les préférences ne
dépendent pas de la langue. Nous n’avons pas pu ouvrir l’article lui-même pour vérifier
comment cela a été testé.

## La comparaison avec la démarche d’Ergopti

L’analyseur d’Ergopti est plus proche de l’Engram de 2021 que de celle de 2025. Sa [note
globale](post:how-ergopti-scores-a-layout) est une somme pondérée de mesures, avec des
poids choisis et documentés par le mainteneur. Cette note ne cache pas qu’elle repose
sur un choix, et elle se lit facilement, puisqu’on voit ce que chaque mesure apporte. La
démarche d’Engram 2025 remplace une partie de ces choix par des données. Elle demande en
échange une chaîne de traitement plus lourde, et ses auteurs sont pour l’instant les
seuls à avoir recueilli de telles données.

Notre bibliothèque contient Engram v2.0, mais pas Engram-en. Elle se compare aux
autres dispositions dans le [Lab](page:lab-compare).

## Ce qu’il faut retenir

- Engram 2021 reposait sur des pénalités fixées à la main, et son propre modèle la
  distinguait à peine de QWERTY.
- Des auteurs de dispositions ont critiqué ses paires de même doigt sur des doigts
  faibles, et rappelé que les paramètres d’un modèle sont les préférences de
  quelqu’un.
- Engram 2025 remplace ces facteurs par des notes de confort ajustées aux préférences
  déclarées, et cherche les compromis optimaux au sens de Pareto.
- Son auteur considère que ces préférences ne dépendent pas de la langue, ce qui
  ouvre la voie à des dispositions pour d’autres langues à partir des mêmes données.
