---
type: term
slug: narrow-no-break-space
locale: fr
translates: '92f26edbe9af'
title: Espace fine insécable
term: Espace fine insécable
aliases: [espace insécable étroite, espace insécable fine, U+202F, narrow no-break space, NNBSP]
summary: L’espace fine insécable, codée U+202F, est une espace étroite qui garde deux morceaux de texte sur la même ligne. Le français l’utilise devant certains signes de ponctuation et à l’intérieur des guillemets.
description: Ce qu’est l’espace fine insécable (U+202F), où la typographie française l’emploie, et ce qui la distingue de l’espace insécable ordinaire.
---

Unicode décrit U+202F comme une forme étroite de l’espace insécable, de la même
largeur qu’une espace fine. Sa grande sœur est U+00A0, l’espace insécable
ordinaire. Toutes deux empêchent le retour à la ligne et ne diffèrent que par leur
largeur.

En typographie française, une espace précède `;`, `!`, `?` et `:`, et une autre se
place à l’intérieur des [guillemets](term:guillemets) `« »`. Elle doit être
insécable, sans quoi un `?` pourrait se retrouver seul au début de la ligne
suivante. Le guide de typographie française de Debian demande, dans la plupart de
ces cas, une espace insécable fixe d’environ un quart de cadratin. Devant `;`, il
en veut une encore plus étroite.

Les usages varient. L’Office québécois de la langue française note que l’espace
fine n’est utilisée que parfois devant `?`, `!` et `;`, et recommande lui-même de
n’y mettre aucune espace.

Peu de claviers tapent directement U+202F. Des dispositions françaises comme le
[bépo](term:bepo) proposent cette « espace fine insécable », et
[Ergopti](page:ergopti) ajoute une espace insécable devant `;`, `:`, `?` et `!`
tapés avec Maj. Un logiciel d’abréviations peut aussi l’insérer.
