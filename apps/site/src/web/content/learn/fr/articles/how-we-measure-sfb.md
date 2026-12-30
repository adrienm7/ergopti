---
type: article
slug: how-we-measure-sfb
locale: fr
translates: 'bb0dbd3b7214'
title: Comment l’analyseur d’Ergopti compte les SFB et les SFS
summary: L’analyseur d’Ergopti compte les lettres, paires et triplets d’un texte une fois, puis les reporte sur les touches de chaque disposition. Deux touches différentes de suite sous un doigt forment un SFB. Les touches mortes comptent, pas les modificateurs maintenus. D’autres règles donnent d’autres chiffres.
description: Comment notre analyseur compte les bigrammes et skipgrammes de même doigt, touches mortes comprises, et pourquoi d’autres outils trouvent autre chose.
keywords:
  - calcul du taux de sfb
  - bigramme de même doigt pourcentage
  - sfb clavier définition
  - skipgramme de même doigt
  - analyseur de disposition de clavier
  - différence de sfb entre analyseurs
---

Un [bigramme de même doigt](term:same-finger-bigram) (SFB) se compose de deux touches
pressées d’affilée par le même doigt. En QWERTY, taper `ed` sollicite deux fois le
majeur gauche : une fois sur la rangée du haut, une fois sur la rangée de repos. Le
doigt doit se déplacer entre les deux appuis, et rien d’autre ne peut se faire en
parallèle. C’est pourquoi presque tous les
[analyseurs de disposition](term:layout-analyzer) donnent un pourcentage de SFB.

L’idée est simple, mais le comptage ne l’est pas. Cet article explique étape par étape
comment l’analyseur d’[Ergopti Lab](page:lab) compte les SFB et les
[skipgrammes de même doigt](term:same-finger-skipgram) (SFS). On y verra aussi pourquoi un autre
outil peut donner un chiffre différent pour la même disposition et le même texte.

## Étape 1 : compter le texte une seule fois, sans disposition

L’analyseur part d’un [corpus](term:corpus) : un livre, une série d’articles ou un
texte collé. Il le lit une fois et n’en garde que des comptages :

- combien de fois chaque caractère apparaît (les unigrammes) ;
- combien de fois chaque paire de caractères voisins apparaît (les
  [bigrammes](term:bigram)) ;
- combien de fois chaque suite de trois caractères apparaît (les
  [trigrammes](term:trigram)).

Ces comptages s’appellent des [n-grammes](term:n-gram). Comme ils ne dépendent
d’aucune disposition, ils sont mis en cache et resservent pour toutes celles que l’on
compare. Le texte lui-même n’est pas conservé.

Un skipgramme réunit le premier et le dernier caractère d’une suite de trois, avec un
caractère entre eux. Ces paires sont donc simplement les deux bouts de chaque
trigramme, et l’analyseur n’a pas besoin d’une table de plus.

::demo{name="ngram-counter"}

## Étape 2 : reporter les comptages sur les touches

Qu’une paire soit un SFB ou non dépend de la disposition. Le classement ne se fait
donc qu’au moment de noter une disposition : l’analyseur cherche comment chaque
caractère se tape et en tire un flux d’appuis sur des touches.

Un caractère peut demander plus d’un appui :

- **Une [touche morte](term:dead-key)** est un vrai appui. Pour obtenir `ê` de cette
  façon, on appuie sur l’accent circonflexe, puis sur `e`. La touche morte a donc sa
  place dans le flux, sous son propre doigt, et forme des paires avec la touche qui la
  précède et celle qui la suit. Si elle revient au même doigt que la lettre
  précédente, c’est un SFB, même si le texte ne montre qu’un caractère.
- **Une [touche de modification](term:modifier-key)**, comme Maj ou
  [AltGr](term:altgr), est maintenue au lieu d’être tapée à son tour. Elle compte dans
  la charge des doigts, la distance et les mesures sur les modificateurs, mais pas dans
  les bigrammes ni les trigrammes. Maintenir Maj pour une majuscule ne crée donc pas de
  SFB à lui seul.

