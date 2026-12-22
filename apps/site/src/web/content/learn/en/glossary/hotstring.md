---
type: term
slug: hotstring
locale: en
title: Hotstring
term: Hotstring
aliases: [text expansion rule, text replacement, auto-replace]
category: text-expansion
demo: hotstring-demo
summary: A hotstring is a short sequence of typed characters that a program replaces with a longer text or an action as soon as it is typed.
description: What a hotstring is, how it is triggered, and how it differs from autocorrection and snippets.
related_terms: [abbreviation, trigger-character, text-expansion, autocorrection, snippet, magic-key]
sources:
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-21
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac
    publisher: Apple
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A hotstring watches what you type. When the last characters match its
[abbreviation](term:abbreviation), it erases them and types the expansion
instead. Type `btw` and a space, and "by the way" appears.

The name comes from [AutoHotkey](term:autohotkey), where `::btw::by the way`
defines one. Its documentation lists the main choices every hotstring engine
makes:

- **When does it fire?** By default after an ending character such as Space,
  `.` or Enter. With the `*` option it fires the moment the last character is
  typed.
- **Inside words?** By default only at the start of a word. With `?` it fires
  inside a word too, which is how `al` could wrongly turn "practical" into
  "practicairline".
- **Text or action?** A hotstring can type text or run any action, such as
  inserting today's date.

Other tools say "match" (Espanso) or "text replacement" (macOS). Used for typos,
hotstrings become [autocorrection](term:autocorrection); used for longer
blocks with placeholders, they become [snippets](term:snippet).

[Ergoptia](page:ergoptia-hotstrings) runs its own hotstring engine on Windows,
macOS and Linux {{data:platforms.ergoptia.linux.badge}}, with {{data:hotstrings.ergoptia.count}} shipped expansions and
corrections. Many end with a [trigger character](term:trigger-character), ★ by
default on Ergopti: `ty★` gives "thank you". Personal hotstrings can insert
the clipboard, the date or a key sequence.

::demo{name="hotstring-demo"}
