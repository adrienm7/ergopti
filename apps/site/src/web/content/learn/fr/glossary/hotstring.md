---
type: term
slug: hotstring
locale: fr
translates: '96dc2ac580a5'
title: Hotstring
term: Hotstring
aliases:
  [
    abréviation automatique,
    remplacement de texte,
    règle de remplacement,
    text replacement,
    auto-replace
  ]
summary: Un hotstring est une courte suite de caractères qu’un programme remplace par un texte plus long ou par une action dès qu’elle est tapée.
description: Ce qu’est un hotstring, comment il se déclenche et ce qui le distingue de l’autocorrection et des extraits.
---

Un hotstring surveille la frappe. Quand les derniers caractères forment son
[abréviation](term:abbreviation), il les efface et tape le texte développé à la
place. Taper `rdv` puis une espace fait ainsi apparaître « rendez-vous ».

Le nom vient d’[AutoHotkey](term:autohotkey), où `::rdv::rendez-vous` suffit
pour en définir un. Sa documentation passe en revue les principaux choix que
fait tout moteur de hotstrings :

- **Quand se déclenche-t-il ?** Par défaut, après un caractère de fin comme
  Espace, `.` ou Entrée. Avec l’option `*`, il se déclenche dès que le dernier
  caractère est tapé.
- **Agit-il à l’intérieur d’un mot ?** Par défaut, seulement au début d’un mot.
  Avec `?`, il se déclenche aussi à l’intérieur, et c’est ainsi qu’une
  abréviation `al` pourrait transformer à tort le mot anglais
  <span lang="en">practical</span> en `practicairline`.
- **Donne-t-il un texte ou une action ?** Un hotstring peut écrire un texte ou
  lancer n’importe quelle action, comme insérer la date du jour.

D’autres outils disent <span lang="en">match</span> (Espanso) ou « remplacement
de texte » (macOS). Appliqués aux fautes de frappe, les hotstrings deviennent de
l’[autocorrection](term:autocorrection) ; avec des textes plus longs et des
champs à remplir, ils deviennent des [extraits](term:snippet).

[Ergoptia](page:ergoptia-hotstrings) a son propre moteur de hotstrings sur
Windows, macOS et Linux {{data:platforms.ergoptia.linux.badge}}, livré avec
{{data:hotstrings.ergoptia.count}} abréviations et corrections. Beaucoup se
terminent par un [caractère déclencheur](term:trigger-character), ★ par défaut
avec Ergopti : `mrc★` donne « merci ». Les hotstrings personnels peuvent insérer
le presse-papiers, la date ou une suite de touches.

::demo{name="hotstring-demo"}