Les paires et les triplets de touches sont reconstruits exactement à partir des tables
de caractères. Les paires internes à un caractère viennent de son nombre d’apparitions.
La paire à cheval sur deux caractères vient de leur bigramme, et les triplets à cheval sur
trois caractères, de leur trigramme. Un caractère que la disposition ne sait pas du tout
taper est dit **non pris en charge**. Il disparaît des paires dont il ferait partie, et la
disposition reçoit une pénalité à part.

### Quand une disposition offre plusieurs façons de taper

Certaines dispositions tapent un même caractère de deux façons, par exemple une lettre
qui a sa propre touche et que l’on obtient aussi avec une touche morte. Le moteur
d’Ergopti tape chaque occurrence de la façon la moins coûteuse dans son contexte, comme
on le ferait au clavier. Ce contexte, il le lit dans le trigramme où se trouve le
caractère. Ce choix peut faire baisser le taux de SFB d’une disposition par rapport à
une façon de taper toujours identique. Les notes de conception du dépôt le montrent
pour Ergo-L, dont la part de SFB diminue quand ses secondes façons sont autorisées.

## Étape 3 : décider de ce qui est un SFB

Une fois le flux de touches prêt, les règles sont courtes :

- **SFB** : deux appuis consécutifs du même doigt sur deux touches _différentes_.
- **[Répétition de touche](term:same-key-repeat)** : deux fois la même touche (`ll`
  dans <span lang="en">hello</span>). Elle est comptée à part et n’est pas un SFB.
- **SFS** (skipgramme de même doigt) : la première et la troisième touche d’un
  trigramme sous le même doigt, là encore sur des touches différentes. Dans
  <span lang="en">the</span> en QWERTY, aucun doigt ne sert deux fois. Dans
  <span lang="en">dec</span>, en revanche, le `d` et le `c` reviennent tous deux au
  majeur gauche, tout comme le `e` qui les sépare. Ce triplet contient donc deux SFB
  et un SFS.

Chaque part est un pourcentage des bigrammes ou des trigrammes de touches **hors
espace**. Les pouces font exception. Deux touches différentes tapées d’affilée par le
même pouce, comme une lettre placée sous le pouce puis l’espace, forment un SFB de
pouce, et celui-ci est compté.

::demo{name="sfb-highlighter"}

### Les SFB sont gradués selon les rangées

Un doigt qui passe de la rangée de repos à celle du haut travaille moins qu’un doigt
qui saute de la rangée du bas à celle du haut. Le score d’Ergopti gradue donc chaque
SFB selon les rangées que le doigt franchit : même rangée, une rangée, deux rangées ou
plus. C’est le SFB de deux rangées qui coûte le plus. Ces niveaux sont des réglages,
décrits dans
[Comment Ergopti note une disposition](article:how-ergopti-scores-a-layout).

## Étape 4 : ajouter la distance parcourue

Un simple pourcentage met tous les SFB sur le même plan. Pourtant, un petit mouvement
de l’index est moins gênant qu’une longue extension de l’auriculaire. Le moteur ajoute
donc une deuxième mesure, la
[distance parcourue par un même doigt](term:same-finger-travel) (`sfb_distance`). Le
calcul se fait ainsi :

1. Pour chaque SFB, prendre la distance entre les centres des deux touches, en
   millimètres (une touche a une largeur de 19,05 mm).
2. La multiplier par le facteur du doigt : {{data:analysis.model.same_finger_factor.pinky}}
   pour l’auriculaire, {{data:analysis.model.same_finger_factor.ring}} pour
   l’annulaire, {{data:analysis.model.same_finger_factor.middle}} pour le majeur et
   {{data:analysis.model.same_finger_factor.index}} pour l’index.
3. La pondérer par la fréquence de la paire, et exprimer la somme pour 100 bigrammes
   de touches.
