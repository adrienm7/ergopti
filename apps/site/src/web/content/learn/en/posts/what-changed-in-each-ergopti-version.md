---
type: post
slug: what-changed-in-each-ergopti-version
locale: en
title: What changed in Ergopti, version by version
summary: Since its first public version, 1.1, Ergopti has moved a few keys at a time. Some changes made its measured figures slightly worse in exchange for comfort, above all in English.
description: The changes of each version of the Ergopti keyboard layout, from 1.1 to 2.2.1, with the reason for each and what it cost.
related_terms:
  - ergopti
  - same-finger-bigram
  - dead-key
related:
  - layout:ergopti
  - post:how-ergopti-began
  - post:ergopti-known-compromises-in-key-placement
keywords:
  - ergopti versions
  - ergopti changelog
  - ergopti 2.0
pages:
  - ergopti
history:
  - path: apps/site/src/web/routes/ergopti/informations/changelog.svelte
    text: 'Correction de l’inversion des caractères'
    removed: true
sources:
  - title: Changelog (former Ergopti information page)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/changelog.svelte
    publisher: Ergopti repository
    accessed: 2026-12-24
last_reviewed: 2026-12-24
---

These are the notes Ergopti's author kept with each version. A version that
changes the first number moves many letters. The others move a few keys or
correct mistakes.

## Version 1.1, October 2024: open to everyone

Version 1.1 was the first one shown to the public. It settled the few letters
that still moved from one test version to the next.

## Version 2.0, January 2025: two rows trade places

On the right hand, the bottom row and the top row were exchanged, which moved 8
keys. Each finger kept the same letters, so the share of
[same-finger pairs](term:same-finger-bigram) stayed the same. The goal was
comfort:

- `TH` and `SH`, in English, and `ND` became much easier to type.
- `M` came closer to `P`, on the same row.

The middle and ring fingers are long and reach up more easily. The index finger
is shorter and prefers the bottom row. There was a price: `L`, frequent in
French, went to a slightly harder key.

## Version 2.1, January 2025: C and G trade places

Layout analyzers rate this version slightly lower. `CT`, now typed by one finger,
is more frequent than the former `SC`. The author kept the change for three
reasons:

- `C` is easier to reach.
- `CH` now rolls inward, toward the thumb.
- `C` and `D` are no longer on the same finger, which helps with the `cd` command
  of a terminal.

## Version 2.2, October 2025: symbols and dead keys

- `€`, `%` and `=` changed places on the row of digits. `$` is typed directly, and
  `€` with AltGr.
- Small raised digits came to AltGr, and small lowered ones to AltGr with Shift.
- The [dead keys](term:dead-key) became more complete and easier to remember.

## Version 2.2.1, January 2026: corrections

- `-` and `_` were reversed on one dead key; they are back in order.
- `í` and `Í`, which were missing, were added.
- `/` became easier to type after a dead key, which helps with dates.
- The Windows driver no longer takes Ctrl with Alt for AltGr, which frees these
  shortcuts.
- Recent Linux systems got a cleaner installation, which changes no system file.
