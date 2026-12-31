---
type: article
slug: typing-metrics-explained
locale: fr
translates: '6da2dd4b4132'
title: Que veulent dire SFB, roulement et les autres mesures de frappe ?
summary: Un analyseur compte les mouvements des doigts sur un texte. Un bigramme de même doigt (SFB), ce sont deux touches de suite pour un seul doigt ; un roulement s’enchaîne sur une main. Ciseaux et extensions écartent les doigts. La plupart des mesures sont des pourcentages, et leur poids dans une note est un choix.
description: 'Les mesures d’une disposition de clavier en mots simples : SFB, SFS, roulements, redirections, ciseaux, charge des doigts, distance, mots par minute.'
keywords:
  - SFB clavier définition
  - bigramme de même doigt
  - roulements clavier
  - ciseaux clavier
  - redirections clavier
  - extension latérale clavier
  - charge des doigts clavier
  - analyser une disposition de clavier
  - comment calculer les mots par minute
---

Les mesures de la frappe décrivent les mouvements des doigts avec une disposition
donnée. La plus importante est le bigramme de même doigt (SFB, pour <span
lang="en">same-finger bigram</span>) : deux touches différentes pressées de suite par un
seul doigt. D’autres comptent les roulements fluides, les redirections maladroites, les
extensions, le travail de chaque doigt et la distance parcourue. La plupart sont des
pourcentages du texte, et l’importance qu’on leur donne est un choix.

## D’où viennent ces mesures ?

Un analyseur part d’un [corpus](term:corpus), c’est-à-dire d’un grand échantillon de
texte. Il y compte les [bigrammes](term:bigram) (deux caractères de suite), les
[trigrammes](term:trigram) (trois de suite) et les [skipgrammes](term:skipgram)
(deux caractères séparés par un autre). Chaque caractère est ensuite associé à une
touche et à un doigt, et chaque paire ou triplet est rangé dans des catégories. En général,
une mesure est la part de toutes les paires (ou de tous les triplets) qui tombe dans
une catégorie.

Une mesure dépend donc toujours de trois choses : une disposition, un corpus et un
clavier. Le taux de SFB du QWERTY sur Wikipédia en anglais est de
{{data:analysis.qwerty.sfb.en_wikipedia_1m}} ; il serait différent sur un texte
français ou sur du code. Les exemples qui suivent utilisent le doigté habituel de la
[frappe à l’aveugle](term:touch-typing) en QWERTY. À gauche, l’auriculaire tape Q, A
et Z, l’annulaire W, S et X, le majeur E, D et C, et l’index R, F, V, T, G et B. À
droite, c’est symétrique, avec Y, H, N, U, J et M pour l’index.

## Qu’est-ce qu’un bigramme de même doigt (SFB) ?

Un [bigramme de même doigt](term:same-finger-bigram) est formé de deux touches
différentes tapées de suite par le même doigt. En QWERTY, `ed` en est un : le majeur
gauche presse E, puis descend d’une rangée pour presser D. Il y a aussi `un` et `my`
(index droit), `ol` (annulaire droit), ou encore `rt` et `gr` (index gauche).

**Pourquoi c’est important.** Avec deux doigts, le second peut se préparer pendant que
le premier presse encore sa touche. Avec un seul, rien ne peut se chevaucher : il
faut appuyer, bouger, appuyer. Une étude portant sur 136 millions de frappes résume
des recherches plus anciennes. Les paires de lettres tapées du même doigt y sont
environ 80 ms plus lentes que celles réparties sur les deux mains. Le site d’Ergopti
le dit plus simplement : un SFB ne peut pas se taper « en parallèle ».

**Comment la lire.** Plus c’est bas, mieux c’est. Le taux ne peut jamais tomber à
zéro, car certaines lettres, comme le E, se combinent avec presque toutes les autres.
Presser deux fois la même touche (`ll`, `ee`) est une
[répétition de touche](term:same-key-repeat), comptée à part, car le doigt ne se
déplace pas.

