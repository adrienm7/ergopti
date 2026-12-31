---
type: article
slug: keeping-shortcuts-on-the-left
locale: fr
translates: 'b975cbc20ac5'
title: Garder Ctrl+Z, X, C et V sous la main gauche
summary: Sur QWERTY, annuler, couper, copier et coller se font de la main gauche, et la droite reste sur la souris. Colemak et Ergo-L les y laissent, Halmak les déplace, Ergopti et Hands Down ont trouvé d’autres solutions. Garder ces raccourcis réduit la liberté de placer les lettres, et nous le mesurons.
description: Comment Colemak, Halmak, Ergo-L, Hands Down et Ergopti traitent les raccourcis Ctrl+Z, X, C et V, ce que chacun y perd, et comment nous les notons.
keywords:
  - garder ctrl c ctrl v disposition clavier
  - raccourcis clavier main gauche souris
  - colemak raccourcis zxcv
  - copier coller disposition alternative
  - raccourcis clavier bépo ergopti
  - raccourcis à une main
---

La plupart des gens tiennent la souris de la main droite. Sur QWERTY et sur AZERTY, cela
s’accorde bien avec les raccourcis les plus courants : Ctrl+Z, X, C et V sont tous du
côté gauche, sous la main gauche. On sélectionne un mot à la souris, on appuie sur
Ctrl+C de la main gauche, on se déplace, puis on appuie sur Ctrl+V. Une nouvelle
disposition qui déplace ces lettres casse cette habitude, et les créateurs y ont répondu
de façons très différentes.

## Pourquoi la main gauche compte

Un raccourci dépend de la lettre de la disposition, pas de sa position. Si une
disposition place `C` à droite, Ctrl+C passe à droite aussi, et la main droite
doit lâcher la souris. Le site d’Ergopti décrit cet aller-retour : la main
droite va de la souris au clavier, tape, puis retourne à la souris. Une bonne
disposition, dit-il, permet de faire beaucoup d’actions courantes avec la seule
main gauche, « sans lâcher la souris »{fr: without letting go of the mouse}.

L’ennui, c’est que les lettres `Z`, `X`, `C` et `V` comptent aussi pour la
frappe. Les figer à leur place retire de la liberté à qui conçoit la
disposition. Reste à savoir ce que vaut cette liberté.

## Colemak : les laisser à leur place

Colemak, sortie en 2006, a fait de la facilité d’apprentissage un objectif
central. Sa page « Facile à apprendre » cite en premier les raccourcis
compatibles, qui gardent tous leur place de QWERTY. Ce sont Ctrl+Z, X, C, V, B,
W et A sur Windows, et Commande+Z, X, C, V, B, Q, M et H sur Mac. La FAQ de Colemak explique
pourquoi en critiquant Dvorak : « Il n’est pas confortable d’utiliser les
raccourcis Ctrl-Z/X/C/V de la main gauche en tenant la souris de la main droite.
Colemak conserve ces raccourcis à leur position de QWERTY. »{en: It's not
comfortable to use Ctrl-Z/X/C/V shortcuts with the left hand while holding the
mouse with the right hand. Colemak conserves those shortcuts in their QWERTY
positions.}

Le prix se paie ailleurs. Avec le bas du clavier figé à gauche, les autres
lettres ont dû se placer autour. Les lettres `D` et `H` de Colemak, dans les
colonnes centrales, sont ensuite devenues son choix le plus critiqué. Colemak
Mod-DH les a déplacées ([pourquoi Mod-DH a déplacé D et
H](article:why-colemak-dh-moved-d-and-h)). La contrainte n’explique pas tout à elle
seule, mais elle a réduit les options.

## Halmak : des raccourcis sans protection

Halmak est issue d’un algorithme génétique, dans le projet `keyboard-genetics` de son auteur. Son README parle d’« une disposition de clavier conçue par une
IA »{en: an AI designed keyboard layout}. Les raccourcis ne faisaient pas partie
des règles de la recherche : le fichier actuel du générateur verrouille même `C`
sur la touche `V` de QWERTY. Dans la configuration Karabiner du README, la
touche `C` de QWERTY tape `v`, et la touche `V` tape `c`. Quant à `x`, il
passe à droite, sur la touche de la virgule de QWERTY.

