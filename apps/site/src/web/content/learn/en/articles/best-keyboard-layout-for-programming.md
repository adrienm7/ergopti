---
type: article
slug: best-keyboard-layout-for-programming
locale: en
title: What is the best keyboard layout for programming?
summary: We made four layouts type real JavaScript, Python and Rust. Every alternative has clearly fewer same-finger pairs than QWERTY, and Colemak keeps nearly all symbols and shortcuts in place. Ergopti needs the most Shift and AltGr. For many programmers, shortcuts and habits matter more than these numbers.
description: QWERTY, Dvorak, Colemak and Ergopti measured on real JavaScript, Python and Rust code, what the numbers leave out, and how to choose.
category: layouts
sources:
  - title: lodash 4.17.21
    url: https://github.com/lodash/lodash/tree/4.17.21
    publisher: lodash
    accessed: 2026-12-24
  - title: rich 13.7.1
    url: https://github.com/Textualize/rich/tree/v13.7.1
    publisher: Textualize
    accessed: 2026-12-24
  - title: ripgrep 14.1.0
    url: https://github.com/BurntSushi/ripgrep/tree/14.1.0
    publisher: Andrew Gallant
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - symbol-layer
  - altgr
  - same-finger-bigram
  - corpus
related:
  - article:symbol-layers-for-programmers
  - article:keeping-shortcuts-on-the-left
  - article:how-to-choose-a-keyboard-layout
  - article:is-it-worth-changing-your-keyboard-layout
keywords:
  - best keyboard layout for programming
  - best keyboard layout for programmers
  - colemak for programming
  - dvorak for programming
  - fastest keyboard layout for programming
pages:
  - lab-compare
  - lab-try
---

Code is not prose. In our three samples, characters that are neither letters nor digits make up
{{data:code_symbols.python}} of the Python, {{data:code_symbols.javascript}} of the JavaScript and
{{data:code_symbols.rust}} of the Rust. A layout tuned on novels can disappoint here, so we measured on code: lodash
for JavaScript, rich for Python and ripgrep for Rust.

## Which layout uses the same finger least?

| Layout  | JavaScript                           | Python                           | Rust                           |
| ------- | ------------------------------------ | -------------------------------- | ------------------------------ |
| QWERTY  | {{data:code.javascript.qwerty.sfb}}  | {{data:code.python.qwerty.sfb}}  | {{data:code.rust.qwerty.sfb}}  |
| Dvorak  | {{data:code.javascript.dvorak.sfb}}  | {{data:code.python.dvorak.sfb}}  | {{data:code.rust.dvorak.sfb}}  |
| Colemak | {{data:code.javascript.colemak.sfb}} | {{data:code.python.colemak.sfb}} | {{data:code.rust.colemak.sfb}} |
| Ergopti | {{data:code.javascript.ergopti.sfb}} | {{data:code.python.ergopti.sfb}} | {{data:code.rust.ergopti.sfb}} |

These are shares of [same-finger pairs](article:how-to-avoid-same-finger-bigrams), and lower is better. All three
alternatives do much better than QWERTY. Which one comes first depends on the language: Ergopti in JavaScript and
Python, Dvorak in Rust.

## Which layout needs the least Shift?

| Layout  | JavaScript                                      | Python                                      | Rust                                      |
| ------- | ----------------------------------------------- | ------------------------------------------- | ----------------------------------------- |
| QWERTY  | {{data:code.javascript.qwerty.modifier_usage}}  | {{data:code.python.qwerty.modifier_usage}}  | {{data:code.rust.qwerty.modifier_usage}}  |
| Dvorak  | {{data:code.javascript.dvorak.modifier_usage}}  | {{data:code.python.dvorak.modifier_usage}}  | {{data:code.rust.dvorak.modifier_usage}}  |
| Colemak | {{data:code.javascript.colemak.modifier_usage}} | {{data:code.python.colemak.modifier_usage}} | {{data:code.rust.colemak.modifier_usage}} |
| Ergopti | {{data:code.javascript.ergopti.modifier_usage}} | {{data:code.python.ergopti.modifier_usage}} | {{data:code.rust.ergopti.modifier_usage}} |

This is the share of characters typed with Shift or AltGr held. QWERTY, Dvorak and Colemak tie exactly, because they
give the same symbols the same Shift. They only place some of them on other keys.

Ergopti asks for more, since nearly all its symbols are on AltGr. That brings them close to the home row and costs a
key to hold. [Symbols for programmers](article:symbol-layers-for-programmers) compares the ways to place them.

## Is Colemak or Dvorak better for programming?

Colemak travels a little less on all three samples. It also leaves Z, X, C and V where QWERTY
has them, and every symbol except the semicolon, so your shortcuts still work. Dvorak moves almost everything, brackets included, and
[shortcuts](article:keeping-shortcuts-on-the-left) scatter across the keyboard.

For someone coming from QWERTY, that makes Colemak the easier choice. It does not make anyone a faster programmer.

## What do these numbers leave out?

- **Your editor.** It closes brackets and completes names, so you type fewer characters than the file holds.
- **Editor shortcuts.** Vim users press letters as commands, and those letters move with the layout.
- **Other people's machines.** Pairing or working on a server puts you back on QWERTY.
- **Your code.** Three projects are not every program.

## How should you choose?

1. **Measure your own code.** Paste some into the [Comparer](page:lab-compare): the result is worth more than our
   three samples.
2. **Try before you install.** [Try a layout](page:lab-try) with a few lines full of symbols.
3. **Consider changing the symbols only.** If your letters suit you, a symbol layer has far fewer keys to learn again than a new alphabet.
4. **Count the cost of switching.** [Is it worth changing your keyboard
   layout?](article:is-it-worth-changing-your-keyboard-layout) goes through it.
