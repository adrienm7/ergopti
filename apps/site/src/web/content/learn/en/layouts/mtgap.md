---
type: layout
slug: mtgap
locale: en
title: 'MTGAP: origin, idea, strengths and weaknesses'
layout: MTGAP
made_for: [en]
summary: MTGAP is a family of English keyboard layouts found by a program that Michael Dickens wrote. The version known by that name today dates from 2012. It favors rolls toward the index finger and few same-finger pairs.
description: Where the MTGAP layout comes from, how Michael Dickens's program placed its letters, what it does well, and the limits its author pointed out.
related_terms: [layout-optimizer, effort-model, inward-roll, colemak]
related: [article:what-is-keyboard-layout-optimization, article:generated-or-hand-made-layouts]
sources:
  - title: The Keyboard Layout Project
    url: https://mathematicalmulticore.wordpress.com/the-keyboard-layout-project/
    publisher: Mathematical Multicore
    accessed: 2026-12-21
  - title: Typing
    url: https://github.com/michaeldickens/Typing
    publisher: Michael Dickens, GitHub
    accessed: 2026-12-21
  - title: 'Typing: values.c'
    url: https://raw.githubusercontent.com/michaeldickens/Typing/master/values.c
    publisher: Michael Dickens, GitHub
    accessed: 2026-12-21
  - title: 'New Keyboard Layout Project: Overview'
    url: https://mathematicalmulticore.wordpress.com/2009/08/19/new-keyboard-layout-project-overview/
    publisher: Mathematical Multicore
    accessed: 2026-12-21
  - title: Keyboarding theory
    url: https://mathematicalmulticore.wordpress.com/category/keyboards/keyboarding-theory/
    publisher: Mathematical Multicore
    accessed: 2026-12-21
  - title: MTGAP
    url: https://layouts.wiki/layouts/english/2010s/mtgap/
    publisher: Layouts Wiki
    accessed: 2026-12-21
measured: mtgap30
last_reviewed: 2026-12-23
---

## Where it comes from

Michael Dickens, known online as MTGAP, started writing a program in 2008 to
search for English keyboard layouts. [QWERTY](term:qwerty) seemed inefficient to
Dickens, who drew many ideas from the forum of the [Colemak](term:colemak)
layout.

Several layouts followed, among them MTGAP 3.2 in 2009. The one most people now
call MTGAP is a later result, dated 2012 by the Layouts Wiki. Dickens never gave
that one a name.

## The idea

Dickens did not set out to replace QWERTY. The project had three aims: find a
layout for its author's own taste, help others design theirs, and continue
research.

The program starts from random layouts and improves them. It gives each pair of
letters a cost. Two letters in a row typed by the same finger cost a lot, above
all on the little finger. Letters that [roll inward](term:inward-roll), from an
outer finger to its inner neighbor, earn a bonus.

Only the 30 central keys move, because the outer ones are hard to relearn. The
vowels ended up under the left hand, though no rule asked for it.

## What it does well

- Dickens's program counted 1.40% of same-finger pairs, on the author's own
  collection of texts.
- The same count gives 10.49% of inward rolls, against 2.41% of outward ones.
- The work is shared evenly: 50% for the left hand and 49% for the right, by the
  same program.
- The program and its settings are public, so anyone can run it with other
  choices.

## What it costs

- In 2012, Dickens called the gain over Colemak "quite small", and recommended
  Colemak to most people.
- The effort given to each key came from practice and feel. Dickens said there
  was no "rigorous method" behind it.
- The program scores letters two by two. Dickens found that the shape of
  three-letter sequences matters too, but could not easily add it.
- Some punctuation marks have unusual partners on Shift. Installing the layout
  therefore takes custom work.