Josh Wulf, un développeur passé à Halmak, en a raconté l’effet en 2019. La
version pour Mac gardait les raccourcis à leur place de QWERTY dans certaines
applications, mais pas dans d’autres. Dans Chrome et VS Code, « le raccourci
change », puisque Halmak échange `C` et `V`. Il a créé sa propre version de la
disposition pour que les raccourcis suivent Halmak partout, et a remarqué que
Cmd-X devenait malcommode. Son commentaire : « Je parie qu’on n’a pas demandé à
l’IA d’optimiser pour ça »{en: I bet that the AI wasn't requested to optimize for that.}. Une note qui ne voit jamais les raccourcis ne peut pas les protéger.
L’article sur [les dispositions calculées ou faites à la
main](article:generated-or-hand-made-layouts) le montre bien.

## Ergo-L : à gauche, mais pas forcément à la même place

Ergo-L est une disposition pour le français et l’anglais. D’après sa page de
présentation, les raccourcis usuels Ctrl-Q, A, S, Z, X, C et V sont devenus «
indispensables » quand la main droite tient la souris. Elle rappelle que Dvorak a été
achevée bien avant la généralisation de la bureautique, et ne tient donc pas compte de
ces raccourcis. Ergo-L suit l’approche de Colemak et de Workman, en s’autorisant un
écart. La lettre `C` a été déplacée pour améliorer les enchaînements de lettres, mais
Ctrl+C se fait toujours de la seule main gauche.

C’est une voie intermédiaire. La règle n’est pas « la même touche que sur
QWERTY »{en: same key as QWERTY}, mais « toujours sous la main
gauche »{en: still on the left hand}. On garde ainsi l’habitude des raccourcis à
une main, tout en laissant un peu de place à l’optimiseur.

## Hands Down : détacher les raccourcis des lettres

Les dispositions Hands Down d’Alan Reiser résolvent le problème par le
micrologiciel, le programme interne du clavier. Pour un clavier programmable, la
page de la version Neu propose des combinaisons de deux touches, pressées
ensemble. Elles servent à annuler, couper, copier, coller, tout sélectionner et
rechercher. Le raccourci ne dépend plus de la place de `Z`, `X`, `C` ou `V`. Les
lettres peuvent donc aller là où la frappe le demande ([en savoir
plus sur ces combinaisons](article:magic-keys-adaptive-keys-and-combos)). En
contrepartie, il faut un clavier capable de faire tourner un tel micrologiciel.

## Ergopti : les raccourcis sur d’autres touches

[Ergopti](page:ergopti) place ses voyelles à gauche : les consonnes des
raccourcis classiques sont donc passées à droite. Son auteur a vu le problème
dès le début, et l’a résolu en dupliquant ces raccourcis sur les voyelles
accentuées. Ctrl+X, Ctrl+C, Ctrl+V et Ctrl+Z restent à gauche : ils se tapent
avec Ctrl+Ê, Ctrl+É, Ctrl+À et Ctrl+È, tous sous la main gauche.

Deux autres possibilités s’y ajoutent. La version d’Ergopti pour ErgoDox suggère des
touches Copier, Coller, Couper et Alt+Tab sur le bord gauche, car ces claviers peuvent
placer Maj, Verr. Maj et Tab sous les pouces. Sur un clavier ISO standard, l’application
[Ergoptia](page:ergoptia) s’appuie sur le [tap-hold](term:tap-hold), où un appui bref et
un appui long font deux choses. Un appui bref sur Maj gauche envoie Copier. Sur Windows
et Linux {{data:platforms.ergoptia.linux.badge}}, Ctrl gauche envoie Coller et Tab
revient à la fenêtre précédente, comme Alt+Tab. Sur un Mac, c’est Fn qui envoie Coller.
Maintenues, Maj et Ctrl gardent leur rôle habituel.

## Comment nous notons les raccourcis

L’analyseur d’Ergopti a une mesure pour cela, `shortcut_left`. Chaque lettre de
A à Z reçoit une note d’utilité de 1 à 10, et chaque touche une note de
facilité. La mesure est la somme des produits utilité × facilité de toutes les
lettres de raccourci, divisée par la somme des utilités. Une lettre placée à
droite compte pour 0. Quand une disposition définit sa propre couche pour les
raccourcis avec Ctrl ou Commande, l’analyseur lit cette couche au lieu des
lettres.

Les notes d’utilité sont une estimation éditoriale, et l’étude qui les a fixées
le dit : aucune étude publiée ne compte combien de fois chaque raccourci est
utilisé. Elles suivent un ordre, du plus universel au moins universel. Les
lettres `C`, `V`, `X` et `Z` ont 10, tandis que `A` et `S` (tout sélectionner,
enregistrer) ont 8. Rechercher, rétablir, nouvel onglet et fermer ont 6, et ainsi
de suite jusqu’à `J` et `M`, à 1.

Voici ce que donne cette mesure pour quelques dispositions, sur l’échantillon de
Wikipédia en anglais, sauf pour Ergo-L et Ergopti, mesurées sur celui en
français :

| Disposition | `shortcut_left`                                         |
| ----------- | ------------------------------------------------------- |
| QWERTY      | {{data:analysis.qwerty.shortcut_left.en_wikipedia_1m}}  |
| Colemak     | {{data:analysis.colemak.shortcut_left.en_wikipedia_1m}} |
| Dvorak      | {{data:analysis.dvorak.shortcut_left.en_wikipedia_1m}}  |
| Ergo-L      | {{data:analysis.ergol.shortcut_left.fr_wikipedia_1m}}   |
| Ergopti     | {{data:analysis.ergopti.shortcut_left.fr_wikipedia_1m}} |

Le poids de cette mesure dans la note globale est faible :
{{data:analysis.weights.shortcut_left}} points par point de pourcentage. Elle
doit faire pencher la balance entre deux dispositions proches, pas décider à
elle seule. C’est aussi la seule mesure que nos tests de propriétés s’attendent
à voir changer quand on inverse la gauche et la droite d’une disposition
([comment nous testons l’analyseur](article:testing-a-layout-analyzer)). Tout
l’intérêt est justement que la main gauche n’est pas la droite.

## Ce qu’il faut retenir

- Les raccourcis suivent les lettres : déplacer `Z`, `X`, `C` et `V`, c’est
  déplacer annuler, couper, copier et coller.
- Colemak les laisse en place ; Ergo-L les garde à gauche ; Halmak les déplace,
  et un utilisateur l’a remarqué.
- Hands Down et Ergopti détachent les raccourcis des lettres, avec des
  combinaisons de touches ou une couche Ctrl sur d’autres touches.
- Quand on se sert beaucoup de la souris, mieux vaut regarder où tombent ses
  raccourcis avant de changer de disposition. Le [Lab](page:lab-compare) permet
  de comparer les dispositions.
