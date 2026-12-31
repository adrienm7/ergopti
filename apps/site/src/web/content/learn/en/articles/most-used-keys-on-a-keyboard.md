---
type: article
slug: most-used-keys-on-a-keyboard
locale: en
title: What are the most used keys on a keyboard?
summary: The space bar comes first, then E, T, A, I, O, N, S, R and H. On a US keyboard those ten keys take more than two thirds of all presses in English text. Backspace belongs near the top too, but no count of finished text can show it.
description: The most used keys on a US QWERTY keyboard, counted on a million English sentences and drawn on the board, with Backspace, Shift and French compared.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson and Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Aalto University
    accessed: 2026-12-23
  - title: 'Building Large Monolingual Dictionaries at the Leipzig Corpora Collection: From 100 to 200 Languages (Goldhahn, Eckart and Quasthoff, LREC 2012)'
    url: https://aclanthology.org/L12-1154/
    publisher: ACL Anthology
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related_terms:
  - character-frequency
  - corpus
  - home-row
related:
  - article:what-is-keyboard-layout-optimization
  - article:how-to-choose-a-keyboard-layout
  - article:corpora-decide-layouts
keywords:
  - most used keys on keyboard
  - top 10 most used keys on keyboard
  - most common keyboard keys
pages:
  - lab-compare
---

The space bar is the most used key: about one press in seven. E follows, far ahead of the other
letters. We counted every press needed to type a million sentences of English Wikipedia, collected by
Leipzig University, on a US keyboard, Shift included.

::figure{name="key-use" layout="qwerty" corpus="en_wikipedia_1m"}

## Which keys are used least?

Q ({{data:key_use.qwerty.en_wikipedia_1m.KeyQ}}), Z ({{data:key_use.qwerty.en_wikipedia_1m.KeyZ}})
and J ({{data:key_use.qwerty.en_wikipedia_1m.KeyJ}}) are the rarest letters, with X just above them
({{data:key_use.qwerty.en_wikipedia_1m.KeyX}}). The semicolon key gets
{{data:key_use.qwerty.en_wikipedia_1m.Semicolon}}, although it sits right under the resting right
pinky. The period and the comma each do about as much work as V.

## Where is Backspace in the ranking?

High, but finished text keeps no trace of it, so it is missing from our table. A 2018 study recorded
what people actually pressed. Its 168,000 volunteers copied English sentences, and Backspace and
Delete made up 6.3% of their presses on average. The slowest typists reached 9% and the fastest
3.4%.

Those shares come from another text and another way of counting, so they do not slot exactly into our
table. They do say that Backspace is pressed about as often as a very common letter. Enter, the
arrows and Ctrl are missing for the same reason, and how much they serve depends on the work: a chat,
a spreadsheet and a novel do not use them alike.

## Are the most used keys easy to reach?

Not on QWERTY. Of the nine letters in the table, only A and S lie under a resting finger; H is one
key to the side. The whole [home row](term:home-row) takes
{{data:analysis.qwerty.home_row.en_wikipedia_1m}} of the presses. Colemak, which was designed around
letter counts, brings that to {{data:analysis.colemak.home_row.en_wikipedia_1m}} on the same text.

A busy home row means less finger travel. It does not prove that anyone types faster: we measure
where the presses fall, not the speed of a person.

## Does the ranking change with the text?

The top hardly moves. E leads in encyclopedia articles, in news and in everyday sentences alike, and
the first ten letters barely differ. The language changes more. French leans on E harder still, puts S
right behind it, and gives a key of the number row real work: é, on the French 2 key, is pressed more
often than V, G or B.

::figure{name="key-use" layout="azerty" corpus="fr_wikipedia_1m"}

## How were the presses counted?

We took the character counts of the [corpus](term:corpus), then looked up which keys type each
character. A capital counts as two presses, Shift and the letter. A character the layout cannot type
is left out: {{data:key_use.qwerty.en_wikipedia_1m.missing}} of the text here, mostly long dashes
and accents.

This counts what typing the text once would take. It leaves out corrections, shortcuts and games. To
see the counts for another layout or text, open the [Comparer](page:lab-compare).
