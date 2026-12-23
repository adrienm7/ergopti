---
type: term
slug: trigger-character
locale: fr
translates: 'cf530898c796'
title: Caractère déclencheur
term: Caractère déclencheur
aliases:
  [caractère de fin, touche de déclenchement, trigger character, ending character, terminator]
summary: Un caractère déclencheur est le caractère qui indique à un logiciel d’abréviations que l’abréviation est terminée et peut être développée. Ce peut être une espace, un signe de ponctuation ou une touche dédiée comme ★.
description: Ce qu’est un caractère déclencheur, ce qui sépare un caractère de fin d’une touche dédiée, et comment ils évitent les déclenchements par erreur.
---

Un logiciel d’abréviations doit savoir quand une [abréviation](term:abbreviation) est
terminée. Si `cad` devenait tout de suite « c’est-à-dire », on ne pourrait jamais écrire
« cadeau ». Le caractère déclencheur règle ce problème.

Il existe trois solutions courantes :

- **Un caractère de fin.** L’abréviation n’est développée que si un séparateur de mots la
  suit. Ceux d’AutoHotkey sont par défaut `-()[]{}':;"/\,.?!`, Entrée, Espace et Tab. Le
  séparateur est tapé après le texte développé.
- **Un préfixe.** Les exemples de la documentation d’Espanso commencent par un deux-points,
  comme `:now`, une forme qu’un mot normal ne prend jamais.
- **Une touche dédiée.** L’abréviation se termine par un caractère qui n’apparaît jamais
  dans un texte normal. Il ne prête pas à confusion et n’est pas écrit lui-même.

[Ergoptia](page:ergoptia-hotstrings) a choisi la troisième solution pour ses abréviations,
avec la touche ★. Son caractère se règle : par défaut, c’est ★ avec Ergopti, « ù » en
AZERTY et « ; » en QWERTY. `pex★` donne ainsi « par exemple ». D’après le site, elle se
déclenche « sans aucune ambiguïté »{fr: without any ambiguity}, sans risque de conflit avec
la frappe normale. Ses autocorrections, en revanche, attendent un caractère de fin
ordinaire.

Certains hotstrings n’ont besoin d’aucun déclencheur et partent dès que le dernier
caractère est tapé (c’est l’option `*` d’AutoHotkey).

::demo{name="hotstring-demo"}
