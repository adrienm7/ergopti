---
type: term
slug: split-keyboard
locale: en
title: Split keyboard
term: Split keyboard
aliases: [split ergonomic keyboard, split board]
category: hardware
summary: A split keyboard divides its keys into two halves, one for each hand, so each half can be placed and angled to suit the user's shoulders and wrists.
description: What a split keyboard is, how its two halves work together, and what the ergonomic evidence says.
related_terms: [columnar-stagger, thumb-cluster, tenting, ulnar-deviation, qmk, zmk]
sources:
  - title: Ergonomic keyboard
    url: https://en.wikipedia.org/wiki/Ergonomic_keyboard
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Split Keyboard
    url: https://docs.qmk.fm/features/split_keyboard
    publisher: QMK Firmware
    accessed: 2026-12-22
  - title: Split Keyboards
    url: https://zmk.dev/docs/features/split-keyboards
    publisher: ZMK Firmware
    accessed: 2026-12-22
  - title: 'ZSA Moonlander: Next-gen Ergonomics'
    url: https://www.zsa.io/moonlander
    publisher: ZSA Technology Labs
    accessed: 2026-12-22
  - title: 'Computer Workstations eTool: Keyboards'
    url: https://www.osha.gov/etools/computer-workstations/components/keyboards
    publisher: OSHA
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

On a one-piece keyboard, both hands meet in the middle, so the wrists often
bend outwards, a posture called [ulnar deviation](term:ulnar-deviation).
Wikipedia describes split keyboards as boards that "group keys into two or
more sections", usually so that the angle and the space between the halves
keep the wrists straighter. Some fix the two halves in one case; others are
fully separate, so you can place each one in front of its shoulder. Many can
also be [tented](term:tenting), raising the inner edges.

Fully separate halves need to talk to each other. In [QMK](term:qmk), each half
has its own controller: one plugs into USB and the other connects to it over a
cable such as a TRRS cable. In [ZMK](term:zmk), one half is the "central"
that runs the [keymap](term:keymap) and talks to the computer, and the other
halves send it key positions, often over Bluetooth.

Splits often come with a [columnar stagger](term:columnar-stagger) and a [thumb
cluster](term:thumb-cluster), but they do not have to. They change only the hardware:
your [keyboard layout](term:keyboard-layout) stays the same. OSHA notes that research
does not conclusively show alternative keyboards prevent discomfort or injury, so talk
to a health professional if typing hurts. The articles [What are ortholinear and split
keyboards?](article:what-are-ortholinear-and-split-keyboards) and [Typing ergonomics and
RSI](article:typing-ergonomics-and-rsi) go further.
