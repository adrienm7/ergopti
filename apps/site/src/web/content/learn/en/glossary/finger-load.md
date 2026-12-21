---
type: term
slug: finger-load
locale: en
title: 'Finger load'
term: 'Finger load'
aliases: ['finger usage', 'finger distribution', 'finger frequency']
category: metrics
demo: finger-load-heatmap
summary: 'Finger load is the share of all keystrokes that each finger types for a given layout and text.'
description: 'What finger load means in layout analysis, how it is shown, and how Ergopti measures it.'
related_terms: [finger-imbalance, pinky-load, hand-balance, home-row-usage, character-frequency]
sources:
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Analyseur'
    url: https://ergol.org/stats/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Fingers are not equally strong or agile. A layout that sends many frequent
letters to the pinkies asks more of them than a layout that favours the index
and middle fingers. Finger load shows that split, often as a bar chart or a
heatmap of the keys.

Most tools agree on the idea and differ on the target. Carpalx lists "limited
use of weak fingers, like pinky and ring finger" among the properties of a good
layout. The Keyboard Layout Optimizer's "finger balance" asks whether each
finger is suitably loaded, pinkies less than index fingers. Oxeylyzer has a
"max finger use" soft cap. The Ergo-L analyser asks for a load that is "well
spread" and spares the pinkies.

The load depends on the [corpus](term:corpus): the same layout gives other
shares on English and on French text.

Ergopti's analyser reports each finger's share of every press, thumbs and held
modifiers included, and each finger's share of the non-thumb presses. The
second is compared with an ideal load in
[finger imbalance](term:finger-imbalance). See also
[pinky load](term:pinky-load) and [hand balance](term:hand-balance).

::demo{name="finger-load-heatmap"}
