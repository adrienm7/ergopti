---
type: article
slug: most-used-keys-on-a-keyboard
locale: fr
translates: none
title: Quelles touches du clavier servent le plus ?
summary: La barre d’espace arrive en tête, suivie de E, puis de S, A, N, T, I, R, L et U. Sur un clavier AZERTY, ces dix touches reçoivent plus des deux tiers des frappes d’un texte français. La touche é, sur la rangée des chiffres, sert davantage que le V.
description: Les touches les plus tapées en français sur un clavier AZERTY, comptées sur un million de phrases et dessinées, avec la place de Maj et du retour arrière.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson et Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Université Aalto
    accessed: 2026-12-23
  - title: 'Building Large Monolingual Dictionaries at the Leipzig Corpora Collection: From 100 to 200 Languages (Goldhahn, Eckart and Quasthoff, LREC 2012)'
    url: https://aclanthology.org/L12-1154/
    publisher: ACL Anthology
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related_terms:
  - character-frequency
  - corpus
  - home-row
related:
  - article:how-to-avoid-same-finger-bigrams
  - article:how-to-choose-a-keyboard-layout
  - article:corpora-decide-layouts
keywords:
  - touches les plus utilisées du clavier
  - lettre la plus utilisée en français
  - lettres les plus fréquentes clavier azerty
pages:
  - lab-compare
---

La barre d’espace est la touche la plus tapée : environ une frappe sur sept. Le E la suit, loin
devant les autres lettres. Ce classement compte toutes les frappes nécessaires pour écrire un million
de phrases de Wikipédia en français, réunies par l’université de Leipzig, sur un clavier AZERTY,
touche Maj comprise.

::figure{name="key-use" layout="azerty" corpus="fr_wikipedia_1m"}

## Quelle est la surprise du français ?

La touche é, rangée avec les chiffres. Elle reçoit {{data:key_use.azerty.fr_wikipedia_1m.Digit2}}
des frappes, soit presque autant que le M ({{data:key_use.azerty.fr_wikipedia_1m.Semicolon}}) et
deux fois plus que le V ({{data:key_use.azerty.fr_wikipedia_1m.KeyV}}). Le doigt doit pourtant
monter de deux rangées pour l’atteindre.

À l’inverse, la touche ù est toute proche, juste à côté du M, pour
{{data:key_use.azerty.fr_wikipedia_1m.Quote}} des frappes. En français, ù ne sert guère que dans le
mot « où ».

## Quelles lettres servent le moins ?

Le W ({{data:key_use.azerty.fr_wikipedia_1m.KeyZ}}), le Z
({{data:key_use.azerty.fr_wikipedia_1m.KeyW}}) et le K
({{data:key_use.azerty.fr_wikipedia_1m.KeyK}}). Le Z est pourtant
voisin du E, sur la rangée du haut. Le J et le Y les précèdent de peu.

## Où se place la touche de retour arrière ?

Très haut, mais un texte terminé n’en garde aucune trace : elle manque donc au tableau. Une étude de
2018 a enregistré les frappes réelles de 168 000 volontaires, qui recopiaient des phrases en anglais.
Le retour arrière et la touche Suppr. y représentent en moyenne 6,3 % des frappes, contre 3,4 % chez
les plus rapides et 9 % chez les plus lents.

Le texte et la façon de compter diffèrent : ces parts ne se rangent pas exactement dans le tableau.
Elles montrent tout de même que le retour arrière sert à peu près autant qu’une lettre très courante.
Entrée, les flèches et Ctrl manquent pour la même raison. Leur usage dépend du travail : une
messagerie, un tableur et un roman ne les sollicitent pas de la même façon.

## Les touches les plus tapées sont-elles bien placées ?

Pas sur l’AZERTY. Des neuf lettres du tableau, seuls le S et le L se trouvent sous un doigt au repos.
La [rangée de repos](term:home-row) entière ne reçoit que {{data:analysis.azerty.home_row.fr_wikipedia_1m}} des
frappes. Les dispositions conçues pour le français la chargent bien davantage :
{{data:analysis.ergol.home_row.fr_wikipedia_1m}} avec Ergo-L,
{{data:analysis.bepo.home_row.fr_wikipedia_1m}} avec le bépo et
{{data:analysis.ergopti.home_row.fr_wikipedia_1m}} avec Ergopti, sur le même texte.

Une rangée de repos bien remplie réduit les déplacements des doigts. Cela ne prouve pas que la frappe
soit plus rapide : la mesure dit où tombent les frappes, pas à quelle vitesse une personne écrit.

## Le classement change-t-il d’un texte à l’autre ?

Assez peu. Le E, le S et le A gardent les trois premières places parmi les lettres dans Wikipédia,
dans la presse et dans des phrases de tous les jours. Les suivantes échangent parfois leur rang.
La langue compte plus que le genre du texte : en anglais, le T passe deuxième et le H entre parmi les
dix premières touches.

## Comment les frappes ont-elles été comptées ?

Chaque caractère du texte est ramené aux touches qui l’écrivent. Une majuscule vaut deux frappes, Maj
puis la lettre ; un ê aussi, l’accent puis le e. Les caractères absents de l’AZERTY décrit ici sont laissés de côté, soit {{data:key_use.azerty.fr_wikipedia_1m.missing}} du texte : surtout les guillemets « », le É et le œ.

Le compte vaut pour un texte tapé une seule fois, sans correction, sans raccourci et sans jeu. Le
[Comparer](page:lab-compare) du Lab refait la mesure pour d’autres dispositions et d’autres textes.
