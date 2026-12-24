---
type: term
slug: same-finger-travel
locale: en
title: 'Same-finger travel'
term: 'Same-finger travel'
aliases: ['SFB distance', 'finger speed', 'fspeed', 'finger repeats']
category: metrics
summary: 'Same-finger travel is a measure of how far fingers must move between two keys they press in a row, weighting each same-finger bigram or skipgram by its distance.'
description: 'Same-finger travel weighs each same-finger bigram by its distance and the finger used: what it means and how tools compute it.'
related_terms: [same-finger-bigram, same-finger-skipgram, travel-distance, effort-model]
sources:
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A plain [SFB](term:same-finger-bigram) percentage treats every same-finger pair
alike. In practice a move to the next key is easier than a jump over the home
row. The Keyboard Layouts Doc measures the distance between key centers with
Pythagoras' theorem: on a row-staggered board, QWERTY `fg` is 1 key unit (1U),
and `my`, from the bottom row to the top row, about 2.66U.

Several tools fold distance into one number. genkey's "finger speed" divides
the distance by the gap between the two keys and weights each finger by its
dexterity. Oxeylyzer's "fspeed" is a weighted sum of SFBs and skipgrams that
accounts for distance and finger strength. The Keyboard Layout Optimizer has a
"finger repeats" metric.

Ergopti's `sfb_distance` adds, for every SFB, the distance between the two keys
in millimeters times a factor for the finger, heavier for the pinky and ring
finger, per 100 key [bigrams](term:bigram). Half of the same sum over
[same-finger skipgrams](term:same-finger-skipgram) is added. It is scored
beside the SFB share, so a long SFB costs more than a short one.
