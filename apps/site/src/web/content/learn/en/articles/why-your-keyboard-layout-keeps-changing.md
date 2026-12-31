---
type: article
slug: why-your-keyboard-layout-keeps-changing
locale: en
title: Why does your keyboard layout keep changing by itself?
summary: Usually because two layouts are installed and a shortcut switched between them. On Windows, press Windows + Space until the right one returns, then remove the layout you never use. On a Mac the shortcut is Control + Space; on GNOME it is Super + Space.
description: Your keyboard suddenly types the wrong letters or symbols? Tell which layout is active, switch back, and stop Windows, macOS or Linux from changing it again.
category: operating-systems
sources:
  - title: Manage the language and keyboard/input layout settings in Windows
    url: https://support.microsoft.com/en-us/windows/manage-the-language-and-keyboard-input-layout-settings-in-windows-12a10cb4-8626-9b77-0ccb-5013e0c7c7a2
    publisher: Microsoft Support
    accessed: 2026-12-23
  - title: Keyboard shortcuts in Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Microsoft Support
    accessed: 2026-12-23
  - title: Windows 11 keeps automatically adding a "ghost" keyboard layout based on my region
    url: https://learn.microsoft.com/en-us/answers/questions/5849198/windows-11-keeps-automatically-adding-a-ghost-keyb
    publisher: Microsoft Q&A
    accessed: 2026-12-23
  - title: Write in another language on Mac
    url: https://support.apple.com/guide/mac-help/write-in-another-language-on-mac-mchlp1406/mac
    publisher: Apple Support
    accessed: 2026-12-23
  - title: Use alternative keyboard layouts
    url: https://help.gnome.org/users/gnome-help/stable/keyboard-layouts.html.en
    publisher: GNOME Help
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related_terms:
  - keyboard-layout
  - qwerty
  - azerty
  - qwertz
related:
  - article:how-to-make-a-custom-keyboard-layout
  - article:how-to-type-french-on-a-keyboard
keywords:
  - keyboard keeps switching layout
  - windows 11 keeps switching keyboard layout
  - keyboard typing wrong characters
pages:
  - ergopti-installation
---

The keyboard itself is rarely at fault. It sends the same signals as before; the computer reads them
with another [layout](term:keyboard-layout). A shortcut pressed by accident is enough.

## How do you get the right layout back now?

- **Windows:** hold the Windows key and press Space until the right layout is highlighted.
- **Mac:** press Control + Space. It returns to the last input source used.
- **Linux with GNOME:** press Super + Space. Super is the key with the Windows logo.

If a password is refused, check the layout before you type it again. The letters are hidden, so a
wrong layout looks exactly like a wrong password.

## Which layout is active right now?

Press these keys of a US keyboard in an empty note, then find the line that matches.

| Active layout | Q key                                   | Y key                                   | M key                                   | ; key                                        | Shift + 2                                  |
| ------------- | --------------------------------------- | --------------------------------------- | --------------------------------------- | -------------------------------------------- | ------------------------------------------ |
| US QWERTY     | {{data:typed.qwerty.KeyQ.base}}         | {{data:typed.qwerty.KeyY.base}}         | {{data:typed.qwerty.KeyM.base}}         | {{data:typed.qwerty.Semicolon.base}}         | {{data:typed.qwerty.Digit2.shift}}         |
| Spanish       | {{data:typed.qwerty_spanish.KeyQ.base}} | {{data:typed.qwerty_spanish.KeyY.base}} | {{data:typed.qwerty_spanish.KeyM.base}} | {{data:typed.qwerty_spanish.Semicolon.base}} | {{data:typed.qwerty_spanish.Digit2.shift}} |
| German QWERTZ | {{data:typed.qwertz.KeyQ.base}}         | {{data:typed.qwertz.KeyY.base}}         | {{data:typed.qwertz.KeyM.base}}         | {{data:typed.qwertz.Semicolon.base}}         | {{data:typed.qwertz.Digit2.shift}}         |
| French AZERTY | {{data:typed.azerty.KeyQ.base}}         | {{data:typed.azerty.KeyY.base}}         | {{data:typed.azerty.KeyM.base}}         | {{data:typed.azerty.Semicolon.base}}         | {{data:typed.azerty.Digit2.shift}}         |

Are all the letters right, with only " and @ trading places? That is the UK layout.

This is what a US keyboard does while the computer follows French AZERTY:

::figure{name="changes" printed="qwerty" active="azerty"}

No line matches and one key alone is wrong? Then the layout is probably not the cause. Look for a
remapping program or a damaged key instead.

## Why does Windows change the layout?

Three causes explain most cases.

1. **A shortcut.** Windows + Space moves to the next layout. Alt + Shift does the same between two languages,
   and Ctrl + Shift between two layouts of one language. Those keys are easy to hit while selecting text.
2. **A language that brought its own keyboard.** Microsoft notes that changing the display language
   can change the keyboard layout too, sign-in screen included.
3. **A layout nobody added.** On Microsoft's own forum, people report layouts that come back after
   being removed. The thread we read had no accepted answer in December 2026.

## How do you stop Windows from changing it?

Keep a single layout, and no shortcut has anything to switch to.

1. Open **Settings > Time & language > Language & region**.
2. Click the three dots beside your language, then **Language options**.
3. Under **Keyboards**, click the three dots beside the layout you do not use, then **Remove**.
4. Do the same for each other language in the list.

A grayed-out **Remove** button means this is the only layout of that language.

Does the unwanted layout show up with Windows + Space, but not in this list? In the forum thread, the
person who asked could make it go away by adding it, then removing it. For some people it came back
later, so treat this as a relief rather than a cure.

## How do you stop it on a Mac?

Open **System Settings > Keyboard**. Under **Text Input**, click **Edit** and remove the input source
you do not need. On the same Keyboard page, look at what the Globe or Fn key does: it can be set to
**Change Input Source**, and a single tap is then enough to switch.

## How do you stop it on Linux?

With GNOME, open **Settings > Keyboard** and remove the extra line under **Input Sources**. The menu
of that section also decides whether every window shares one layout. If each window keeps its own, the
layout seems to change when you only changed windows.

## What if you need two layouts?

Keep both, and make the switch visible. Windows shows the active layout beside the clock, and the Mac
shows it in the menu bar once a second input source exists. A glance there is quicker than a line of
wrong letters.

If one of the two is [Ergopti](page:ergopti-installation), the same advice applies: once installed, it
is one more layout in the same list.
