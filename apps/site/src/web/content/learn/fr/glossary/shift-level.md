---
type: term
slug: shift-level
locale: fr
translates: '69b61daa5c0c'
title: Niveau d’une touche
term: Niveau d’une touche
aliases: [niveau, niveau de clavier, troisième niveau, shift level, key level]
summary: Un niveau est l’un des caractères que peut taper une même touche, choisi par les modificateurs maintenus, par exemple a sans modificateur et A avec Maj.
description: Ce que sont les niveaux d’une touche, comment XKB les numérote, et comment une disposition remplit les quatre premiers.
---

Une seule touche peut taper plusieurs caractères. La disposition les range dans une
liste ordonnée, et la place dans cette liste est le niveau. La documentation de
xkbcommon donne les quatre niveaux habituels d’une lettre latine :

| Niveau | Modificateurs | Exemple |
| ------ | ------------- | ------- |
| 1      | aucun         | `a`     |
| 2      | Maj           | `A`     |
| 3      | AltGr         | `æ`     |
| 4      | Maj + AltGr   | `Æ`     |

Le niveau n’est pas choisi de la même façon pour toutes les touches. D’après la même
documentation, Verr. Maj donne le niveau 2 aux lettres comme `a`, mais n’a pas d’effet
sur une touche de chiffre, alors que Maj en a un.

Linux a aussi des niveaux de cinq à huit, derrière un deuxième modificateur
(`ISO_Level5_Shift`), que peu de dispositions utilisent. Les fichiers de disposition
de Windows et de macOS enregistrent la même idée sous leurs propres noms.

Les niveaux sont une sorte de [couche](term:layer) que le système d’exploitation gère
tout seul. Comme ils fonctionnent sans aucun logiciel supplémentaire, une disposition
comme [Ergopti](term:ergopti) place ses symboles aux niveaux 3 et 4, avec la touche
[AltGr](term:altgr).

::demo{name="altgr-layer-demo"}
