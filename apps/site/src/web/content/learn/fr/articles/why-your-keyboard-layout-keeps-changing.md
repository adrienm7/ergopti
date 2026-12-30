---
type: article
slug: why-your-keyboard-layout-keeps-changing
locale: fr
translates: none
title: Pourquoi le clavier passe-t-il tout seul en QWERTY ?
summary: Le plus souvent, deux dispositions sont installées et un raccourci a basculé de l’une à l’autre. Sous Windows, Windows + Espace fait revenir l’AZERTY ; retirer la disposition inutile évite que cela recommence. Sur Mac, le raccourci est Contrôle + Espace.
description: Le A écrit un Q et le M un point-virgule ? Comment retrouver l’AZERTY sous Windows, macOS et Linux, et empêcher le clavier de rechanger.
category: operating-systems
sources:
  - title: Gérer les paramètres de langue et de disposition du clavier/entrée dans Windows
    url: https://support.microsoft.com/fr-fr/windows/manage-the-language-and-keyboard-input-layout-settings-in-windows-12a10cb4-8626-9b77-0ccb-5013e0c7c7a2
    publisher: Support Microsoft
    accessed: 2026-12-23
  - title: Les raccourcis clavier dans Windows
    url: https://support.microsoft.com/fr-fr/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Support Microsoft
    accessed: 2026-12-23
  - title: Windows 11 keeps automatically adding a "ghost" keyboard layout based on my region
    url: https://learn.microsoft.com/en-us/answers/questions/5849198/windows-11-keeps-automatically-adding-a-ghost-keyb
    publisher: Microsoft Q&A
    accessed: 2026-12-23
  - title: Écrire dans une autre langue sur Mac
    url: https://support.apple.com/fr-fr/guide/mac-help/mchlp1406/mac
    publisher: Assistance Apple
    accessed: 2026-12-23
  - title: Utilisation d’agencements de clavier alternatifs
    url: https://help.gnome.org/users/gnome-help/stable/keyboard-layouts.html.fr
    publisher: Aide de GNOME
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related:
  - article:most-used-keys-on-a-keyboard
keywords:
  - clavier azerty devient qwerty
  - pourquoi mon clavier est passé en qwerty tout seul
  - remettre le clavier en azerty
pages:
  - ergopti-installation
---

Le clavier lui-même est rarement en cause. Il envoie les mêmes signaux qu’avant, mais l’ordinateur
les lit avec une autre disposition. Un raccourci tapé par mégarde suffit.

## Comment retrouver l’AZERTY tout de suite ?

- **Sous Windows :** garder la touche Windows enfoncée et appuyer sur la barre d’espace, jusqu’à ce
  que le français soit choisi.
- **Sur Mac :** Contrôle + barre d’espace revient à la dernière disposition utilisée.
- **Sous Linux avec GNOME :** Super + barre d’espace. Super est la touche au logo Windows.

Quand un mot de passe est refusé, mieux vaut vérifier la disposition avant de le retaper. Les lettres
sont masquées : une mauvaise disposition ressemble exactement à un mauvais mot de passe.

## Quelle disposition est active en ce moment ?

Il suffit de taper ces cinq touches d’un clavier AZERTY dans une note vide, puis de chercher la ligne
qui correspond.

