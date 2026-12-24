---
type: article
slug: what-are-keyboard-layers
locale: fr
translates: '5809cc989e03'
title: Que sont les couches d’un clavier ?
summary: Une couche donne un second rôle aux mêmes touches. Maintenir ou activer une touche de couche change les lettres en flèches, en chiffres ou en symboles. Maj et AltGr sont de petites couches présentes dans toutes les dispositions ; les micrologiciels et les applications en ajoutent de plus grandes.
description: 'Les couches de clavier expliquées : niveaux et AltGr, couches momentanées, à bascule ou rémanentes, navigation, symboles, chiffres, et conseils de conception.'
keywords:
  - couche clavier définition
  - couche de navigation clavier
  - couche de symboles
  - couche numérique clavier compact
  - layer clavier mécanique
  - couches qmk
  - couches zmk
  - couches kanata
  - flèches sur la rangée de repos
  - couche altgr
---

Un clavier complet a plus de cent touches, un petit peut en avoir quarante, voire moins.
Tous deux permettent pourtant de taper les mêmes choses, grâce aux couches : le rôle
d’une touche change selon la couche active. Cet article explique comment fonctionne une
couche, comment on y accède, lesquelles sont les plus courantes et où elles peuvent se
trouver.

## Comment fonctionne une couche ?

Une [couche](term:layer) est un jeu complet de rôles pour les touches. La
[couche de base](term:base-layer) est celle que l’on obtient sans rien maintenir : les
lettres de la [disposition de clavier](term:keyboard-layout). Une autre couche peut mettre
des flèches, des chiffres ou des symboles sur les mêmes touches. Pour l’activer, on se sert
d’une touche, souvent placée sous un pouce.

On peut imaginer des feuilles transparentes posées sur le clavier, chacune portant de
nouvelles inscriptions pour certaines touches. La feuille du dessus l’emporte ; là où elle
est vierge, on voit celle du dessous. QMK fonctionne exactement ainsi : il parcourt les
couches actives de haut en bas, et une touche marquée comme transparente (`KC_TRNS`) laisse
passer l’appui vers la couche inférieure.

::demo{name="layer-switcher"}

## En quoi une couche diffère-t-elle d’un modificateur ou d’un niveau ?

Les trois notions sont proches, et leurs noms sont souvent confondus.

- Une [touche de modification](term:modifier-key), comme Ctrl, Alt, Windows ou Commande, ne
  change pas ce qu’une touche tape, mais ce que l’application en fait. Ctrl+C veut dire
  « copier » parce que l’application lit Ctrl et C ensemble.
- Un [niveau](term:shift-level) (<span lang="en">shift level</span> en anglais) est une
  colonne de caractères de la disposition elle-même. Maj donne accès au plus simple, celui qui
  change `a` en `A`. La documentation de [XKB](term:xkb), le système de clavier de Linux,
  publiée par X.Org, appelle ces colonnes
  « niveaux (de Maj) »{en: (shift) levels}. Ce sont les valeurs obtenues en combinant Maj et
  d’autres modificateurs.
- Une couche, au sens large que lui donnent les passionnés de clavier, peut faire de chaque
  touche tout autre chose. Ce peut être un caractère, une flèche, un raccourci, un clic de souris
  ou même une touche qui mène à une autre couche.

Maj est donc une petite couche, limitée aux caractères. Une couche de navigation est une grande
couche, qui envoie des flèches et des raccourcis.

### AltGr est-elle une couche ?

En pratique, oui. [AltGr](term:altgr), la touche Alt de droite de nombreux claviers européens,
donne accès à un troisième niveau, et souvent à un quatrième. Sur un clavier
[AZERTY](term:azerty) français, elle donne des caractères comme `@`, `#`, `€` et les crochets.
Sur la page de Microsoft consacrée au clavier Français (Standard, AZERTY), survoler Maj, Verr.
Maj ou AltGr montre chaque état de la disposition. Sur un Mac, Option joue un rôle semblable.
Pour en voir davantage, le guide du Visualiseur de clavier d’Apple dit d’« appuyer
sur une ou plusieurs touches de modification (comme Option et
Maj) »{en: press one or more modifier keys (such as Option and Shift)}. Sur Linux, XKB atteint
le troisième niveau avec une touche associée à `ISO_Level3_Shift`.

Le niveau AltGr d’une disposition se limite aux caractères, mais c’est une couche que tous les
ordinateurs comprennent déjà, sans aucun logiciel. Voilà pourquoi certaines dispositions, dont
[Ergopti](page:ergopti), y placent les symboles de programmation.

::demo{name="altgr-layer-demo"}

## Comment passe-t-on d’une couche à l’autre ?

Il existe quelques façons classiques de le faire, avec les noms qu’emploient QMK et ZMK.

### La couche momentanée

La couche n’est active que tant que la touche est maintenue : la relâcher ramène à la couche de
base. QMK l’écrit `MO(layer)`, ZMK `&mo` et kanata `layer-while-held`. C’est le choix le plus
courant, car on ne peut jamais rester « coincé » dans la mauvaise couche.

### Le layer-tap

