---
type: article
slug: column-composition
locale: fr
translates: '7620226566a5'
title: 'Composer les colonnes : penser par doigt plutôt que par touche'
summary: Avant de placer la moindre lettre, certains concepteurs choisissent celles qui partageront un doigt. Le coût d’une colonne est la somme de ses paires de lettres. Recurva et Gallium sont nées ainsi en anglais. En français, des paires comme ou, ai, ou é avec e donneraient des colonnes très différentes.
description: Comment Recurva et Gallium choisissent les lettres qui partagent un doigt, avec un tableau de paires, et ce que ce tableau donnerait en français.
keywords:
  - créer une disposition de clavier
  - quelles lettres sur le même doigt
  - recurva disposition clavier
  - bigrammes de même doigt en français
  - optimiser une disposition de clavier
---

Concevoir une disposition, c’est poser la bonne lettre sur la bonne touche :
voilà du moins l’idée qu’on s’en fait. Certains concepteurs commencent pourtant
une étape plus tôt. Ils cherchent d’abord quelles lettres peuvent partager un
doigt sans se gêner, et ne décident des rangées qu’ensuite. C’est ce qu’on
appelle la composition des colonnes. Cet article montre comment Recurva et Gallium
s’en servent en anglais, et à quoi ressemblerait le même travail pour le
français.

## Un doigt est un ensemble de lettres

Chaque doigt tape toujours le même groupe de touches. Sur une disposition de
30 touches, l’annulaire gauche en a trois : une en haut, une sur la rangée de
repos et une en bas. Les trois lettres qui s’y trouvent, quelles qu’elles soient,
forment la **colonne** de ce doigt.

Un [bigramme de même doigt](term:same-finger-bigram) (SFB) se produit quand deux
touches différentes d’un même doigt se suivent. Peu importe donc, pour ce coût,
quelle lettre est en haut et laquelle est en bas : seul compte le fait qu’elles
soient ensemble. Pour une colonne qui contient `r` et `l`, le coût est le nombre
de fois où `rl` et `lr` apparaissent dans le [corpus](term:corpus). Ajouter une
troisième lettre ajoute les deux paires qu’elle forme avec les autres.

Il en va de même pour les
[skipgrammes de même doigt](term:same-finger-skipgram) (SFS), ces paires séparées
par une touche, comme `r_l` dans « relire ». L’article sur les
[skipgrammes après le SFB](article:same-finger-skipgrams-after-sfb) explique pourquoi
les concepteurs se sont mis à les compter.

Un petit tableau suffit ainsi à noter une colonne entière. Pour chaque paire de
lettres, il compte les [bigrammes](term:bigram) et les
[skipgrammes](term:skipgram), dans un ordre ou dans l’autre. C’est ce tableau que publie le README de Recurva.

## Recurva : de moins bonnes paires, un meilleur ensemble

Recurva est une disposition anglaise de 30 touches créée par GalileoBlues, à qui
l’on doit aussi Gallium. Son README annonce un but précis : les meilleurs chiffres
de bigrammes et de skipgrammes de même doigt qui restent utilisables. Le travail
doit aussi se partager à peu près également entre les mains. Toutes ses statistiques viennent, d’après
lui, du « Shai corpus ».

Le README s’ouvre sur un tableau de paires pour la lettre `L` :

```text
SFBs:  rl + lr   hl + lh   nl + ln
SFS:   rl + lr   hl + lh   nl + ln
```

Chaque case donne la part de la paire, dans les deux ordres. Dans les chiffres du
README, `hl` fait mieux que `rl` sur les deux lignes. À ne regarder que cela, on
mettrait `H` avec `L`. Mais le README prévient que « du point de vue de la
composition, c’est rarement vrai »{en: compositionally this is rarely true}, car
`R` est une lettre bien moins « accommodante » que `H`. Ses partenaires naturels
font beaucoup de skipgrammes, si bien que `R` finit en général seul sur
l’auriculaire, ou associé à `L`. Or `L` est difficile aussi : le README indique
qu’il ne va bien qu’avec `R`, `H`, `N` et `M`.

Tout l’esprit de la composition des colonnes est là. Il ne s’agit pas de trouver
le meilleur partenaire d’une lettre, mais de répartir d’un coup tout l’alphabet
en huit groupes, un par doigt. Et une « bonne » paire peut laisser une autre
lettre sans place.

### Les essais qui ont mené à Recurva

Le README raconte la recherche comme une histoire, avec les chiffres de chaque
essai :

