---
type: article
slug: different-keys-for-each-keyboard
locale: en
title: How do you give one keyboard its own keys?
summary: On a Mac and on Linux, remapping tools can tell keyboards apart, so an old keypad can run your shortcuts while your main keyboard stays as it is. On Windows it takes a special driver, or a keyboard that stores its own keys. A tool that knows only one set of keys will change every keyboard you plug in.
description: 'Remap the keys of one keyboard only, or turn a second keyboard into a pad of shortcuts: which tools can do it on Windows, macOS and Linux, and which cannot.'
category: input
sources:
  - title: device_if, device_unless
    url: https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/conditions/device/
    publisher: Karabiner-Elements
    accessed: 2026-12-24
  - title: keyd manual
    url: https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc
    publisher: keyd
    accessed: 2026-12-24
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-24
  - title: About Raw Input
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-raw-input
    publisher: Microsoft Learn
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - karabiner-elements
  - kanata
  - keyboard-firmware
  - qmk
related:
  - article:how-to-import-key-remaps
  - article:what-are-keyboard-layers
  - article:what-are-home-row-mods
keywords:
  - second keyboard as macro pad
  - remap only one keyboard
  - different key bindings for each keyboard
  - remap external keyboard only
pages:
  - ergoptia
  - ergoptia-features
---

A laptop has its own keyboard, and you plug in a second one. You may want to move keys on the first only. Or you have an
old keypad in a drawer, and each of its keys could open a program. Both need the same thing: a computer that knows
**which** keyboard a key came from.

## Why does a remap change every keyboard?

Because most of the time nobody asks. By the time a program receives a letter, the system has merged all the keyboards
into one. A tool must step in earlier to know where the key came from, and not all of them can.

## Which tools can tell keyboards apart?

| Tool                                          | System       | How you name the keyboard                              |
| --------------------------------------------- | ------------ | ------------------------------------------------------ |
| [Karabiner-Elements](term:karabiner-elements) | macOS        | by its maker and model numbers, or as the built-in one |
| keyd                                          | Linux        | by an identifier, one settings file per keyboard       |
| [kanata](term:kanata)                         | Linux, macOS | by its name                                            |
| kanata, with the Interception driver          | Windows      | by its hardware identifier                             |

## Why is Windows the hard one?

Windows can tell a program which keyboard was used, but only as information: the key itself has already gone to its
destination. To replace it, a tool has to sit lower, in a driver. That is what the Interception version of kanata relies
on. A driver is a bigger commitment than a program: check that your company allows it before you install one.

## What if the keyboard remembers its own keys?

This is the simplest answer when the keyboard allows it. With [QMK](term:qmk) or another
[firmware](term:keyboard-firmware), the keys are stored in the keyboard. It behaves the same on every computer, and the
others are left alone. Small keypads are often sold with this in mind.

## What does Ergoptia do?

On macOS and Linux, [Ergoptia](page:ergoptia-features) has a window for it. You choose a connected keyboard, then a key, on
a drawing or by pressing it, and give that key an action: open an application, type a text, take a screenshot. Shortcuts
such as Ctrl+Shift+A can be set for that keyboard too. The other keyboards do not change.

Three limits are worth knowing:

- **Not on Windows**, for the reason above.
- **Two keyboards of the same model share their settings.** They are recognized by model, not one by one.
- **While you hold Ctrl or Alt, a key you changed is itself again**, so your usual shortcuts still work.

## What should you put on a second keyboard?

1. **Start with five keys at most.** You will not remember twenty.
2. **Choose things that take several steps today:** muting a call, opening the same three windows, pasting an address.
3. **Keep letters out of it** if you still type on that keyboard.
4. **Label the keys.** A piece of tape is enough.