4. Ajouter la même somme sur les skipgrammes, pour 100 trigrammes de touches, avec une
   part de {{data:analysis.model.sfs_distance_share}}.

Les facteurs des doigts viennent de l’optimiseur de Cyanophage. L’idée de combiner les
SFB, les skipgrammes et la distance vient de trois outils. L’analyseur genkey a sa « vitesse des
doigts »{en: finger speed}, et Oxeylyzer sa pénalité de même doigt pondérée par la
distance. Le Keyboard Layout Optimizer, lui, a ses « répétitions de
doigt »{en: finger repeats}. Dans le score global, `sfb` pèse
{{data:analysis.weights.sfb}} points par point de pourcentage, et `sfb_distance`
{{data:analysis.weights.sfb_distance}} par millimètre. Le mainteneur a choisi ces
poids pour que, dans le coût d’un SFB d’une touche à l’index, la moitié environ soit
fixe et l’autre dépende de la distance.

## Comment comptent les autres analyseurs

Ergopti Lab montre aussi la note que d’autres analyseurs publics donnent à chaque
disposition, à partir des mêmes tables en cache. Chacun est réimplémenté d’après son
code source, sa documentation ou ses résultats publiés, et le dépôt indique à quel
point chaque reproduction est fidèle. Leurs choix diffèrent sur des points qui comptent
pour les SFB :

- **Keyboard Layout Analyzer (KLA)**, de patorjk, simule la frappe : les doigts
  reviennent à leur position de repos avant chaque caractère, et chaque appui est
  comparé au précédent. Sa part de « même doigt »{en: same finger} n’est qu’un élément
  d’une note sur 100.
- **genkey**, de semi, mesure la **vitesse des doigts** : la distance entre deux
  touches d’un même doigt, divisée par l’intervalle qui les sépare. La dextérité de chaque
  doigt entre aussi dans le calcul. L’outil compte les skipgrammes avec un écart de 1 à
  9 caractères, dont le poids diminue quand l’écart grandit. Il ne garde que les
  minuscules et quelques signes de ponctuation, et ne lit que la couche de base.
- **Oxeylyzer** compte les SFB et les skipgrammes avec un écart de 1 à 3, de moins en
  moins pondérés. Le tout est multiplié par la distance et divisé par un poids propre au
  doigt. Il lit un bloc de lettres et traite les majuscules avec un symbole pour Maj.
- **Keyboard Layout Optimizer**, de Dario Götz, additionne douze mesures pondérées, dont
  les « répétitions de doigt »{en: finger repeats}. Pour lui, un modificateur maintenu
  est un appui comme un autre.
- **cmini**, le robot de la communauté AKL (dispositions de clavier alternatives),
  donne le taux de SFB sur tous les bigrammes, uniquement à l’intérieur des mots. Il ne
  tient pas compte de la casse et se limite aux caractères de la couche de base.
- **L’optimiseur de Cyanophage** alourdit le poids des SFB de l’auriculaire et de
  l’annulaire, et ne compte que la partie de chaque mesure qui dépasse un seuil.
- **L’analyseur d’Ergo-L**, présent aussi dans Kalamine, suit les touches mortes et
  leurs enchaînements avec sa propre règle de préférence. Il distingue le SFU (même
  doigt, autre touche) du SKU (même touche). Il donne des statistiques plutôt qu’une
  note unique, et juge une disposition sur son plus mauvais critère.

Chacune de ces conceptions se défend : elles répondent à des questions légèrement
différentes.

## Pourquoi les chiffres diffèrent d’un outil à l’autre

Quand deux outils donnent des taux de SFB différents pour une même disposition, ce
n’est généralement pas un bug. Voici les premières causes à examiner :

1. **Le corpus.** Un roman français, Wikipédia en anglais et du code Python donnent des
   paires très différentes. Même deux textes français ne se ressemblent pas.