Une touche [layer-tap](term:layer-tap) joue le rôle d’une touche ordinaire lors d’un appui bref, et
active une couche lors d’un appui long. C’est `LT(layer, kc)` dans QMK et Layer-Tap dans ZMK. Une
touche de pouce peut ainsi donner Espace d’un appui bref, et la couche de navigation quand on la
maintient. La distinction repose sur la même gestion du temps que pour les touches tap-hold en
général, où un appui bref et un appui long font deux choses différentes. L’article sur les
[modificateurs sur la rangée de repos](article:what-are-home-row-mods) (<span lang="en">home row
mods</span> en anglais) les présente.

### La couche à bascule

Un appui active la couche, un second la coupe : c’est `TG(layer)` dans QMK et `&tog` dans ZMK.
Ce fonctionnement convient à une couche utilisée longtemps, comme un pavé numérique pour saisir
des chiffres. Dans QMK, `TT(layer)` combine les deux : la touche est momentanée quand on la
maintient, et bascule après plusieurs appuis brefs.

### Le changement de couche

`TO(layer)` dans QMK et `&to` dans ZMK activent une couche et coupent toutes les autres, sauf celle
par défaut. Dans kanata, `layer-switch` change la couche de base jusqu’au prochain changement.
C’est utile pour passer d’un mode à l’autre, par exemple vers une couche de jeu sans touches
tap-hold.

### La couche rémanente

Une [touche rémanente](term:one-shot-key) ne reste active que pour l’appui suivant. D’après QMK, ces
touches « restent actives jusqu’à ce que la touche suivante soit pressée, puis sont
relâchées »{en: remain active until the next key is pressed, and then are released}. Avec une
couche, c’est `OSL(layer)` qui s’en charge. La couche rémanente de ZMK, `&sl`, fait de même, et se
coupe par défaut au bout de 1 000 ms si rien n’est pressé. Kanata a une action `one-shot`. Avec une couche
rémanente, il n’y a plus de touche à maintenir, ce que certaines personnes trouvent plus facile
pour les mains.

### Deux touches pour une troisième couche

La fonction Tri Layer de QMK active une troisième couche, dite
« d’ajustement »{en: adjust}, quand les touches des couches inférieure et supérieure sont
maintenues ensemble. ZMK propose des couches conditionnelles dans le même but. On atteint ainsi des
fonctions rares sans leur réserver une touche.

## Quelles sont les couches les plus utiles ?

### La couche de navigation

Une [couche de navigation](term:navigation-layer) place les flèches, Début, Fin, Page précédente et
Page suivante sous les doigts de la rangée de repos. Une main maintient la touche de couche pendant
que l’autre déplace le curseur, sans aller chercher les flèches ni la souris. Beaucoup de gens
mettent les flèches là où les utilisateurs de Vim les connaissent (H J K L), ou en T inversé sous
la main droite. La même couche accueille souvent la sélection, les sauts de mot en mot et des
raccourcis comme annuler, couper, copier et coller.

### La couche de symboles

Une [couche de symboles](term:symbol-layer) regroupe les crochets, les opérateurs et la ponctuation
difficiles à atteindre sur la couche de base : `{ } [ ] ( ) < > = + - * / \ | &`. Elle sert surtout
en programmation. Une règle répandue consiste à garder les paires ensemble, par exemple `(` à côté
de `)`, pour que les doigts les apprennent comme un seul geste.

### La couche numérique

Une [couche numérique](term:number-layer) ramène les chiffres sur la rangée de repos, souvent sous
une seule main et dans la forme d’un clavier de téléphone ou de calculatrice. Elle évite de tendre
les doigts jusqu’à la rangée des chiffres, et rend utilisable un clavier qui n’en a pas.

### La couche des fonctions et du multimédia

Les touches F1 à F12, le volume, la luminosité et les commandes multimédias ont rarement besoin de
leur propre place. Une couche atteinte par une bascule ou par une combinaison de deux touches leur
convient bien.

## Pourquoi les petits claviers ont-ils besoin de couches ?

Un [clavier compact](term:compact-keyboard) se passe de la rangée des chiffres, des flèches ou de la
rangée des fonctions pour garder toutes les touches près des mains. Un
[clavier en deux parties](term:split-keyboard) avec des [touches de pouce](term:thumb-cluster) peut
n’avoir que quelques dizaines de touches. Celles qui manquent passent alors sur des couches. Si
elles sont bien conçues, les doigts quittent à peine la rangée de repos, mais il faut apprendre où
tout est passé. L’article sur les
[claviers orthogonaux et en deux parties](article:what-are-ortholinear-and-split-keyboards) en dit
plus.

## Où les couches peuvent-elles se trouver ?

### Dans le micrologiciel du clavier

Un [micrologiciel de clavier](term:keyboard-firmware) comme [QMK](term:qmk) ou [ZMK](term:zmk)
s’exécute dans le clavier. L’ordinateur reçoit directement les touches finales, et les couches
fonctionnent donc sur tous les systèmes, sans aucun logiciel. Les touches `LT` et `LM` de QMK
n’atteignent que les couches 0 à 15, à cause de la façon dont ses codes de touches sont enregistrés.
Il faut bien sûr un clavier qui utilise l’un de ces micrologiciels.

