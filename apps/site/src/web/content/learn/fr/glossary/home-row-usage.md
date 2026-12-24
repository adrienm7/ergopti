---
type: term
slug: home-row-usage
locale: fr
translates: '1a4db6317deb'
title: Usage de la rangée de repos
term: Usage de la rangée de repos
aliases: [taux d’utilisation de la rangée de repos, usage des rangées, home row usage, row usage]
summary: L’usage de la rangée de repos est la part des frappes qui tombent sur cette rangée, celle où reposent les doigts.
description: Ce que mesure l’usage de la rangée de repos, pourquoi il compte et comment Ergopti le calcule parmi ses mesures par rangée.
---

Les touches de la [rangée de repos](term:home-row) sont sous les doigts et sont
donc celles qui demandent le moins de déplacements. En QWERTY, cette rangée
porte A S D F G H J K L et le point-virgule ; en AZERTY, Q S D F G H J K L M.
Carpalx cite « un usage accru de la rangée de repos »{en: increased use of home
row} parmi les qualités largement admises d’une bonne disposition. Il y ajoute
« un usage limité de la rangée du bas »{en: limited use of bottom row}.

Un usage élevé ne fait pourtant pas tout. Un
[bigramme de même doigt](term:same-finger-bigram), ce sont deux touches de suite
avec le même doigt. Or, d’après le Keyboard Layouts Doc, les dispositions qui en
ont le moins ont aussi tendance à moins utiliser la rangée de repos. Le document
note également qu’une touche de repos demande quand même un mouvement si le
doigt était ailleurs.

Dans l’analyseur d’Ergopti, `home_row` est la part des appuis sur la rangée de
repos, hors pouces et modificateurs. Plus elle est élevée, mieux c’est. Les
mesures `top_row`, `bottom_row` et `number_row` donnent les autres rangées, à
titre d’information. Les rangées sont logiques : sur un clavier à colonnes
décalées, la rangée d’une touche est son rang dans sa colonne.

::demo{name="row-usage-chart"}
