---
type: term
slug: pinky-load
locale: fr
translates: 'f8bd08b90177'
title: Charge des auriculaires
term: Charge des auriculaires
aliases: [charge des petits doigts, usage des auriculaires, pinky load, pinky usage]
summary: La charge des auriculaires est la part des frappes que font les deux petits doigts pour une disposition et un texte donnés.
description: Ce qu’est la charge des auriculaires, pourquoi les dispositions cherchent à la réduire, et comment Ergopti la mesure.
---

L’auriculaire est le doigt le plus court et, en général, le plus faible. C’est
pourtant lui qui a le plus de touches sur un clavier ordinaire. En QWERTY,
l’auriculaire gauche s’occupe de Q, de A, de Z et des touches autour. Le droit a P,
le point-virgule, la barre oblique et presque toute la ponctuation à leur droite,
sans oublier Entrée, Retour arrière et Maj.

Beaucoup d’outils cherchent donc à le ménager. Carpalx range l’usage limité des
doigts faibles parmi les qualités reconnues d’une bonne disposition. Dans
Oxeylyzer, la mesure « max finger use » écarte les colonnes bonnes sur le papier
mais trop lourdes pour un seul doigt, comme une colonne d’auriculaire surchargée.
L’analyseur d’Ergo-L veut lui aussi une répartition qui
épargne les auriculaires.

Cette charge ne compte que les appuis. La difficulté des mouvements se lit dans
d’autres mesures, comme les
[bigrammes auriculaire-annulaire](term:pinky-ring-bigram) et les
[bigrammes de même doigt](term:same-finger-bigram) de l’auriculaire.

Dans l’analyseur d’Ergopti, `pinky_load` est la part des deux auriculaires dans les
appuis, ceux des pouces mis à part. Une autre mesure, `outer_column`, compte les
appuis sur la colonne la plus à droite.

::demo{name="finger-load-heatmap"}