**Ce qui relève du choix.** Un SFB qui saute de la rangée du bas à celle du haut
doit-il coûter plus cher qu’un SFB entre deux touches voisines ? Les analyseurs ne
sont pas d’accord. Certains tiennent compte de la distance
([distance de même doigt](term:same-finger-travel)). Ergopti Lab classe les SFB selon
le nombre de rangées franchies et y ajoute un terme de distance. L’article
[sur notre mesure des SFB](article:how-we-measure-sfb) entre dans le détail.

::demo{name="sfb-highlighter"}

### Qu’est-ce qu’un skipgramme de même doigt (SFS) ?

Un [skipgramme de même doigt](term:same-finger-skipgram) est le même problème, à une
lettre d’écart. La première et la troisième touche d’un trigramme reviennent au même
doigt, et un autre doigt s’occupe de celle du milieu. En QWERTY, `r_g` dans « rage »
en est un (R et G reviennent tous deux à l’index gauche). Le doigt a un peu plus de
temps que dans un SFB, et la plupart des analyseurs lui donnent donc un poids plus
faible. Le taux de SFS du QWERTY sur Wikipédia en anglais est de
{{data:analysis.qwerty.sfs.en_wikipedia_1m}}.

## Que sont les roulements, l’alternance et les redirections ?

Ces mesures s’intéressent à l’ordre dans lequel interviennent les mains et les doigts.

- **[L’alternance des mains](term:alternation)** : les mains tapent chacune à leur
  tour. Dans « aux », en QWERTY, le A est à gauche, le U à droite et le X à gauche.
  Pendant qu’une main presse une touche, l’autre se prépare. Le site d’Ergopti parle
  de « paralléliser » les frappes sur les deux mains. La même étude résume
  là encore des travaux plus anciens : les paires tapées à deux mains sont de 30 à
  60 ms plus rapides que celles tapées d’une seule.
- **[Le roulement](term:roll)** : deux touches de la même main, avec des doigts
  différents, s’enchaînent souvent si vite que la seconde est pressée avant que la
  première soit relâchée. Un [roulement vers l’intérieur](term:inward-roll) va vers
  l’index, comme `we` en QWERTY (l’annulaire, puis le majeur) ; un
  [roulement vers l’extérieur](term:outward-roll) va vers l’auriculaire, comme `io`
  (le majeur droit, puis l’annulaire). La plupart des gens trouvent les premiers plus
  fluides. Un [roulement de trois touches](term:three-key-roll) garde la même
  direction sur trois touches.
- **[La redirection](term:redirect)** : trois touches de la même main, avec un
  changement de direction au milieu. En QWERTY, « sac » passe de l’annulaire à
  l’auriculaire, puis au majeur : vers l’extérieur, puis vers l’intérieur. Sans
  l’index, c’est une [mauvaise redirection](term:bad-redirect), souvent ressentie
  comme la plus maladroite, et « sac » en est une.
- **[La suite sur une seule main](term:same-hand-run)** : un long passage tapé par la
  même main. En QWERTY, « avec » et « reste » se tapent entièrement de la main gauche.

**Comment les lire.** En général, plus il y a d’alternance et de roulements, mieux
c’est, et moins il y a de redirections, mieux c’est. Mais les roulements et
l’alternance se font concurrence : aucune disposition ne peut pousser les deux au
maximum. Le site d’Ergopti précise que les meilleurs roulements se font sur deux
doigts voisins et jamais à plus d’une rangée d’écart. Sauter un doigt rend en effet
le mouvement plus lent et l’erreur plus probable.

::demo{name="roll-visualiser"}

## Que sont les ciseaux et les extensions latérales ?

Certaines paires tapées d’une seule main obligent les doigts à prendre des positions
inconfortables.

- **[Le ciseau](term:scissor)** : deux doigts voisins de la même main, dont le plus
  long doit descendre pendant que le plus court monte. C’est le cas de `cr` et de
  `ct` en QWERTY, dans « sucre » et « acte ». Le majeur presse C sur la rangée du bas,
  puis l’index R ou T sur celle du haut. Le [demi-ciseau](term:half-scissor) est
  la même chose sur une seule rangée d’écart, comme `dr` dans « droit ». Les
  définitions varient : certains analyseurs comptent tout saut de deux rangées entre
  doigts voisins.