1. **Ruthenium**, conçue avec l’auteur de Graphite, plaçait `R` sur l’auriculaire
   avec une colonne `LHM`. Selon son concepteur, elle « n’accomplit rien de
   vraiment notable »{en: doesn't really accomplish anything significant}, mais
   elle montrait la voie.
2. **Tungsten, Argon, Sulfur et Cobalt** réunissaient les colonnes `RN` et `LHM`
   et des voyelles à la manière de Semimak. Elles s’en sont approchées sans jamais
   la battre.
3. **Pycnantha** a essayé à la place des voyelles à la manière de Whorf.
4. **Recurva** a été trouvée « par accident, en explorant différentes compositions
   sur l’Oxey’s Layout Playground »{en: accidently while exploring different composition's on Oxey's Layout Playground}. Sur ce site, on échange des lettres en regardant bouger les statistiques.

Les colonnes retenues sont `RN` et `LHM`, là où Whorf et Semimak utilisent `RL`
et `HNB`. Pour le README, avoir mis `H` sous l’index de la main des voyelles est
« l’innovation principale ». Cela « n’est possible qu’en transformant les
colonnes `RL, HNB` en
`RN, LHM` »{en: can only be done by mutating the `RL, HNB` columns into `RN, LHM`}.
La dernière étape a été un petit échange à trois lettres : `Y` quitte la colonne
`C` de l’index, `B` y entre, et `K` rejoint la colonne du `T`. Partout ailleurs, ce
`K` formait avec `H` des SFB impossibles à éviter.

Le README ne cache pas non plus le prix à payer. Recurva bat Semimak « sur presque
tous les tableaux, sauf l’usage des doigts les moins
forts »{en: on almost all fronts except for usage of less domininant fingers} :
les doigts faibles travaillent davantage. Comparer des colonnes ne coûte pas cher ;
la force des doigts est une autre question, traitée dans
[les poids de force des doigts](article:finger-strength-weights).

## Gallium : des colonnes sans mode d’emploi

Gallium, disposition antérieure du même concepteur, donne moins de chiffres, et
son README ne nomme ni analyseur ni corpus. La méthode se lit pourtant dans ses
choix. Le `H` y est « la lettre de base de l’index, du côté des
voyelles »{en: the root vowel hand index letter}, pour modifier l’équilibre entre
roulements et alternance des mains. L’annulaire gauche réunit `R` et `L`. Plus
tard, `X` a été échangé avec `Q`, entre autres, parce que `QX` « n’arrive jamais ».
C’est le même raisonnement en miniature : deux lettres qui ne se rencontrent
jamais peuvent partager un doigt sans rien coûter.

## Pourquoi l’index est à part

L’index couvre deux colonnes, soit six touches sur une disposition de 30 touches,
et chaque paire de ses lettres peut faire un SFB. C’est pourquoi les concepteurs s’y méfient des lettres très courantes.

[Ergopti](page:ergopti) en donne un exemple clair en français. Son créateur
explique sur le site pourquoi le `E` est sur le majeur et non sur l’index,
contrairement au bépo. Sur l’index, les six touches de ce doigt pourraient toutes
faire un SFB avec lui, car le `E` s’associe avec presque toutes les lettres. Le
`U`, lui, ne s’associe qu’avec peu de lettres, ce qui en fait un voisin bien plus
sûr. L’article sur [la place du E dans Ergopti](article:why-ergopti-puts-e-where-it-is)
raconte toute l’histoire : c’est de la composition de colonnes, dite avec des mots
simples.

## À quoi ressembleraient des colonnes françaises ?

Les tableaux anglais ne se transposent pas. Le français a ses propres paires de
voyelles fréquentes, et `qu` y est presque toujours soudé. Les lettres accentuées
sont en outre autant de lettres en plus, à qui il faut aussi une colonne. L’article sur
[ce que le français demande à une disposition](article:what-french-needs-from-a-layout)
dresse le tableau d’ensemble.

Les fréquences du français donnent déjà quelques pistes :

- **`q` et `u` ne devraient pas partager un doigt.** Dans l’extrait de Wikipédia en
  français livré avec Ergopti Lab, `q` est presque toujours suivi de `u`. Cette
  seule paire ferait donc un SFB de la plupart des frappes de `q`.
- **Les paires de voyelles sont le vrai casse-tête.** Beaucoup de dispositions
  regroupent les voyelles sur une main, et certaines doivent alors partager un
  doigt. Mieux vaut compter des paires comme `ou`, `ai` et `ie` avant de choisir
  lesquelles.
- **`é` est une lettre, pas une décoration.** Il côtoie `e` dans des mots comme
  « créée » : les réunir sur un même doigt est un choix de colonne, et il a un vrai
  coût.

Nous ne dessinons pas ici une disposition française toute faite. En revanche, le
compteur de l’analyseur permet de compter les paires de n’importe quel texte :

::demo{name="ngram-counter"}

## Ce qu’il faut retenir

- Pour un doigt, le coût des frappes de suite est la somme de ses paires de lettres, ce qui
  rend les colonnes faciles à noter et à comparer.
- Le meilleur partenaire d’une lettre n’est pas toujours le meilleur choix pour
  l’ensemble, comme le montrent les colonnes `RN` et `LHM` de Recurva.
- Un tableau de paires dépend du corpus et de la langue : les colonnes de l’anglais
  ne sont pas celles du français.
- Les colonnes ne disent rien de la force des doigts ni des rangées, qui demandent
  d’autres vérifications.

Le [comparateur d’Ergopti Lab](page:lab-compare) montre les paires de même doigt de
n’importe quelle disposition sur les corpus intégrés. L’[optimiseur](page:lab-optimise),
lui, peut chercher des colonnes pour un corpus français ou anglais.
