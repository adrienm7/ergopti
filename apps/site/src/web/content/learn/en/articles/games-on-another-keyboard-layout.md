---
type: article
slug: games-on-another-keyboard-layout
locale: en
title: How do you play games on AZERTY, Dvorak or Colemak?
summary: 'Many games need no change at all, because they read the position of a key and not its letter. The four keys under your left hand then move you on any layout. When a game reads letters instead, change its controls once, or switch the computer to QWERTY while you play. Your layout is rarely a reason to give up a game.'
description: 'Playing PC games with AZERTY, Dvorak, Colemak or another layout: why WASD works in some games and not in others, and three ways to fix it.'
category: layouts
sources:
  - title: Best keyboard practices in SDL3
    url: https://wiki.libsdl.org/SDL3/BestKeyboardPractices
    publisher: SDL Wiki
    accessed: 2026-12-24
  - title: Input Manager
    url: https://docs.unity.com/en-us/engine/6000.0/manual/input/legacy/class-input-manager
    publisher: Unity
    accessed: 2026-12-24
  - title: How WASD became the standard PC control scheme
    url: https://www.pcgamer.com/how-wasd-became-the-standard-pc-control-scheme/
    publisher: PC Gamer
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - scancode
  - keycode
  - azerty
  - dvorak
  - colemak
related:
  - article:how-to-choose-a-keyboard-layout
  - article:is-it-worth-changing-your-keyboard-layout
  - article:what-are-home-row-mods
keywords:
  - wasd on azerty
  - gaming with colemak
  - gaming on dvorak
  - azerty keyboard wasd
  - can you game with a different keyboard layout
---

Most PC games are played with the left hand on W, A, S and D, a habit that spread from Quake in the late 1990s. On
another layout, those four letters are somewhere else. Whether that matters depends on one decision made by the
game's developers.

## Why does WASD work in some games and not in others?

A game can ask the computer two different questions.

- **Which key was pressed?** The game gets a [position](term:scancode), whatever is printed on it. SDL, a library
  many games are built on, tells developers to do this for movement. Unity offers it too, as an option called
  Physical Keys. Your layout then changes nothing.
- **Which letter was typed?** The game waits for a W, and your W may be at the other end of the keyboard.

A two-second test tells you which kind you have. Put your left hand where W, A, S and D are on a QWERTY keyboard and
try to walk.

## What do those four keys type on your layout?

::figure{name="same-keys" layouts="azerty,dvorak,colemak,bepo,ergopti" letters="wasd"}

If a game's options show one of these groups where you expected W A S D, all is well: it reads positions and shows
you your own letters.

If it reads letters, this is what you would have to play with on Dvorak:

::figure{name="letter-keys" layout="dvorak" letters="wasd"}

Colemak is kinder. W and A have not moved, and S and D have only slid a little to the right.

## How do you fix a game that reads letters?

1. **Change the controls in the game.** Press the four keys under your fingers when it asks for each direction. You do
   it once per game, and the chat keeps your layout.
2. **Switch the computer to QWERTY while you play.** Windows, macOS and Linux can all hold several layouts and
   change with a shortcut. It fixes every control at once, menus included. The price is that you also chat in QWERTY.
3. **Use the arrow keys** if the game accepts them. They are in the same place on every layout.

The first is the best when the game allows it. The second is the way out when it does not.

## What about the other shortcuts?

They move too. "Press I for inventory" is easy to remember because of the letter, and the letter may have moved to an
awkward spot. After the movement keys, check the four or five actions you use most, and bring them close to your left
hand.

On AZERTY, also check the number row: digits need Shift there, so a game that waits for the character 1 will not see
it. Binding the key itself in the options solves it.

## Should typing tools stay on while you play?

Better not. A key you hold to walk is, for a tool with [home row mods](article:what-are-home-row-mods), a key you hold
to get Shift or Ctrl. A text expander may also replace letters you are only using as buttons. Pause them before you
start.

## Is your layout a disadvantage in games?

No, once the keys are set: you press the same positions as everyone else. Your typing speed only matters in the chat.