2. **Le filtre des caractères.** Certains outils écartent les majuscules, les chiffres,
   les accents ou la ponctuation avant de compter. Avec moins de paires, le
   dénominateur change.
3. **Les espaces et les retours à la ligne.** La plupart des outils, dont celui
   d’Ergopti, laissent l’espace hors des SFB. Certains coupent les n-grammes à chaque
   espace ou fin de ligne.
4. **Les touches mortes et AltGr.** La plupart des analyseurs voient une touche par
   caractère. Quand un caractère passe par une touche morte, ils l’écartent ou le
   comptent comme inconnu. Les moteurs d’Ergopti et d’Ergo-L suivent la touche morte et
   comptent son appui.
5. **Le doigté et la géométrie.** Le doigt attribué à chaque touche varie : pour la
   rangée des chiffres, avec l’Angle Mod, ou selon le pouce qui tape l’espace. Un
   clavier aux rangées décalées et un [clavier orthogonal](term:ortholinear-keyboard)
   (ortholinear) donnent aussi des distances différentes.
6. **L’écart des skipgrammes.** Ergopti ne compte qu’un écart d’un caractère, pour que
   son flux de touches reste exact. genkey va jusqu’à neuf, Oxeylyzer jusqu’à trois.
7. **Le choix de la façon de taper.** Taper chaque caractère de la façon la moins
   coûteuse dans son contexte, comme le fait Ergopti, peut donner moins de SFB qu’une
   façon fixe.

## Refaire le calcul dans Ergopti Lab

Chaque étape peut se vérifier dans
[Comparer les dispositions, dans Ergopti Lab](page:lab-compare) :

1. Choisir le corpus, ou coller son propre texte.
2. Choisir le clavier (ISO, ANSI, orthogonal ou en deux parties) et, au besoin, son
   propre modèle de doigts.
3. Sélectionner les dispositions. Les SFB, les SFS et la distance des SFB apparaissent
   avec les autres mesures.
4. Ouvrir « Autres analyseurs » pour voir la note officielle de chaque outil à côté de
   celle qu’il donnerait avec le doigté choisi.
5. Utiliser « Trace » pour taper un court texte et voir quelles paires sont pénalisées,
   touche par touche.
6. Copier le lien : il conserve le corpus, les dispositions et les réglages, et toute
   personne qui l’ouvre voit donc les mêmes chiffres.

::demo{name="layout-compare"}

Voici un exemple mesuré. Sur l’échantillon de Wikipédia en français, le taux de SFB
d’Ergopti est de {{data:analysis.ergopti.sfb.fr_wikipedia_1m}}, et celui de l’AZERTY de
{{data:analysis.azerty.sfb.fr_wikipedia_1m}}. Sur l’échantillon en anglais, il est de
{{data:analysis.ergopti.sfb.en_wikipedia_1m}} pour Ergopti et de
{{data:analysis.qwerty.sfb.en_wikipedia_1m}} pour le QWERTY. Ces valeurs viennent de
l’analyseur, pas de cette page. Elles changeront avec le corpus et la version de la
disposition, et c’est tout l’intérêt des étapes ci-dessus.

## Ce qu’il faut retenir

- Un SFB, ce sont deux touches _différentes_ tapées d’affilée par le même doigt ; la
  répétition d’une même touche est comptée à part.
- Ergopti compte le texte une fois, puis reporte les comptages sur les touches de chaque
  disposition.
- Les touches mortes sont des appuis et peuvent créer des SFB ; les modificateurs
  maintenus ne font pas partie des paires.
- La distance parcourue par un même doigt complète le simple pourcentage en tenant compte
  de la distance et de la force des doigts.
- Les outils n’ont ni les mêmes filtres, ni le même doigté, ni la même façon de compter.
  Des chiffres ne se comparent donc que s’ils viennent du même outil, du même corpus et
  du même clavier.
- Pour une vue plus large de ces mesures, l’article
  [Les mesures de la frappe expliquées](article:typing-metrics-explained) prend le
  relais.
