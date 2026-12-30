---
type: article
slug: best-keyboard-layout-for-vim
locale: en
title: Which keyboard layout works well with Vim?
summary: 'QWERTY keeps H, J, K and L side by side under one hand, and almost no other layout does. You do not need to go back to it for that. Vim has faster ways to move than one step at a time. One line of its settings can also put the four moves back under your fingers. We tried that line for Dvorak and Colemak.'
description: 'Vim on QWERTY, Colemak, Dvorak or Ergopti: where H, J, K and L end up, whether it matters, and a tested langmap line that puts them back in place.'
category: layouts
sources:
  - title: 'Vim help: motion.txt'
    url: https://vimhelp.org/motion.txt.html
    publisher: Vim
    accessed: 2026-12-24
  - title: 'Vim help: options.txt (langmap)'
    url: https://vimhelp.org/options.txt.html
    publisher: Vim
    accessed: 2026-12-24
  - title: vi (text editor)
    url: https://en.wikipedia.org/wiki/Vi_(text_editor)
    publisher: Wikipedia
    accessed: 2026-12-24
  - title: Layout library of the analyzer
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/layout_library.json
    publisher: Ergopti repository
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - colemak
  - dvorak
  - navigation-layer
  - qwerty
  - keyboard-layout
related:
  - article:best-keyboard-layout-for-programming
  - article:what-are-keyboard-layers
  - article:is-it-worth-changing-your-keyboard-layout
  - article:symbol-layers-for-programmers
keywords:
  - best keyboard layout for vim
  - vim colemak
  - vim dvorak
  - vim hjkl other layout
  - vim langmap colemak
pages:
  - lab-compare
---

Vim moves the cursor with four letters: H to the left, J down, K up, L to the right. On QWERTY they sit in a row under the
right hand. On almost any other layout, they are scattered. Is that a reason to choose QWERTY, or to stay with it?

## Why H, J, K and L?

Because of a terminal. Bill Joy wrote vi, the ancestor of Vim, on a Lear Siegler ADM-3A, whose H, J, K and L keys had arrows
printed on them. It had no other arrow keys. So this is a choice about four **places** on one keyboard, not
about four letters.

The rest of Vim is the reverse: `w` stands for word, `d` for delete, `c` for change. Those follow the letter, and they
are as easy to remember on any layout.

## Where do they go on other layouts?

::figure{name="letter-fingers" layouts="qwerty,colemak,colemak_dh,dvorak,ergopti" letters="hjkl"}

Dvorak comes out better than it looks: J and K, the two moves used to read a file, are side by side under the left hand.
On Colemak, one index finger does all the work. On Ergopti the four letters are split between both hands, so we do not
recommend using them as they are.

It is rare for a layout to protect them. Among the {{data:moves.en.count}} different layouts made for English that our analyzer
knows, {{data:moves.en.in_line}} keep the four letters in one row under one hand.

## Does it really matter?

Less than people fear, for one reason: these are the slowest moves in Vim. Each press goes one step. To get
anywhere, the editor has better tools, and all of them follow the letter or the sign:

- `w` and `b` jump from word to word, `e` to the end of a word;
- `f` followed by a character goes straight to it on the line;
- `/` searches, and `n` goes to the next match;
- `{` and `}` jump from paragraph to paragraph, Ctrl+D and Ctrl+U by half a screen.

If you lean on J and K today, a new layout is a good moment to learn these.

## How can you keep the four moves in place?

**The easiest way is to leave Vim alone** and put real arrow keys on a [layer](article:what-are-keyboard-layers), under your
right hand. They work in Vim and everywhere else, and there is nothing to maintain.

**The other way is Vim's `langmap` setting.** It translates the keys you press in Normal mode, and leaves the text you type
alone. One of these lines in your vimrc puts the moves back where H, J, K and L are on QWERTY:

```vim
" Dvorak
set langmap=dh,hj,tk,nl,jd,kt,ln
" Colemak
set langmap=nj,ek,il,jn,ke,li
```

We ran both in Vim 9.1 on Linux, and the four moves and `dd` did what they should. There is a price. The letters that lived
on those keys had to go somewhere: on Dvorak, delete is now the J key. You lose part of what made the commands easy to
remember, and every tutorial needs translating in your head. The setting also stays out of the command line, the one that
starts with a colon.

To know whether your Vim can do it, type `:echo has('langmap')`. It answers 1 if so.

## So which layout should a Vim user choose?

- **You type on QWERTY and it suits you:** stay. Vim alone is no reason to change.
- **You already want another layout:** Vim is no reason to give it up. Colemak and Dvorak both work well with a layer of
  arrows.
- **You mostly write code:** the signs weigh more than four letters. See
  [which layouts suit programming](article:best-keyboard-layout-for-programming).

Whatever you pick, give it a few weeks. Commands are in your fingers as much as words are, and they take their own time to
come back.
