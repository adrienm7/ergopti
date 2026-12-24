---
type: term
slug: caps-word
locale: fr
translates: 'd89887ef3717'
title: Caps Word
term: Caps Word
aliases: [CapsWord, caps-word, majuscules pour un mot, CW_TOGG]
summary: Caps Word est un mode qui écrit le mot suivant en majuscules et se coupe tout seul à la fin du mot, alors que Verr. Maj reste actif.
description: Ce qu’est Caps Word, ce qui y met fin et comment QMK, ZMK, kanata et Ergoptia le mettent en œuvre.
---

On oublie facilement de couper Verr. Maj. Caps Word règle ce problème : une fois
activé, il laisse taper un mot comme `NASA` ou `MAX_SIZE`, puis se coupe de
lui-même à la fin du mot.

Dans QMK, Caps Word met les lettres en majuscules et transforme `-` en `_`, ce
qui aide à écrire des noms de constantes dans du code. Il s’arrête à une espace,
ou à toute touche autre que les lettres, les chiffres, `-`, `_`, Suppr et Retour
arrière, ainsi qu’après cinq secondes d’inactivité. Il s’active avec sa propre
touche, ou en pressant les deux touches Maj ensemble. Celui de ZMK se comporte
de la même façon. Il applique Maj aux lettres de A à Z et se coupe dès qu’une
touche absente de sa liste autorisée est pressée. [Kanata](term:kanata) a lui
aussi une action `caps-word`.

QMK signale une limite bonne à connaître : un micrologiciel voit des codes de
touches et non des caractères. Il peut donc mettre en majuscule les mauvaises
touches quand la disposition du système n’est pas américaine. Un logiciel qui
lit le texte tapé n’a pas ce problème.

[Ergoptia](page:ergoptia-features) propose CapsWord sur Windows, macOS et Linux
{{data:platforms.ergoptia.linux.badge}}. C’est une action à placer sur une
touche ou sur un tap-hold, où un appui bref et un appui long font deux choses.
Elle prend fin à un séparateur de mots du catalogue de hotstrings, après un
temps d’inactivité, ou à un clic de souris ou de pavé tactile. Chacun de ces cas
se règle.

::demo{name="caps-word-demo"}
