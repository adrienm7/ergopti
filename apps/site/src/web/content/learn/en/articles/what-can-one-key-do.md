---
type: article
slug: what-can-one-key-do
locale: en
title: What can a single key do on your computer?
summary: 'Almost anything you do with a mouse today: snap a window, click, scroll, read a selection aloud, turn Wi-Fi off or put the computer to sleep. Your system has shortcuts for part of it. For the rest, a remapping tool such as Ergoptia ties an action to a key, a shortcut or a touchpad gesture.'
description: 'Windows, mouse, sound, Wi-Fi, sleep: what one key can do on Windows, macOS and Linux, what each system does not allow, and how to choose the first ones.'
category: input
sources:
  - title: The actions of Ergoptia (catalog)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/features/actions/catalog/common/actions.toml
    publisher: Ergopti repository
    accessed: 2026-12-24
  - title: Keyboard shortcuts in Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Microsoft Support
    accessed: 2026-12-24
  - title: Mac window tiling icons and keyboard shortcuts
    url: https://support.apple.com/guide/mac-help/mchl9674d0b0/mac
    publisher: Apple Support
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - navigation-layer
  - modifier-key
related:
  - article:move-windows-with-the-keyboard
  - article:use-the-mouse-from-the-keyboard
  - article:different-keys-for-each-keyboard
  - article:what-are-keyboard-layers
  - article:caps-lock-or-shift
  - article:what-are-home-row-mods
keywords:
  - keyboard shortcuts for everything
  - turn off wifi keyboard shortcut
  - always on top shortcut
  - assign an action to a key
  - scroll with keyboard
pages:
  - ergoptia
  - ergoptia-features
---

Your keyboard has about a hundred keys, and some of them have not been pressed in years. Each one could do something you
now do with the mouse, several times a day.

## Doesn't my computer already have shortcuts?

It has many, and they are the place to start: nothing to install, and they work on any computer of the same kind. But they
have gaps. Windows sends a window to the next screen with Windows + Shift + an arrow, and Apple's list of window keys has none for
that. macOS centers a window with Fn + Control + C, and Microsoft's list has none for it. We found no key for Wi-Fi in
either.

A program fills those gaps by giving an **action** to a key you choose.
[Ergoptia](page:ergoptia) is ours: it knows {{data:counts.actions_per_os.windows}}
actions on Windows, {{data:counts.actions_per_os.macos}} on macOS and
{{data:counts.actions_per_os.linux}} on Linux {{data:platforms.ergoptia.linux.badge}}.

## What can you put on a key?

- **Windows of your programs.** Snap one to a half or a quarter of the screen, center it, minimize it, send it to the screen on the left or
  on the right, keep it above the others.
- **The mouse.** Left, right, middle or double click, and scrolling in four directions.
- **What you selected.** Have it read aloud, change its case, put it in quotation marks.
- **The computer.** Switch Wi-Fi or Bluetooth, show hidden files, open the task manager, put it to sleep, restart it.
- **Sound and screenshots.** Volume, next track, mute your microphone, capture an area.
- **Your own things.** Open an application or a folder, type a text, run a command.

Logging out, restarting and shutting down ask you first, so a slip of the finger does not cost you your work.

## Does everything work everywhere?

No, and the reason is usually the system itself.

| Action                      | Windows | macOS | Linux                    |
| --------------------------- | ------- | ----- | ------------------------ |
| Snap, center, move a window | yes     | yes   | mostly in an X11 session |
| Click and scroll            | yes     | yes   | in an X11 session        |
| Read the selection aloud    | yes     | yes   | yes                      |
| Switch Wi-Fi                | yes     | yes   | yes                      |
| Switch Bluetooth            | yes     | no    | yes                      |
| Keep a window on top        | yes     | no    | in an X11 session        |
| Do not disturb              | no      | no    | yes                      |

macOS lets no application switch Bluetooth, and only the program that owns a window can keep it on top. Windows and
macOS keep "do not disturb" to themselves. On Linux some actions also need a small tool to be installed; the menu tells you
which.

## Where do you find free keys?

- **A long press.** [Tap-hold](term:tap-hold) gives a second job to a key you already use: Tab when tapped, something else when held.
- **A layer.** While you hold one key, [all the others change](article:what-are-keyboard-layers). It is the best home for arrows and
  scrolling.
- **A shortcut** that no program uses, or a gesture on the touchpad.
- **[Another keyboard](article:different-keys-for-each-keyboard)**, on macOS and Linux.

## Which ones should you start with?

Take one day and notice each time your hand leaves the keyboard for the same reason. The first two or three reasons are your answer. For many
people they are changing windows, scrolling and muting a call.

Then add one key a week. A shortcut you have to look up is slower than the mouse, and ten at once are ten you forget.
