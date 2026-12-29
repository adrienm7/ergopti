---
type: article
slug: how-ergopti-scores-a-layout
locale: fr
translates: 'f12baf374a8f'
title: Comment Ergopti note une disposition de clavier
summary: Ergopti réunit de nombreuses mesures dans un seul score. Chacune ajoute ou retire des points, selon un poids réglable, et certains coûts augmentent avec la pénibilité du mouvement. Une disposition incapable de taper toutes les lettres est classée dernière. Le score devient ensuite une note, où QWERTY vaut 100.
description: 'Le score des dispositions dans Ergopti : contributions pondérées, barèmes, poids d’accès, dispositions incomplètes et note où QWERTY vaut 100.'
keywords:
  - score disposition de clavier
  - comment comparer des dispositions de clavier
  - classement des dispositions de clavier
  - analyseur de disposition clavier poids
  - meilleure disposition de clavier note
  - score ergopti
---

Un [analyseur de dispositions](term:layout-analyzer) mesure des dizaines de
choses. Il y a les [bigrammes de même doigt](term:same-finger-bigram) (SFB),
c’est-à-dire deux touches de suite tapées par un même doigt. Il y a aussi les
[roulements](term:roll), les [redirections](term:redirect), la [charge des
doigts](term:finger-load), la distance et d’autres encore. Pour classer des
dispositions, il faut réunir tout cela en un seul nombre. Ce nombre est un
[score pondéré](term:weighted-score), et chacun des choix qui le composent est
un jugement.

Cet article explique comment est construit le score d’[Ergopti
Lab](page:lab-compare), et quelles décisions le mainteneur a prises en chemin.
Une règle avant tout : **les poids sont des réglages, pas des mesures.** Ils
disent quelle importance on accorde à chaque mesure. Tous se modifient dans les
réglages du score du comparateur, et le classement suit.

## Une seule formule : signe × poids × valeur

Chaque mesure `m` apporte une contribution :

```text
contribution(m) = sign(m) × weight(m) × value(m)
total = Σ contributions
```

- Le **signe** (`sign`) vaut +1 quand plus haut veut dire mieux (roulements vers
  l’intérieur, usage de la rangée de repos). Il vaut −1 quand plus bas veut dire
  mieux (SFB, distance).
- Le **poids** (`weight`) dit combien de points vaut une unité de la mesure : un
  point de pourcentage, ou un millimètre pour les distances. C’est toujours un
  nombre positif ou nul, et un poids de 0 retire la mesure du score.
- La **valeur** (`value`) est ce que l’analyseur a mesuré sur le corpus et le
  clavier choisis.

Une mesure de pénalité retire donc des points, une mesure de récompense en
ajoute, et le total est leur somme. Le comparateur affiche chaque contribution à
côté de sa mesure, ce qui montre ce qui fait monter ou descendre une
disposition.

Les valeurs par défaut se trouvent dans un seul fichier, `score_weights.json`,
que lisent aussi bien le site que l’application. Par exemple, le poids des SFB
est de {{data:analysis.weights.sfb}}, celui des skipgrammes de même doigt de
{{data:analysis.weights.sfs}} et celui des roulements vers l’intérieur de
{{data:analysis.weights.roll_in}}. Les raisons de ces choix sont écrites dans
l’étude de l’analyseur, dans le dépôt, à la section « Default weights ».

## Des planchers pour ignorer les petits écarts

Une mesure de pénalité peut avoir un **plancher** (`floor`). Seule la part
au-dessus du plancher coûte alors des points :

```text
value(m) = max(0, metric − floor(m))
```

L’idée vient de l’optimiseur de Cyanophage. Elle évite que d’infimes écarts
entre deux bonnes dispositions décident du classement. Avec un plancher sur les
SFB, par exemple, deux dispositions qui restent toutes les deux en dessous ne
paieraient rien pour leurs SFB.

Par défaut, tous les planchers sont à 0 : la valeur entière compte. Le
mainteneur les y a laissés le 24 novembre 2026. Chacun peut être relevé dans les
réglages du score.

## Des barèmes, car tous les SFB ne se valent pas

Un poids unique ne peut pas dire qu’un SFB est pire qu’un autre. Le 21 novembre
2026, le mainteneur a donc transformé certains poids en **barèmes**. Le poids
reste la base, et un tableau de facteurs le multiplie selon le type
d’événement :

- **Les SFB selon les rangées traversées.** Les deux touches peuvent être sur la
  même rangée ou à une rangée d’écart (de la rangée de repos à celle du haut).
  Elles peuvent aussi être à deux rangées et plus (du bas vers le haut). Un SFB sur deux rangées coûte
  {{data:analysis.grades.sfb.two_rows}} fois la base.
