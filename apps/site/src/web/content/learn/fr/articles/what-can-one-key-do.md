---
type: article
slug: what-can-one-key-do
locale: fr
translates: none
title: Que peut faire une seule touche du clavier ?
summary: 'Presque tout ce qui se fait à la souris : ranger une fenêtre, cliquer, défiler, faire lire un texte à voix haute, couper le Wi-Fi ou mettre l’ordinateur en veille. Le système a déjà des raccourcis pour une partie. Pour le reste, un outil comme Ergoptia attribue une action à une touche, à un raccourci ou à un geste.'
description: 'Fenêtres, souris, son, Wi-Fi, veille : ce qu’une touche peut déclencher sous Windows, macOS et Linux, ce que chaque système refuse, et par où commencer.'
category: input
sources:
  - title: Les actions d’Ergoptia (catalogue)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/features/actions/catalog/common/actions.toml
    publisher: Dépôt d’Ergopti
    accessed: 2026-12-24
  - title: Raccourcis clavier dans Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Support Microsoft
    accessed: 2026-12-24
  - title: Mac window tiling icons and keyboard shortcuts
    url: https://support.apple.com/guide/mac-help/mchl9674d0b0/mac
    publisher: Assistance Apple
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - navigation-layer
  - modifier-key
related:
  - article:move-windows-with-the-keyboard
  - article:use-the-mouse-from-the-keyboard
  - article:different-keys-for-each-keyboard
  - article:what-are-keyboard-layers
  - article:caps-lock-or-shift
  - article:what-are-home-row-mods
keywords:
  - raccourci clavier personnalisé
  - attribuer une action à une touche
  - raccourci clavier couper le wifi
  - défiler avec le clavier
pages:
  - ergoptia
  - ergoptia-features
---

Un clavier a une centaine de touches, et certaines n’ont pas servi depuis des années. Chacune pourrait remplacer un geste de
souris répété plusieurs fois par jour.

## L’ordinateur n’a-t-il pas déjà ses raccourcis ?

Il en a beaucoup, et mieux vaut commencer par eux : rien à installer, et ils marchent sur tous les ordinateurs du même système. Mais il
reste des trous. Sous Windows, la touche Windows, Maj et une flèche envoient
une fenêtre sur l’écran d’à côté : la liste d’Apple n’a rien de tel. Sur Mac, Fn + Contrôle + C centre une fenêtre, sans
équivalent dans la liste de Microsoft. Pour le Wi-Fi, nous n’avons trouvé de touche ni chez l’un, ni chez l’autre.

Un logiciel comble ces trous en attribuant une **action** à la touche voulue.
[Ergoptia](page:ergoptia) est le nôtre. Elle connaît
{{data:counts.actions_per_os.windows}} actions sur Windows,
{{data:counts.actions_per_os.macos}} sur macOS et {{data:counts.actions_per_os.linux}}
sur Linux {{data:platforms.ergoptia.linux.badge}}.

## Que peut-on mettre sur une touche ?

- **Les fenêtres.** En ranger une sur une moitié ou un quart de l’écran, la centrer, la réduire, l’envoyer sur l’écran de gauche ou de
  droite, la garder devant les autres.
- **La souris.** Le clic gauche, droit, du milieu ou double, et le défilement dans les quatre directions.
- **Le texte sélectionné.** Le faire lire à voix haute, changer sa casse, l’entourer de guillemets.
- **L’ordinateur.** Couper le Wi-Fi ou le Bluetooth, afficher les fichiers cachés, ouvrir le gestionnaire des tâches, passer en veille,
  redémarrer.
- **Le son et les captures.** Régler le volume, passer au morceau suivant, couper le micro, capturer une zone de l’écran.
- **Le reste.** Ouvrir une application ou un dossier, écrire un texte, lancer une commande.

Fermer la session, redémarrer et éteindre demandent d’abord une confirmation. Un doigt maladroit ne fait donc pas perdre un travail en cours.

## Tout marche-t-il partout ?

Non, et la raison vient le plus souvent du système lui-même.

| Action                                | Windows | macOS | Linux                        |
| ------------------------------------- | ------- | ----- | ---------------------------- |
| Ranger, centrer, déplacer une fenêtre | oui     | oui   | surtout dans une session X11 |
| Cliquer et défiler                    | oui     | oui   | dans une session X11         |
| Lire la sélection à voix haute        | oui     | oui   | oui                          |
| Couper ou remettre le Wi-Fi           | oui     | oui   | oui                          |
| Couper ou remettre le Bluetooth       | oui     | non   | oui                          |
| Garder une fenêtre au premier plan    | oui     | non   | dans une session X11         |
| Ne pas déranger                       | non     | non   | oui                          |

macOS ne laisse aucune application changer le Bluetooth, et seul le logiciel d’une fenêtre peut la garder devant les autres. Windows et
macOS se réservent aussi le mode « Ne pas déranger ». Sous Linux, certaines actions demandent un petit outil de plus, et le menu dit lequel.

## Où trouver des touches libres ?

- **Dans un appui long.** Le [tap-hold](term:tap-hold) donne un second rôle à une touche déjà utile : Tab sur un appui bref, autre chose sur
  un appui long.
- **Sur une couche.** Tant qu’une touche est maintenue, [toutes les autres changent](article:what-are-keyboard-layers). C’est la meilleure place
  pour les flèches et le défilement.
- **Dans un raccourci** qu’aucun logiciel n’utilise, ou dans un geste du pavé tactile.
- **Sur [un autre clavier](article:different-keys-for-each-keyboard)**, avec macOS et Linux.

## Par quoi commencer ?

Une journée d’observation suffit : il s’agit de noter chaque fois que la main quitte le clavier pour la même raison. Les deux ou trois premières raisons
donnent la réponse. Pour beaucoup, ce sera changer de fenêtre, faire défiler une page ou couper le micro.

Ensuite, une touche de plus par semaine est un bon rythme. Un raccourci qu’il faut chercher est plus lent que la souris, et dix d’un coup s’oublient tous.