- **[L’extension latérale](term:lateral-stretch-bigram) (LSB)** : deux doigts voisins,
  dont l’un s’écarte sur le côté. C’est le plus souvent l’index, vers les colonnes
  centrales (T, G, B, Y, H et N en QWERTY), ou l’auriculaire, vers les touches du bord.
  En QWERTY, `be` et `ge` écartent l’index gauche à côté du majeur, et `hi` fait de
  même à droite. Workman et Colemak-DH ont toutes deux été conçues en partie pour
  réduire ces écarts vers les colonnes centrales.
- **[Le bigramme auriculaire-annulaire](term:pinky-ring-bigram)** : les deux doigts
  voisins les plus faibles travaillent l’un après l’autre, comme pour `pl` dans
  « simple ».
- **[Le saut de rangée](term:row-jump)** : deux doigts de la même main sur des rangées
  différentes. Ergopti Lab le classe selon l’écart entre les doigts et entre les
  rangées.

**Comment les lire.** Plus c’est bas, mieux c’est. L’analyseur d’Ergo-L recommande de
garder les ciseaux et les LSB aussi bas que possible et les compte parmi ses cinq
critères principaux.

## Que mesurent la charge des doigts et l’équilibre des mains ?

- **[La charge des doigts](term:finger-load)** est la part des appuis que fait chaque
  doigt. Les plus forts peuvent travailler davantage. Le site d’Ergopti les range par
  force : pouce, index, majeur, annulaire, auriculaire.
- **[La charge des auriculaires](term:pinky-load)** est la part des deux auriculaires.
  En QWERTY, elle est de {{data:analysis.qwerty.pinky_load.en_wikipedia_1m}} sur
  Wikipédia en anglais. Maj, Entrée et Retour arrière leur ajoutent du travail, qui
  peut échapper à un compte limité aux lettres.
- **[Le déséquilibre des doigts](term:finger-imbalance)** dit de combien ces charges
  s’éloignent d’une répartition idéale. Qui fixe cet idéal ? L’analyseur, et c’est là
  encore un choix.
- **[L’équilibre des mains](term:hand-balance)** compare la gauche et la droite. Le
  brevet de Dvorak, en 1936, visait déjà « un travail réparti plus également entre
  chaque doigt et entre les deux mains »{en: more evenly distributed labor for the
  individual fingers and the two hands}.
- **[L’usage de la rangée de repos](term:home-row-usage)** est la part des appuis faits
  sur la [rangée de repos](term:home-row), là où les doigts se posent. En QWERTY, il
  est de {{data:analysis.qwerty.home_row.en_wikipedia_1m}}. Cela s’explique en partie
  par des lettres rares comme J et K, qui occupent cette rangée, alors que toutes les voyelles sauf
  le A sont sur celle du haut.

::demo{name="finger-load-heatmap"}

## Comment mesure-t-on la distance parcourue ?

La [distance parcourue](term:travel-distance) est le trajet des doigts entre leurs
touches de repos et celles qu’ils pressent. Ergopti Lab la mesure en millimètres par
caractère tapé, avec des touches larges de 19,05 mm, et compte aussi les touches de
modification. Pour le QWERTY, sur Wikipédia en anglais, elle est de
{{data:analysis.qwerty.distance.en_wikipedia_1m}} mm par caractère.

La distance se comprend facilement, mais on a vite fait de trop s’y fier. Déplacer
l’index d’une touche ne coûte presque rien ; déplacer l’auriculaire d’autant, si.
C’est pourquoi Ergopti Lab classe la distance doigt par doigt, et pourquoi beaucoup
d’analyseurs la combinent avec la force des doigts dans un
[modèle d’effort](term:effort-model).

## Que coûtent les accents et les symboles ?

Un texte ne contient pas que des lettres. Les majuscules demandent Maj, beaucoup de
symboles demandent [AltGr](term:altgr), et certains accents une
[touche morte](term:dead-key) : en AZERTY français, `ê` se tape avec la touche de
l’accent circonflexe, puis E.

- **L’usage des modificateurs** est la part des caractères tapés en maintenant Maj ou
  AltGr.