- **Les sauts de rangée.** Ce sont deux doigts différents d’une même main, sur
  des rangées différentes. Dans les discussions en français, le mainteneur parle
  de « skipgramme », mais ce n’est pas le [skipgramme de même
  doigt](term:same-finger-skipgram). Le barème croise les doigts (voisins,
  séparés par un doigt, index et auriculaire) et les rangées (une, deux ou
  plus). Son poids est de {{data:analysis.weights.row_jump}}, la moitié de celui
  des SFB. Le mouvement d’un seul doigt est toujours un SFB, jamais un saut de
  rangée : rien n’est donc compté deux fois.
- **La distance selon le doigt.** Se déplacer d’une touche coûte moins à l’index
  qu’à l’auriculaire.
- **Un interrupteur pour l’alternance.** Il est possible de choisir que
  l’[alternance des mains](term:alternation) ne rapporte aucun point.
- **Les séries d’une même main.** Plus une [série d’une même
  main](term:same-hand-run) s’allonge, plus elle coûte. Chaque frappe pèse un
  multiplicateur fixé par la longueur de sa série : une alternance compte pour
  un, une série de trois touches pour davantage, et ainsi de suite. L’exemple de
  mauvaise série que donne le mainteneur est un mot entier tapé d’une seule
  main.

Le mainteneur a fixé l’ordre, du pire au moins grave. Un SFB sur deux rangées
vient en tête, devant un SFB sur une rangée. Suivent les sauts de rangée : entre
doigts voisins, puis entre doigts séparés par un doigt, et enfin entre l’index et
l’auriculaire. Un test du dépôt garantit cet ordre. Avec tous les facteurs à 1 et les deux nouveaux poids à 0,
on retrouve exactement l’ancien score sans barème.

Les facteurs de départ ont été proposés d’après Cyanophage, genkey, Oxeylyzer et
le Keyboard Layout Optimizer, et adoptés après un rapport sur la façon dont ils
changent le classement. Le mainteneur peut encore les revoir.

## Le trajet des SFB, et pourquoi leur poids a changé

Le 19 novembre 2026, le mainteneur a fixé le poids des SFB à
{{data:analysis.weights.sfb}} et ajouté le [trajet d’un même
doigt](term:same-finger-travel), avec un poids de
{{data:analysis.weights.sfb_distance}} par millimètre. La raison en est qu’un
SFB long, ou tapé par l’auriculaire, est pire qu’un SFB court de l’index, ce
qu’un poids unique ne sait pas dire. Avec ces deux nombres, un SFB d’une touche
à l’index doit environ la moitié de son coût au montant fixe et l’autre moitié à
son trajet. Un poids plus élevé pour le trajet a été essayé le même jour, puis
abandonné, car il déplaçait trop tous les totaux. Le compte rendu de cette
décision demande d’ajuster ces deux nombres plutôt que de revenir à un poids
unique pour les SFB. L’article sur [la mesure des SFB](article:how-we-measure-sfb)
explique comment le trajet est mesuré.

## Les poids d’accès : ce que coûtent AltGr et les touches mortes

La façon d’obtenir un caractère compte aussi. Trois **poids d’accès** lui
donnent un prix, pour chaque caractère tapé ainsi :

| Poids            | Par défaut                               | S’applique quand                                 |
| ---------------- | ---------------------------------------- | ------------------------------------------------ |
| `modifier_usage` | {{data:analysis.weights.modifier_usage}} | Maj ou AltGr est maintenue.                      |
| `altgr_usage`    | {{data:analysis.weights.altgr_usage}}    | AltGr est maintenue, en plus du poids ci-dessus. |
| `dead_key_usage` | {{data:analysis.weights.dead_key_usage}} | Le caractère passe par une touche morte.         |

La position de la touche [AltGr](term:altgr) ou de la [touche
morte](term:dead-key) a également un coût, comme n’importe quel appui, avec sa
distance, son doigt et ses paires. Une touche morte tapée par le même doigt que
la lettre précédente forme donc aussi un SFB.

Avec les valeurs par défaut, une touche directe, même excentrée, vaut mieux
qu’une touche morte ; une touche morte vaut mieux qu’AltGr ; et les deux valent
mieux qu’un SFB. Ces poids peuvent être modifiés pour d’autres habitudes de
frappe : si `altgr_usage` passe sous `dead_key_usage`, c’est AltGr qui est
préférée.

Ces trois poids ont encore un rôle. Quand une disposition offre plusieurs façons
de taper un caractère, le moteur prend la moins coûteuse dans chaque contexte.
Comme les poids d’accès décident de ce choix, ils sont ceux de l’utilisateur.
En changer un oblige le comparateur à taper de nouveau les dispositions, et pas
seulement à refaire le calcul du score. Les autres poids ne servent qu’à
classer. Le choix de la façon de taper s’appuie sur leurs valeurs par défaut, si
bien que changer le classement ne change jamais la façon dont le texte est tapé.

## Les dispositions incomplètes en fin de classement

