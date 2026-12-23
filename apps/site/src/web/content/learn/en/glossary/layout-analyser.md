---
type: term
slug: layout-analyser
locale: en
title: 'Layout analyzer'
term: 'Layout analyser'
aliases: ['layout analyzer', 'keyboard layout analyser', 'analyzer']
category: metrics
demo: layout-compare
summary: 'A layout analyzer is a program that measures how a keyboard layout would type a text, reporting metrics such as same-finger bigrams, rolls and finger load.'
description: 'What a keyboard layout analyzer does, examples of public analyzers, and how they differ.'
related_terms: [layout-optimiser, weighted-score, corpus, same-finger-bigram, effort-model]
sources:
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Analyseur'
    url: https://ergol.org/stats/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
  - title: 'Colemak Mod-DH'
    url: https://colemakmods.github.io/mod-dh/
    publisher: 'ColemakMods'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

An analyzer takes a layout and a [corpus](term:corpus), types the corpus on the
layout in theory, and counts what happens: [same-finger bigrams](term:same-finger-bigram),
[scissors](term:scissor), [rolls](term:roll), [finger load](term:finger-load)
and more.

Public analyzers include genkey (a command-line tool), Oxeylyzer (a command
line and a desktop app that can also generate layouts), the Ergo-L analyzer on
ergol.org, the Keyboard Layout Optimizer's evaluation, and the layout analysis
tool of the Colemak Mod-DH project. They differ in their definitions, corpora
and keyboards, so the same layout gets different numbers in different tools.
Compare figures only within one tool and one corpus.

They also differ on whether to give one number. genkey and Oxeylyzer combine
metrics into a [weighted score](term:weighted-score); genkey's documentation
warns that its score is "a very arbitrary number". The Ergo-L analyzer gives no
overall mark on purpose and judges a layout by its worst criterion.

Ergopti's analyzer runs in [Ergopti Lab](page:lab-compare), on Windows, macOS
and Linux, and handles dead keys, Shift, AltGr and several keyboards.

::demo{name="layout-compare"}
