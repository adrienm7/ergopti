---
type: article
slug: move-windows-with-the-keyboard
locale: en
title: How do you move and snap windows with the keyboard?
summary: On Windows, hold the Windows key and press an arrow to snap a window, and add Shift to send it to the next screen. On a Mac, Fn, Control and an arrow do the same since macOS 15, but no shortcut changes screens. On GNOME, use Super and an arrow. Keeping a window on top takes a free tool on Windows.
description: Keyboard shortcuts to snap a window to half the screen, move it to another monitor or keep it on top, on Windows, Mac and Linux, and what to do without one.
category: input
sources:
  - title: Keyboard shortcuts in Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Microsoft Support
    accessed: 2026-12-24
  - title: Mac window tiling icons and keyboard shortcuts
    url: https://support.apple.com/guide/mac-help/mchl9674d0b0/mac
    publisher: Apple Support
    accessed: 2026-12-24
  - title: Useful keyboard shortcuts
    url: https://help.gnome.org/users/gnome-help/stable/shell-keyboard-shortcuts.html.en
    publisher: GNOME Help
    accessed: 2026-12-24
  - title: Tile windows
    url: https://help.gnome.org/users/gnome-help/stable/shell-windows-tiled.html.en
    publisher: GNOME Help
    accessed: 2026-12-24
  - title: Always On Top utility for Windows
    url: https://learn.microsoft.com/en-us/windows/powertoys/always-on-top
    publisher: Microsoft Learn
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - modifier-key
  - navigation-layer
  - key-remapping
related:
  - article:what-are-keyboard-layers
  - article:different-keys-for-each-keyboard
keywords:
  - move window to other monitor keyboard shortcut
  - snap window keyboard shortcut
  - always on top windows shortcut
  - mac snap window shortcut
pages:
  - ergoptia-features
---

Dragging a window by its title bar takes aim. The keyboard does it in one go, and each system has its own keys.

## Which keys snap and move a window?

| To do                      | Windows 11                              | macOS 15 and later    | GNOME                  |
| -------------------------- | --------------------------------------- | --------------------- | ---------------------- |
| Left or right half         | Windows + ← or →                        | Fn + Control + ← or → | Super + ← or →         |
| Top or bottom half         | Windows + Alt + ↑ or ↓                  | Fn + Control + ↑ or ↓ | no default             |
| Whole screen               | Windows + ↑                             | Fn + Control + F      | Super + ↑              |
| Next screen, left or right | Windows + Shift + ← or →                | no default            | Super + Shift + ← or → |
| Quarter of the screen      | Windows + ← or →, then Windows + ↑ or ↓ | Window menu           | no default             |

On Windows, the arrows add up. Windows + ↑ fills the screen, and pressing it a second time leaves the top half. After Windows + ←,
the same Windows + ↑ gives the top left quarter. We tried these keys on Windows 11.

## Why does the shortcut do nothing?

- **On a Mac with another maker's keyboard**, the Fn key may be missing, or may never reach the computer. The same commands are in the
  **Window > Move & Resize** menu.
- **On an older Mac**, before macOS 15, these shortcuts do not exist.
- **With a single screen**, the keys that change screens have nowhere to go.

## How do you keep a window on top of the others?

Windows has no shortcut of its own. PowerToys, a free set of tools from Microsoft, adds one: Windows + Ctrl + T, and the same keys
to undo it. On a Mac, only the application itself can decide to stay on top. On GNOME, the menu of the window has
**Always on Top**.

## Can you choose your own keys?

Yes, with a tool that binds an action to a key. [Ergoptia](page:ergoptia-features) can snap a window to a half or a quarter of the
screen, center it, minimize it or send it to the next screen, from any key, shortcut or touchpad gesture. On Linux most of
these actions need an X11 session. A [layer](article:what-are-keyboard-layers) is a good home for them: the arrows move the cursor,
and one more key makes them move the window.

## Which ones are worth learning?

Two are enough to begin with: the half screen, and the next screen. They are the ones you would use most. Learn a third
only when you catch yourself reaching for the mouse.
