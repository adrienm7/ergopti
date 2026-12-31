---
type: article
slug: remap-caps-lock
locale: en
title: How do you remap Caps Lock to Ctrl, Escape, or both?
summary: On a Mac it is a menu in the keyboard settings. On Linux it is an option of your layout. On Windows, use PowerToys, a free tool from Microsoft. To get two keys in one, Escape when you tap it and Ctrl when you hold it, you need a tap-hold tool such as kanata, Karabiner-Elements or Ergoptia.
description: Turn Caps Lock into Ctrl, Escape, Backspace or two keys in one on Windows 11, Mac and Linux, step by step, and how to choose what to put there.
category: input
sources:
  - title: Keyboard Manager utility for Windows
    url: https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager
    publisher: Microsoft Learn
    accessed: 2026-12-24
  - title: Change the behavior of the modifier keys on Mac
    url: https://support.apple.com/guide/mac-help/change-the-behavior-of-the-modifier-keys-mchlp1011/mac
    publisher: Apple Support
    accessed: 2026-12-24
  - title: xkeyboard-config(7)
    url: https://man.archlinux.org/man/xkeyboard-config.7.en
    publisher: Arch Linux manual pages
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - modifier-key
  - kanata
  - karabiner-elements
related:
  - article:caps-lock-or-shift
  - article:what-are-home-row-mods
  - article:how-to-import-key-remaps
keywords:
  - remap caps lock to control windows 11
  - remap caps lock mac
  - remap caps lock to escape
  - caps lock escape and control
pages:
  - ergoptia
  - ergoptia-features
---

Caps Lock sits next to the A, one of the best places on the keyboard, for a job most people never need. Here is how to give it
a better one.

## What should you turn it into?

| Choice                      | Good for                                                                                        |
| --------------------------- | ----------------------------------------------------------------------------------------------- |
| **Ctrl** (Command on a Mac) | anyone who copies, pastes and saves all day                                                     |
| **Escape**                  | Vim, and closing windows and menus                                                              |
| **Backspace**               | anyone who types a lot: it is [one of the most used keys](article:most-used-keys-on-a-keyboard) |
| **Two keys in one**         | Ctrl while you hold it, Escape or Enter when you tap it                                         |

If you hesitate, start with Ctrl. It is useful in every program, and you feel the difference on the first day.

## How do you do it on Windows?

1. Install **PowerToys** from Microsoft and open it.
2. Choose **Keyboard Manager** and turn it on.
3. Click **Open editor**, then add a key: Caps Lock as the key to change, and Ctrl (Left) as what it should send.
4. Save. It works at once, for as long as PowerToys is running. We tried it on Windows 11.

Microsoft lists two limits. The change does not reach a program running as administrator unless PowerToys does too. And it advises
against using it in games.

## How do you do it on a Mac?

1. Open **System Settings > Keyboard**.
2. Click **Keyboard Shortcuts**, then **Modifier Keys**.
3. Beside Caps Lock, choose Control, Escape or Command.

There is nothing to install. The list holds modifier keys and Escape only: for Backspace you need another tool.

## How do you do it on Linux?

Keyboard layouts there come with ready-made options:

- `ctrl:nocaps` turns Caps Lock into Ctrl;
- `caps:escape` turns it into Escape;
- `caps:backspace` turns it into Backspace;
- `caps:escape_shifted_capslock` does Escape, and keeps the real Caps Lock on Shift + Caps Lock.

On KDE, tick them in the advanced options of the keyboard settings. On GNOME, they are in the Tweaks application.

## How do you get Escape and Ctrl on the same key?

Use a [tap-hold](term:tap-hold) tool. A short press gives one key, a long press the other.

- [Karabiner-Elements](term:karabiner-elements) on a Mac, and [kanata](term:kanata) on all three systems, both do it with a few lines
  of settings.
- [Ergoptia](page:ergoptia-features) has it ready: out of the box, Caps Lock is Enter when tapped and Ctrl when held (Command on a Mac). You choose
  other keys in the menu.

## And if you still need capitals?

Shift does the job for one letter. For a whole word, [other ways exist](article:caps-lock-or-shift) that turn themselves off at the end of
the word.