Le 17 novembre 2026, le mainteneur a ajouté une règle stricte. Une disposition
est **incomplète** si elle ne peut pas taper l’espace, toutes les lettres de a à
z et toutes celles de A à Z sur le clavier choisi. Minuscules et majuscules sont
vérifiées séparément : une disposition qui a `a`, mais aucun moyen de taper `A`,
est privée de `A`. Tous les moyens sont acceptés, qu’il s’agisse d’une touche
morte, d’une combinaison de touches ou d’un autre niveau, mais pas un caractère
de remplacement typographique.

Une disposition incomplète est classée après toutes les autres, quel que soit
son score, et le comparateur indique ce qui lui manque. Les caractères
non pris en charge avaient déjà une pénalité proportionnelle, de poids
{{data:analysis.weights.unsupported}}, mais elle ne suffisait pas. Une version
d’Ergopti sans `k`, `w` ni `z` ne perdait que quelques points et restait bien
classée, alors que personne n’aurait pu s’en servir.

Les lettres accentuées, les chiffres et les symboles ne sont pas exigés et
n’entraînent que la pénalité `unsupported`. Une disposition anglaise garde donc
un classement normal sur un texte français. Les caractères exigés dépendent du
modèle de disposition, et non du corpus : une lettre absente du texte reste
obligatoire. Et sur un clavier auquel il manque des touches, les caractères de
ces touches manquent aussi.

## De petits bonus pour la couverture et la simplicité

Le 16 novembre 2026, le mainteneur a ajouté deux petits bonus, séparés des
mesures d’effort :

- **La couverture.** C’est le nombre de caractères différents qu’une disposition
  peut taper, par n’importe quel moyen, divisé par un plafond fixe de
  {{data:analysis.model.coverage_cap}}, avec un maximum de 100 %. Ce plafond est
  fixe, et ne dépend pas de la meilleure des dispositions comparées : la valeur
  d’une disposition ne dépend donc jamais des autres. Avec un poids de
  {{data:analysis.weights.coverage_bonus}}, le bonus entier reste inférieur à un
  point de SFB. Un test vérifie qu’une disposition factice riche en caractères
  mais aussi en SFB passe derrière une disposition minuscule qui n’a pas de SFB.
- **La simplicité.** C’est la moyenne de trois règles vérifiables
  objectivement. Les accents doivent être sur la touche de leur lettre de base,
  et les chiffres dans l’ordre. Les signes qui vont par deux, comme `(` et `)`,
  doivent être côte à côte. Son poids est de {{data:analysis.weights.simplicity}}. Des idées plus
  vagues, comme « une logique cohérente des couches », ont été écartées, car
  toute définition finit par favoriser la conception d’une disposition en
  particulier.

## Des points à la note

Seuls, des points ne parlent guère au lecteur. Le 24 novembre 2026, le
mainteneur a donc choisi une **note** (`mark`) calée sur [QWERTY](term:qwerty),
avec le même corpus, le même clavier et les mêmes réglages :

```text
cost = − total
mark = 100 × (2 − cost / cost(QWERTY))
```

QWERTY vaut toujours 100. Une disposition qui coûte 23 % de moins que QWERTY
vaut 123. Une disposition qui ne coûte rien vaut 200, et il n’y a pas de
plafond. La note varie de façon linéaire avec le total : elle classe donc les
dispositions exactement comme lui. Un rapport a été écarté, car le coût des
bonnes dispositions est proche de zéro, ce qui donnerait des notes énormes, et
aucune valeur pour un coût nul. Le coût de QWERTY lui-même peut être nul ou
négatif, avec un texte factice ou des réglages qui ne donnent que des
récompenses. L’analyseur refuse alors de donner une note plutôt que d’en inventer une.

## Essayer d’autres poids

Les réglages du score s’ouvrent dans l’onglet Accueil de [Comparer des
dispositions dans Ergopti Lab](page:lab-compare). Dès que l’on change un poids,
un plancher ou un barème, le classement se met à jour. Ces réglages, barèmes
compris, peuvent être enregistrés dans un fichier, puis rechargés.
L’[optimiseur](page:lab-optimise) prend le même score pour objectif : de
nouveaux poids changent donc aussi ce qu’il cherche.

Un score différent n’est pas un score faux. Les autres analyseurs pondèrent les
choses à leur manière, et Ergopti Lab affiche leurs scores à côté du sien. La
question utile n’est pas « quelle est la meilleure disposition ? »{en: which
layout is best?}, mais « quelle disposition convient à ce qui compte pour
moi ? »{en: which layout fits what I care about?}.

## Ce qu’il faut retenir

- Chaque mesure ajoute signe × poids × valeur, et le total en est la somme.
- Les poids sont des réglages : ils expriment des préférences, et non des faits
  sur une disposition.
- Les planchers, désactivés par défaut, ignorent les petits écarts, et les
  barèmes rendent certains mouvements plus coûteux que d’autres.
- AltGr et les touches mortes ont un coût par caractère, et ces poids décident
  aussi de la façon de taper un caractère quand il en existe plusieurs.
- Une disposition qui ne peut pas taper toutes les lettres et l’espace est
  classée dernière.
- La note place QWERTY à 100, sur le même corpus et avec les mêmes réglages.
