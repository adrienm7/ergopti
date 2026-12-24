---
type: term
slug: kanata
locale: fr
translates: '6efbdf2f6765'
title: Kanata
term: Kanata
aliases: [outil de remappage kanata, kanata keyboard remapper]
summary: Kanata est un programme gratuit pour Windows, macOS et Linux. Il remappe par logiciel un clavier ordinaire et lui ajoute des couches, des touches tap-hold et d’autres fonctions dignes d’un micrologiciel.
description: Ce que fait kanata, sur quels systèmes il tourne et ce qui le distingue d’un micrologiciel de clavier comme QMK.
---

Kanata tourne sur l’ordinateur, entre le clavier et le reste du système. Il lit
chaque appui, applique la configuration et envoie de nouveaux événements de
touche. Son README annonce « plusieurs couches de fonctions pour les
touches »{en: multiple layers of key functionality}. S’y ajoutent des
comportements avancés comme les macros, l’écriture de caractères Unicode ou les
touches [tap-hold](term:tap-hold), où un appui bref et un appui long font deux
choses. On retrouve ainsi beaucoup des fonctions des micrologiciels
[QMK](term:qmk) et [ZMK](term:zmk) sur un portable, ou sur tout clavier que l’on
ne peut pas reprogrammer.

Il est écrit en Rust, et sa configuration est un fichier texte lisible (les
exemples portent l’extension `.kbd`). Le README indique qu’il s’inspire de
kmonad, un outil semblable écrit en Haskell.

La mise en place change d’un système à l’autre. Sur Linux, kanata a besoin de la
permission d’ouvrir les fichiers des périphériques d’entrée, sous `/dev`. Sur
macOS, il faut d’abord installer le pilote de Karabiner. Sur Windows, une
version facultative fonctionne avec le pilote Interception.

Kanata change ce qu’envoient les touches, mais ne remplace pas la
[disposition de clavier](term:keyboard-layout). Les deux se combinent, par
exemple avec des [modificateurs sur la rangée de repos](term:home-row-mods) dans
kanata et une disposition installée dans le système. Parmi les autres logiciels
figurent [AutoHotkey](term:autohotkey) sur Windows et
[Karabiner-Elements](term:karabiner-elements) sur macOS. L’application
[Ergoptia](page:ergoptia) fait un travail semblable avec ses propres pilotes.

Elle sait aussi lire une configuration de kanata, comme l’explique l’article [sur la
reprise des remappages](article:how-to-import-key-remaps).
