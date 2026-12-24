---
type: term
slug: travel-distance
locale: fr
translates: 'efa1995fedee'
title: Distance parcourue
term: Distance parcourue
aliases: [distance des doigts, trajet des doigts, travel distance, finger travel]
summary: La distance parcourue est une estimation du chemin que font les doigts pour taper un texte avec une disposition donnée.
description: Ce que mesure la distance parcourue par les doigts dans l’analyse des dispositions, les modèles de calcul, et celui d’Ergopti.
---

La distance est l’une des plus anciennes mesures d’une disposition. Parmi les qualités
d’une bonne disposition, Carpalx cite « une distance limitée pour les
doigts »{en: limited finger travel distance}.

Le modèle le plus simple mesure chaque touche depuis la touche de repos du doigt. Le
Keyboard Layouts Doc y voit une simplification très excessive. Dans le mot
<span lang="en">refer</span> tapé en QWERTY, le deuxième E ne demande aucun mouvement,
puisque le majeur est déjà là. À l’inverse, F en demande un, bien qu’il soit sur la rangée
de repos. Un
modèle plus exact suit la position précédente de chaque doigt. L’outil genkey, lui, garde le
carré des distances au lieu d’en prendre la racine, et les longs trajets pèsent donc plus que
les courts. Les mouvements sur le côté y coûtent aussi plus cher.

Dans l’analyseur d’Ergopti, `distance` est la distance moyenne par caractère tapé, entre
la touche de repos du doigt et chaque touche pressée. Elle compte les modificateurs
maintenus et 19,05 mm par unité de touche, l’espacement habituel. Un modificateur large
est pressé à son extrémité la plus proche de la main. La part de chaque doigt peut avoir
un poids différent dans la note, pour qu’un mouvement de l’index coûte moins cher qu’un
mouvement de l’auriculaire. Les déplacements entre deux touches d’un même doigt sont
comptés à part, dans le [trajet d’un même doigt](term:same-finger-travel).
