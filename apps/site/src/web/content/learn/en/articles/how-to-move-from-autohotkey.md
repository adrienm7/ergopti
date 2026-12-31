---
type: article
slug: how-to-move-from-autohotkey
locale: en
title: How do you move your AutoHotkey script to Ergoptia?
summary: Drop your .ahk script on Ergoptia’s import window. Hotstrings that type a text are imported, and simple key remaps get a report with the settings to copy. Everything that runs code stays in AutoHotkey, which can keep running beside it.
description: 'Move an AutoHotkey script to Ergoptia: which hotstrings are imported, what happens to key remaps, and what should stay in AutoHotkey.'
category: text-expansion
sources:
  - title: Import from AutoHotkey
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autohotkey.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Import AutoHotkey remaps and hotkeys
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autohotkey_remaps.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Remapping keys
    url: https://www.autohotkey.com/docs/v2/misc/Remap.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
last_reviewed: 2026-12-24
related_terms:
  - hotstring
  - key-remapping
  - tap-hold
related:
  - article:how-to-import-snippets
  - article:how-to-import-key-remaps
keywords:
  - autohotkey alternative
  - import autohotkey hotstrings
  - autohotkey without code
pages:
  - ergoptia-hotstrings
  - ergoptia-features
---

AutoHotkey is a language, and Ergoptia is an app with settings. A script therefore
splits in two: its texts can move, its code cannot.

## What happens when you drop the script?

Ergoptia reads the `.ahk` file and shows two things. The first is a preview of its
[hotstrings](term:hotstring), as for every other tool: see
[how to import snippets](article:how-to-import-snippets). The second is a report on
its [remaps](term:key-remapping). Your script is not changed.

## Which hotstrings come across?

- Lines such as `::btw::by the way`, and texts written over several lines.
- Calls such as `Hotstring("::btw", "by the way")`.
- The options to expand at once, inside a word, or only with the same capitals.
- Special keys, such as Enter, Tab or an arrow pressed three times.

A hotstring that runs code is left out. A few options have no equivalent, and the
preview flags them.

## What happens to key remaps?

A remap of one key, such as `CapsLock::Esc`, is listed with the setting to copy when
Ergoptia knows that key. Shortcuts such as `^j::` and everything that runs code are
listed too, with the reason they cannot move. More on this in
[how to import key remaps](article:how-to-import-key-remaps).

## Can both run together?

Yes, as long as they do not share a hotstring or a key. Remove from the script what
you imported, and keep the rest: windows, files and your own functions are still
AutoHotkey’s job.

## When is it better to stay with AutoHotkey?

Stay if you like to write code, or if most of your script does more than type a text.
Ergoptia is worth a try for ready-made corrections, for settings without code, or
for the same hotstrings on macOS and Linux {{data:platforms.ergoptia.linux.badge}}.
