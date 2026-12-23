---
type: term
slug: same-finger-travel
locale: fr
translates: '34de80fa9d60'
title: Trajet d’un même doigt
term: Trajet d’un même doigt
aliases: [distance des SFB, vitesse des doigts, same-finger travel, finger speed, fspeed]
summary: Le trajet d’un même doigt mesure le chemin que les doigts doivent faire entre deux touches qu’ils pressent à la suite. Chaque bigramme ou skipgramme de même doigt y est pondéré par sa distance.
description: 'Le trajet d’un même doigt pondère chaque bigramme de même doigt par sa distance et par le doigt utilisé : sens et calcul selon les outils.'
---

Un simple pourcentage de [bigrammes de même doigt](term:same-finger-bigram) (SFB)
met toutes les paires sur le même plan. En pratique, aller à la touche voisine est
plus facile que sauter par-dessus la rangée de repos. Le Keyboard Layouts Doc mesure
la distance entre les centres des touches avec le théorème de Pythagore. Sur un
clavier à rangées décalées, en QWERTY, `fg` fait 1 unité de touche (1U), et `my`, de
la rangée du bas à celle du haut, environ 2,66U.

Plusieurs outils résument ces distances en un seul nombre. La mesure « finger
speed » de genkey divise la distance par l’écart entre les deux touches et pondère
chaque doigt par sa dextérité. Celle d’Oxeylyzer, « fspeed », est une somme pondérée
des SFB et des skipgrammes qui tient compte de la distance et de la force des
doigts. Le Keyboard Layout Optimizer a une mesure « finger repeats ».

Dans Ergopti, `sfb_distance` additionne pour chaque SFB la distance entre les deux
touches, en millimètres, multipliée par un facteur propre au doigt, plus lourd pour
l’auriculaire et l’annulaire. Le total est donné pour 100 [bigrammes](term:bigram)
de touches. La moitié de la même somme, calculée sur les
[skipgrammes de même doigt](term:same-finger-skipgram), s’y ajoute. Cette mesure est
notée à côté de la part des SFB : un SFB long coûte donc plus cher qu’un SFB court.
