---
type: term
slug: travel-distance
locale: en
title: 'Travel distance'
term: 'Travel distance'
aliases: ['finger travel', 'distance', 'finger distance']
category: metrics
summary: 'Travel distance is an estimate of how far the fingers move to type a text with a given layout.'
description: 'What travel distance measures in layout analysis, the models behind it, and how Ergopti computes it.'
related_terms: [same-finger-travel, home-row-usage, effort-model, finger-load]
sources:
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Distance is one of the oldest layout metrics. Carpalx lists "limited finger
travel distance" among the properties of a good layout.

The simplest model measures each key from the finger's home key. The Keyboard
Layouts Doc calls this a great oversimplification: in QWERTY "refer", the
second E needs no move because the middle finger is already there, while F, on
the home row, needs one. A more exact model tracks where each finger was
before. genkey squares its distances instead of taking the root, and makes
sideways moves cost more, so long moves count more than short ones.

In Ergopti's analyzer, `distance` is the mean distance per typed character from
each pressed key's finger home key to that key, with held modifiers included
and 19.05 mm per key unit (the usual key spacing). A wide modifier is pressed
at its end nearest the hand. Each finger's part can be weighted differently in
the score, so a move costs less with the index than with the pinky. The moves
between two keys of the same finger are priced apart, in
[same-finger travel](term:same-finger-travel).
