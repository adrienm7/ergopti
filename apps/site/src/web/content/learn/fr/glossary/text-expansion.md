---
type: term
slug: text-expansion
locale: fr
translates: '2e4988f875ac'
title: Développement d’abréviations
term: Développement d’abréviations
aliases:
  [
    logiciel d’abréviations,
    remplacement de texte,
    expansion de texte,
    text expansion,
    text expander
  ]
summary: Le développement d’abréviations consiste à taper une courte abréviation qu’un logiciel remplace par un texte plus long, comme une adresse, une signature ou une phrase courante.
description: Ce qu’est le développement d’abréviations, comment il fonctionne, quels outils le proposent sur Windows, macOS et Linux, et ses limites.
---

Le développement d’abréviations économise des frappes sur tout ce que l’on écrit encore
et encore. Un logiciel d’abréviations tourne en arrière-plan et garde en mémoire les
derniers caractères tapés. Quand ils forment une [abréviation](term:abbreviation)
connue, il les efface et tape le texte développé.

La même idée porte bien des noms :

| Outil                         | Nom                    | Systèmes                                                                                                         |
| ----------------------------- | ---------------------- | ---------------------------------------------------------------------------------------------------------------- |
| Réglages de macOS et d’iOS    | Remplacements de texte | Appareils Apple                                                                                                  |
| [AutoHotkey](term:autohotkey) | hotstrings             | Windows                                                                                                          |
| Espanso                       | matches                | Windows, macOS, Linux                                                                                            |
| Micrologiciel QMK             | autocorrect            | dans le clavier                                                                                                  |
| Ergoptia                      | hotstrings             | Windows, macOS, Linux {{data:platforms.ergoptia.linux.badge}}, Android {{data:platforms.ergoptia.android.badge}} |

Le texte développé peut être statique, donc figé, ou dynamique. Les variables d’Espanso
et les actions d’AutoHotkey peuvent insérer la date du jour ou lancer une commande. Les
modèles d’Ergoptia peuvent insérer le presse-papiers, la date ou une suite de touches.

Mieux vaut en connaître les limites. Un logiciel écrit le texte en simulant des touches
ou en le collant, et chaque abréviation est une chose de plus à apprendre. Un
[hotstring](term:hotstring) identique à un vrai mot se déclenche par accident : c’est la
raison d’être des [caractères déclencheurs](term:trigger-character).

L’article [sur le remplacement de texte](article:what-is-a-hotstring) en dit plus, et la
page des [abréviations d’Ergoptia](page:ergoptia-hotstrings) en montre une réalisation.

::demo{name="hotstring-demo"}