### Dans la disposition du système

Un fichier de disposition peut définir des niveaux : Maj, AltGr ou Option, et leurs combinaisons.
C’est le cas d’un [fichier KLC](term:klc-file) sur Windows, d’un
[fichier .keylayout](term:keylayout-file) sur macOS ou d’un fichier de symboles XKB sur Linux. Ces
niveaux marchent partout sur l’ordinateur, sans programme de plus. Mais une disposition ne peut
produire que des caractères et des [touches mortes](term:dead-key), jamais une flèche, un raccourci
ou un clic. L’article
[Comment créer sa propre disposition de clavier ?](article:how-to-make-a-custom-keyboard-layout)
donne plus de détails.

### Dans un logiciel sur l’ordinateur

Un outil de remappage lit chaque touche et la réécrit, ce qui lui permet d’ajouter de vraies couches
à n’importe quel clavier. [Kanata](term:kanata) fonctionne sur Windows, macOS et Linux,
[Karabiner-Elements](term:karabiner-elements) sur macOS, et des scripts
[AutoHotkey](term:autohotkey) peuvent faire de même sur Windows. En contrepartie, la couche n’existe
que sur les ordinateurs où tourne le logiciel.

### Que propose Ergoptia ?

[Ergoptia](page:ergoptia), l’application gratuite qui accompagne la disposition Ergopti, contient une
couche de navigation sur Windows, macOS et Linux {{data:platforms.ergoptia.linux.badge}}. Par défaut,
on l’active en maintenant la touche Alt de gauche (Commande de gauche sur macOS), et un appui bref
sur la même touche donne Retour arrière. Sur les touches physiques qui portent S et D en QWERTY, la
couche donne les flèches haut et bas, et sur K et L, gauche et droite. Les touches J et ; déplacent
le curseur d’un mot en arrière ou en avant. La rangée du haut sélectionne par caractère, par mot et par ligne, tandis que
celle du bas modifie des lignes entières et place les fenêtres. Sur Windows et Linux, la rangée des
chiffres fixe le nombre de répétitions de l’action suivante ; sur macOS, elle donne F1 à F12.

Cette couche est faite de données, et non de code : Ergoptia fournit un modèle recommandé, dont
chaque touche peut être changée. Chaque système la construit à sa manière. Sur Windows, l’application
enregistre les touches de la couche avec AutoHotkey ; sur macOS, elle écrit une règle
Karabiner-Elements ; sur Linux {{data:platforms.ergoptia.linux.badge}}, son propre moteur tap-hold
s’en charge. Ergoptia peut aussi apporter la couche de symboles AltGr d’Ergopti à d’autres
dispositions, comme l’AZERTY. La [page des fonctionnalités d’Ergoptia](page:ergoptia-features) montre
la couche sur chaque système.

## Comment concevoir sa propre couche ?

1. **Commencer par une seule couche.** La navigation est en général celle qui devient rentable le
   plus vite. Les symboles et les chiffres peuvent venir plus tard.
2. **Choisir une touche de couche fiable.** Une touche de pouce est idéale. Mieux vaut une touche
   momentanée, ou un layer-tap sur une touche que l’on enchaîne rarement avec d’autres, pour que la
   couche ne reste jamais active par erreur.
3. **Mettre les touches les plus utilisées sur la rangée de repos.** Les flèches et les symboles les
   plus fréquents méritent les doigts les plus forts, et les rangées du haut et du bas conviennent à
   ce qui sert rarement.
4. **Utiliser l’autre main.** Avec la touche de couche d’un côté et les touches de la couche de
   l’autre, une main maintient pendant que l’autre bouge.
5. **Garder des formes simples.** Des flèches en ligne ou en T inversé, des chiffres disposés comme
   sur un pavé, des crochets côte à côte par paires : une forme se retient mieux qu’une liste.
6. **Laisser des touches transparentes.** Les touches dont la couche n’a pas besoin peuvent renvoyer
   à la couche de base. Maj et Ctrl continuent ainsi de fonctionner quand elle est active.
7. **Imprimer ou afficher un plan.** Tant que les doigts ne la connaissent pas, mieux vaut garder une
   image de la couche à portée de vue et ne changer qu’une touche à la fois.

## Que faut-il retenir ?

- Une couche donne un second rôle aux mêmes touches ; la couche de base est la disposition normale.
- Maj et AltGr sont de petites couches faites de caractères. Une couche complète peut aussi envoyer
  des flèches, des raccourcis et des clics.
- On accède à une couche en maintenant une touche (momentanée ou layer-tap), en la faisant basculer,
  en passant sur elle, ou pour une seule touche (rémanente).
- La navigation, les symboles et les chiffres sont les couches les plus courantes, et elles rendent
  pratiques les petits claviers.
- Les couches se trouvent dans un micrologiciel (QMK, ZMK), dans la disposition du système
  (uniquement des caractères) ou dans un logiciel (kanata, Karabiner-Elements, AutoHotkey,
  [Ergoptia](page:ergoptia)).
