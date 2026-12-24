---
type: term
slug: combo
locale: fr
translates: '721c37da9cf8'
title: Combinaison de touches
term: Combinaison de touches
aliases: [combo, accord de touches, combinaison de touches simultanées, chord, key combo]
summary: Une combinaison de touches est un groupe de touches pressées au même moment que le clavier traite comme une seule nouvelle touche. J et K ensemble peuvent par exemple donner Échap.
description: Ce qu’est une combinaison de touches (combo), comment QMK, ZMK et kanata la définissent et ce qui la distingue d’un raccourci.
---

Dans un raccourci comme Ctrl+C, on maintient une touche avant d’en presser une
autre. Une combinaison est différente : deux touches ou plus sont pressées
ensemble, à quelques millisecondes près, et le clavier les remplace par autre
chose. La documentation de ZMK donne l’exemple de Q et W qui, pressées ensemble,
tapent Échap. Les mêmes touches pressées l’une après l’autre, plus lentement que
le délai de la combinaison, donnent leurs deux lettres comme d’habitude.

Les combinaisons ajoutent des touches sans ajouter de matériel, ce qui explique
leur succès sur les petits [claviers en deux parties](term:split-keyboard), qui
en ont peu. Elles servent souvent pour Échap, Tab, Entrée, les crochets et les
parenthèses, ou pour changer de [couche](term:layer).

Chaque outil a sa façon de les définir :

- **QMK** donne la liste des touches et le résultat (`COMBO_ENABLE`), avec un
  délai appelé <span lang="en">combo term</span>. La combinaison peut envoyer
  n’importe quel code de touche, et même un [mod-tap](term:mod-tap), qui est un
  modificateur quand on le maintient et une touche ordinaire sur un appui bref.
- **ZMK** donne la position des touches et un `timeout-ms`, et traite les
  combinaisons avant le reste de la configuration du clavier.
- **[Kanata](term:kanata)** les appelle des accords
  (<span lang="en">chords</span>).

En contrepartie, elles se déclenchent parfois par accident : deux lettres
voisines frappées presque ensemble, quand on tape vite, peuvent suffire. Mieux
vaut donc choisir des touches qui se suivent rarement dans la langue.
[Ergoptia](page:ergoptia-features) propose des combinaisons de deux touches de
modification ou de bord (comme Échap puis Tab), pressées dans un court délai,
auxquelles elle peut associer une action.
