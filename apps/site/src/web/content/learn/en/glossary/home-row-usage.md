---
type: term
slug: home-row-usage
locale: en
title: 'Home row usage'
term: 'Home row usage'
aliases: ['home row use', 'home row percentage', 'row usage']
category: metrics
demo: row-usage-chart
summary: 'Home row usage is the share of keystrokes typed on the home row, the row where the fingers rest.'
description: 'What home row usage measures, why it matters, and how Ergopti counts it among row metrics.'
related_terms: [finger-load, travel-distance, pinky-load, home-row]
sources:
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Keys on the [home row](term:home-row) are under the fingers, so they need the
least reaching. On QWERTY the home row holds A S D F G H J K L and the
semicolon; on AZERTY, Q S D F G H J K L M. Carpalx lists "increased use of home
row" and "limited use of bottom row" among the properties of a good layout
that are widely agreed.

High home row usage is not everything. The Keyboard Layouts Doc notes that the
layouts with the lowest [same-finger bigrams](term:same-finger-bigram) also
tend to have lower home row use, and that pressing a home key can still need a
move if the finger was elsewhere.

In Ergopti's analyzer, `home_row` is the share of the non-thumb, non-modifier
presses on the home row; a higher value is better. `top_row`, `bottom_row` and
`number_row` give the other rows, for information only. Rows are logical: on a
column-staggered keyboard a key's row is its rank in its column.

::demo{name="row-usage-chart"}