| Disposition active   | Touche A                              | Touche Y                              | Touche M                                   | Touche é                                | Touche !                               |
| -------------------- | ------------------------------------- | ------------------------------------- | ------------------------------------------ | --------------------------------------- | -------------------------------------- |
| AZERTY français      | {{data:typed.azerty.KeyQ.base}}       | {{data:typed.azerty.KeyY.base}}       | {{data:typed.azerty.Semicolon.base}}       | {{data:typed.azerty.Digit2.base}}       | {{data:typed.azerty.Slash.base}}       |
| AZERTY belge         | {{data:typed.azerty_be.KeyQ.base}}    | {{data:typed.azerty_be.KeyY.base}}    | {{data:typed.azerty_be.Semicolon.base}}    | {{data:typed.azerty_be.Digit2.base}}    | {{data:typed.azerty_be.Slash.base}}    |
| QWERTY américain     | {{data:typed.qwerty.KeyQ.base}}       | {{data:typed.qwerty.KeyY.base}}       | {{data:typed.qwerty.Semicolon.base}}       | {{data:typed.qwerty.Digit2.base}}       | {{data:typed.qwerty.Slash.base}}       |
| QWERTZ suisse romand | {{data:typed.qwertz_ch_fr.KeyQ.base}} | {{data:typed.qwertz_ch_fr.KeyY.base}} | {{data:typed.qwertz_ch_fr.Semicolon.base}} | {{data:typed.qwertz_ch_fr.Digit2.base}} | {{data:typed.qwertz_ch_fr.Slash.base}} |
| QWERTZ allemand      | {{data:typed.qwertz.KeyQ.base}}       | {{data:typed.qwertz.KeyY.base}}       | {{data:typed.qwertz.Semicolon.base}}       | {{data:typed.qwertz.Digit2.base}}       | {{data:typed.qwertz.Slash.base}}       |

Voici ce que devient un clavier AZERTY quand l’ordinateur suit le QWERTY américain :

::figure{name="changes" printed="azerty" active="qwerty"}

Aucune ligne ne correspond et une seule touche se trompe ? La disposition n’est sans doute pas en
cause. Un logiciel qui déplace les touches, ou une touche abîmée, est une meilleure piste.

## Pourquoi Windows change-t-il de disposition ?

Trois causes expliquent la plupart des cas.

1. **Un raccourci.** Windows + Espace passe à la disposition suivante. Alt + Maj fait de même entre deux langues, et
   Ctrl + Maj entre deux dispositions d’une même langue. Ces touches se rencontrent souvent en sélectionnant
   du texte.
2. **Une langue venue avec son clavier.** Microsoft signale qu’un changement de langue d’affichage
   peut aussi changer la disposition, y compris sur l’écran de connexion.
3. **Une disposition que personne n’a ajoutée.** Sur le forum de Microsoft, plusieurs personnes voient
   revenir une disposition déjà retirée. Le fil consulté n’avait pas de réponse acceptée en
   décembre 2026.

## Comment empêcher Windows de recommencer ?

En ne gardant qu’une disposition : aucun raccourci n’a plus rien à changer.

1. Ouvrir **Paramètres > Heure & langue > Langue & région**.
2. Cliquer sur les trois points à côté du français, puis sur **Options linguistiques**.
3. Sous **Claviers**, cliquer sur les trois points à côté de la disposition inutile, puis sur
   **Supprimer**.
4. Recommencer pour chaque autre langue de la liste.

Un bouton **Supprimer** grisé signifie que cette langue n’a pas d’autre disposition.

Il arrive que le QWERTY apparaisse avec Windows + Espace sans figurer dans cette liste. Dans le fil du
forum, l’ajouter puis le retirer le faisait disparaître. Il est revenu plus tard chez certaines
personnes : c’est un soulagement plutôt qu’un remède.

## Comment régler le problème sur un Mac ?

Dans **Réglages Système > Clavier**, à la ligne **Entrée de texte**, le bouton **Modifier** ouvre la
liste des dispositions. Celle qui ne sert pas peut y être retirée. La même page règle la touche Globe
ou Fn : avec **Changer de source d’entrée**, un seul appui suffit à basculer.

## Et sous Linux ?

Avec GNOME, **Paramètres > Clavier** montre les sources de saisie ; il suffit de retirer celle de trop.
Les options de cette liste décident aussi si toutes les fenêtres partagent la même disposition. Quand
chaque fenêtre garde la sienne, le clavier semble changer alors que seule la fenêtre a changé.

## Que faire si deux dispositions sont vraiment utiles ?

Les garder toutes les deux, et surveiller l’indicateur. Windows affiche la disposition active près de
l’horloge ; le Mac l’affiche dans la barre des menus dès qu’il y en a deux. Un coup d’œil évite une
ligne entière de lettres fausses.

[Ergopti](page:ergopti-installation) suit la même règle : une fois installée, c’est une disposition de
plus dans la même liste.