- **L’usage d’AltGr** est la part qui demande AltGr.
- **L’usage des touches mortes** est la part tapée avec une touche morte. En AZERTY
  français, sur Wikipédia en français, elle est de
  {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}}.
- **Les caractères impossibles à taper** sont ceux que la disposition n’a pas du tout.
  Un bon analyseur les montre, car un caractère sauté ne coûte rien et peut faire
  paraître une disposition meilleure qu’elle ne l’est.

Ces mesures comptent surtout pour le français et pour le code. Elles expliquent aussi
pourquoi une disposition pensée pour l’anglais seul ne devrait pas être classée sur un
texte français sans vérifier ce qu’elle sait taper.

## Pourquoi le poids de chaque mesure est-il un choix ?

Toutes les valeurs ci-dessus se mesurent, mais l’importance de chacune se décide, et
les outils ne sont pas d’accord :

- Le [Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)
  réunit dans un seul score la distance, l’usage des doigts et les enchaînements sur
  un même doigt ou une même main.
- [genkey](https://github.com/semilin/genkey),
  [Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer) et
  [keycraft](https://github.com/rbscholtus/keycraft) laissent régler les poids.
- L’[analyseur d’Ergo-L](https://ergol.org/stats/) ne donne aucune note globale et
  juge une disposition sur son critère le plus faible. Il cite la loi de Goodhart :
  quand une mesure devient un objectif, elle cesse d’être une bonne mesure.

Ergopti Lab donne à chaque mesure un poids, en points par point de pourcentage. Avec
les réglages d’origine, un SFB pèse {{data:analysis.weights.sfb}} points, un SFS
{{data:analysis.weights.sfs}} et un roulement vers l’intérieur
{{data:analysis.weights.roll_in}} (c’est une récompense). Tous ces poids se modifient
dans le [comparateur](page:lab-compare), où l’on voit aussitôt le classement bouger.
L’article [sur la note d’une disposition](article:how-ergopti-scores-a-layout) explique le
modèle en entier.

## Comment mesure-t-on les mots par minute et la précision ?

Ces valeurs décrivent la personne qui tape, pas la disposition.

- **Les [mots par minute](term:words-per-minute) (wpm)** : les recherches sur la saisie
  de texte comptent comme un « mot » toute suite de cinq caractères. L’étude sur
  136 millions de frappes divise la longueur du texte recopié, en mots, par le temps
  écoulé entre le premier et le dernier appui, en minutes. Ses 168 000 volontaires
  tapaient en moyenne 51,56 mots par minute (écart type de 20,2).
- **La [précision](term:typing-accuracy)** et le taux d’erreur : la même étude mesure
  le taux d’erreurs non corrigées. C’est la distance d’édition entre le texte affiché
  et le texte tapé, divisée par la plus grande des deux longueurs. La moyenne était de
  1,167 %. Un test de frappe peut compter autrement : Monkeytype définit la précision
  comme le pourcentage de touches pressées correctement, si bien qu’une erreur corrigée
  avec Retour arrière compte quand même.

Un [test de frappe](term:typing-test) donne ces chiffres pour une personne, un jour
donné, alors qu’un analyseur estime l’effort pour n’importe qui. Les deux ne répondent
pas à la même question.

## Que faut-il retenir ?

- Une mesure est une part de paires ou de triplets de lettres, pour une disposition, un
  corpus et un clavier.
- Le SFB est la mesure la plus surveillée : un doigt qui presse deux touches
  différentes de suite ne peut pas faire se chevaucher ses mouvements.
- Les roulements et l’alternance décrivent la fluidité ; les redirections, les ciseaux
  et les extensions latérales décrivent la gêne.
- La charge des doigts, celle des auriculaires, l’usage de la rangée de repos et la
  distance disent qui travaille, et jusqu’où.
- Les modificateurs, les touches mortes et les caractères impossibles à taper comptent
  pour le français et pour le code.
- Les poids sont des opinions. Les dispositions se comparent sur le même corpus et avec
  les mêmes réglages dans le [comparateur](page:lab-compare), et l’avis de ses propres
  mains compte aussi.
