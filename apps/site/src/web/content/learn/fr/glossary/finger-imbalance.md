---
type: term
slug: finger-imbalance
locale: fr
translates: '20e93f5684b8'
title: Déséquilibre des doigts
term: Déséquilibre des doigts
aliases: [équilibre des doigts, répartition entre les doigts, finger imbalance, finger balance]
summary: Le déséquilibre des doigts mesure l’écart entre la part des frappes que chaque doigt reçoit d’une disposition et une charge jugée idéale.
description: Ce que mesure le déséquilibre des doigts, comment on choisit la charge idéale et comment Ergopti et d’autres outils le calculent.
---

La [charge des doigts](term:finger-load) donne huit parts. Le déséquilibre les
résume en un seul nombre, en les comparant à une cible. Cette cible est un choix
et non un fait : presque tout le monde admet que l’index doit travailler plus
que l’auriculaire, mais pas dans quelles proportions exactes.

Les outils ne visent pas tous la même chose. La mesure <span lang="en">finger
balance</span> du Keyboard Layout Optimizer compare chaque doigt à une charge
voulue, plus faible pour les auriculaires que pour les index. L’outil genkey ne
regarde que les deux index : son <span lang="en">index balance</span> est
l’écart d’utilisation entre le gauche et le droit.

Dans l’analyseur d’Ergopti, `finger_imbalance` part de l’écart entre la part de
chaque doigt dans les appuis hors pouces et la charge idéale. La mesure est la
moitié de la somme de ces écarts sur les huit doigts. Grâce à cette division par
deux, la valeur se lit comme la part des appuis qu’il faudrait confier à un
autre doigt. La charge idéale se modifie dans Ergopti Lab, à une condition. Sur
chaque main, l’index doit avoir au moins autant que le majeur, le majeur au
moins autant que l’annulaire, et l’annulaire au moins autant que l’auriculaire.
Sur la carte de chaleur, le coût est porté par les touches des doigts qui
dépassent leur cible.

::demo{name="finger-load-heatmap"}
