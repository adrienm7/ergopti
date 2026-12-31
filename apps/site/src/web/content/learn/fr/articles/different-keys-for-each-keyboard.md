---
type: article
slug: different-keys-for-each-keyboard
locale: fr
translates: none
title: Donner ses propres touches à un seul clavier
summary: 'Sur Mac et sous Linux, certains outils reconnaissent chaque clavier : un vieux pavé numérique peut lancer des raccourcis pendant que le clavier principal reste intact. Sous Windows, il faut un pilote particulier, ou un clavier qui garde ses touches en mémoire. Les autres outils changent tous les claviers à la fois.'
description: 'Changer les touches d’un seul clavier, ou transformer un deuxième clavier en pavé de raccourcis : les outils qui le peuvent sous Windows, macOS et Linux.'
category: input
sources:
  - title: device_if, device_unless
    url: https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/conditions/device/
    publisher: Karabiner-Elements
    accessed: 2026-12-24
  - title: Manuel de keyd
    url: https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc
    publisher: keyd
    accessed: 2026-12-24
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-24
  - title: About Raw Input
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-raw-input
    publisher: Microsoft Learn
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - karabiner-elements
  - kanata
  - keyboard-firmware
  - qmk
related:
  - article:how-to-import-key-remaps
  - article:what-are-keyboard-layers
  - article:what-are-home-row-mods
keywords:
  - deuxième clavier raccourcis
  - clavier macro
  - remapper un seul clavier
  - deux claviers sur un ordinateur
pages:
  - ergoptia
  - ergoptia-features
---

Un ordinateur portable a déjà son clavier, et un second vient se brancher à côté. L’un des deux mérite peut-être d’autres
réglages. Ou bien un vieux pavé numérique dort dans un tiroir, alors que chacune de ses touches pourrait ouvrir un logiciel.
Dans les deux cas, l’ordinateur doit savoir **de quel clavier** vient la touche.

## Pourquoi un réglage change-t-il tous les claviers ?

Parce que, le plus souvent, l’information est déjà perdue. Quand un logiciel reçoit une lettre, le système a réuni tous les
claviers en un seul. Un outil doit donc intervenir plus tôt pour connaître l’origine de la touche, et tous n’en sont pas
capables.

## Quels outils distinguent les claviers ?

| Outil                                         | Système      | Façon de désigner le clavier                                        |
| --------------------------------------------- | ------------ | ------------------------------------------------------------------- |
| [Karabiner-Elements](term:karabiner-elements) | macOS        | par les numéros du fabricant et du modèle, ou comme clavier intégré |
| keyd                                          | Linux        | par un identifiant, avec un fichier de réglages par clavier         |
| [kanata](term:kanata)                         | Linux, macOS | par son nom                                                         |
| kanata, avec le pilote Interception           | Windows      | par son identifiant matériel                                        |

## Pourquoi est-ce plus difficile sous Windows ?

Windows peut dire à un logiciel quel clavier a servi, mais seulement à titre d’information : la touche, elle, est déjà partie
vers sa destination. Pour la remplacer, il faut agir plus bas, dans un pilote. C’est ce que fait la version de kanata
qui s’appuie sur Interception. Un pilote engage plus qu’un simple logiciel : au travail, mieux vaut demander avant
d’en installer un.

## Et si le clavier se souvient de ses touches ?

C’est la solution la plus simple quand le clavier le permet. Avec [QMK](term:qmk) ou un autre
[micrologiciel](term:keyboard-firmware), les touches sont enregistrées dans le clavier lui-même. Il se comporte de la même
façon sur tous les ordinateurs, et les autres claviers ne changent pas. De petits pavés de touches sont vendus pour cet usage.

## Que fait Ergoptia ?

Sur macOS et sous Linux, [Ergoptia](page:ergoptia-features) a une fenêtre pour cela. On y choisit un clavier branché, puis une
touche, sur un dessin ou en appuyant dessus. Cette touche reçoit alors une action : ouvrir une application, écrire un
texte, prendre une capture d’écran. Un raccourci comme Ctrl+Maj+A peut aussi être réservé à ce clavier.

Trois limites sont à connaître :

- **Pas sous Windows**, pour la raison donnée plus haut.
- **Deux claviers du même modèle partagent leurs réglages.** Ils sont reconnus par leur modèle, et non un par un.
- **Avec Ctrl ou Alt maintenu, une touche modifiée redevient elle-même.** Les raccourcis habituels marchent donc
  toujours.

## Que mettre sur un deuxième clavier ?

1. **Commencer par cinq touches au plus** : personne n’en retient vingt d’un coup.
2. **Choisir ce qui demande aujourd’hui plusieurs gestes**, comme couper le micro, ouvrir les trois mêmes fenêtres ou coller une
   adresse.
3. **Laisser les lettres tranquilles** si ce clavier sert encore à écrire.
4. **Étiqueter les touches.** Un bout de ruban adhésif suffit.
