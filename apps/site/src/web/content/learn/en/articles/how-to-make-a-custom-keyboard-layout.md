---
type: article
slug: how-to-make-a-custom-keyboard-layout
locale: en
title: How do you make a custom keyboard layout?
summary: "Each system stores layouts in its own format. Windows uses a layout DLL, often built from a KLC file. macOS uses a .keylayout XML file, and Linux uses XKB symbols files. You can also remap keys with a program like AutoHotkey or kanata, or in the keyboard's own firmware with QMK or ZMK."
description: 'Create a custom keyboard layout on Windows, macOS and Linux: KLC and MSKLC, .keylayout and Ukelele, XKB, remapping tools and QMK or ZMK firmware.'
sources:
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: Microsoft Keyboard Layout Creator (MSKLC) Version 1.4
    url: https://www.microsoft.com/en-us/download/details.aspx?id=102134
    publisher: Microsoft
    accessed: 2026-12-22
  - title: Dead keys are not intuitive (Michael S. Kaplan, 17 December 2004)
    url: https://archives.miloush.net/michkap/archive/2004/12/17/323257.html
    publisher: Sorting It All Out (archive)
    accessed: 2026-12-22
  - title: 'Technical Note TN2056: Installing and Using Custom Keyboard Layouts'
    url: https://developer.apple.com/library/archive/technotes/tn2056/_index.html
    publisher: Apple Developer
    accessed: 2026-12-22
  - title: Ukelele
    url: https://software.sil.org/ukelele/
    publisher: SIL International
    accessed: 2026-12-22
  - title: Use input sources to type in other languages on Mac
    url: https://support.apple.com/guide/mac-help/use-input-sources-to-type-in-other-languages-mchlp1406/mac
    publisher: Apple Support
    accessed: 2026-12-21
  - title: XKeyboardConfig
    url: https://www.freedesktop.org/wiki/Software/XKeyboardConfig/
    publisher: freedesktop.org
    accessed: 2026-12-21
  - title: libxkbcommon
    url: https://xkbcommon.org/
    publisher: xkbcommon
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1.html
    publisher: xkbcommon
    accessed: 2026-12-21
  - title: setxkbmap(1)
    url: https://www.x.org/archive/current/doc/man/man1/setxkbmap.1.xhtml
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: Remapping Keys (AutoHotkey v2)
    url: https://www.autohotkey.com/docs/v2/misc/Remap.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Karabiner-Elements
    url: https://karabiner-elements.pqrs.org/
    publisher: pqrs.org
    accessed: 2026-12-21
  - title: Kanata README
    url: https://raw.githubusercontent.com/jtroo/kanata/main/README.md
    publisher: jtroo/kanata on GitHub
    accessed: 2026-12-21
  - title: keyd README
    url: https://raw.githubusercontent.com/rvaiya/keyd/master/README.md
    publisher: rvaiya/keyd on GitHub
    accessed: 2026-12-22
  - title: QMK Firmware documentation
    url: https://docs.qmk.fm/
    publisher: QMK
    accessed: 2026-12-21
  - title: ZMK Firmware
    url: https://zmk.dev/
    publisher: ZMK
    accessed: 2026-12-21
  - title: 'Utility Spotlight: Tweak Your Keyboard (MSKLC Build DLL and Setup Package)'
    url: https://technet.microsoft.com/magazine/hh967419.aspx
    publisher: Microsoft TechNet Magazine
    accessed: 2026-12-22
  - title: sway-input(5) manual source
    url: https://raw.githubusercontent.com/swaywm/sway/master/sway/sway-input.5.scd
    publisher: Sway on GitHub
    accessed: 2026-12-22
  - title: Hyprland example configuration
    url: https://raw.githubusercontent.com/hyprwm/Hyprland/main/example/hyprland.lua
    publisher: Hyprland on GitHub
    accessed: 2026-12-22
  - title: Use alternative keyboard layouts (GNOME Help)
    url: https://help.gnome.org/users/gnome-help/stable/keyboard-layouts.html
    publisher: GNOME
    accessed: 2026-12-22
  - title: The KDE Keyboard Control Module
    url: https://docs.kde.org/stable_kf6/en/plasma-desktop/kcontrol/keyboard/index.html
    publisher: KDE
    accessed: 2026-12-22
  - title: Unicode (QMK)
    url: https://docs.qmk.fm/features/unicode
    publisher: QMK
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - keyboard-layout
  - klc-file
  - msklc
  - keylayout-file
  - ukelele
  - xkb
  - key-remapping
  - scancode
  - virtual-key-code
  - autohotkey
  - kanata
  - qmk
related:
  - article:how-to-type-french-on-a-keyboard
  - article:what-are-keyboard-layers
  - article:what-are-ortholinear-and-split-keyboards
keywords:
  - create a custom keyboard layout Windows
  - create a custom keyboard layout Mac
  - create a custom keyboard layout Linux
  - keyboard layout editor
  - KLC file
  - keylayout file
  - xkb custom layout
  - MSKLC alternative
pages:
  - lab
  - ergopti-installation
  - ergoptia
---

To make a custom keyboard layout, you describe which character each key types, then install that
description on your system. Windows uses a layout DLL, usually built from a KLC file. macOS reads a
.keylayout XML file. Linux reads XKB symbols files. Remapping programs and keyboard firmware are two
other ways.

## What happens when you press a key?

A keyboard does not send letters. It sends a number for the physical key, called a
[scancode](term:scancode). Microsoft's documentation describes the steps on Windows: the keyboard
driver turns the scan code into a [virtual-key code](term:virtual-key-code), and the keyboard layout
then decides which character it produces, "taking into account the state of the Shift and Caps Lock
keys". macOS and Linux follow the same idea with their own names: a key code, then a
[keysym](term:keysym) or character.

So a [keyboard layout](term:keyboard-layout) is a table: for each key and each
[shift level](term:shift-level) (plain, Shift, [AltGr](term:altgr), Shift + AltGr), one character or
one [dead key](term:dead-key). Change the table, and the same keyboard types different letters.

::demo{name="keycode-inspector"}

There are three places where you can change that table:

| Where                 | Examples                            | Works without extra software running? | Follows the keyboard to another computer?   |
| --------------------- | ----------------------------------- | ------------------------------------- | ------------------------------------------- |
| The operating system  | KLC/DLL, .keylayout, XKB            | Yes                                   | No                                          |
| A remapping program   | AutoHotkey, Karabiner, kanata, keyd | No, the program must run              | No                                          |
| The keyboard firmware | QMK, ZMK                            | Yes                                   | Yes, but it sends key codes, not characters |

## How do you create a custom keyboard layout on Windows?

A Windows layout is a small DLL in the system folder. You rarely write it by hand. Instead you
describe the layout in a text file and let a tool compile it.

### The KLC file and MSKLC

The classic tool is Microsoft's [Keyboard Layout Creator](term:msklc) (MSKLC). It saves a
[KLC file](term:klc-file), a plain text description of keys, levels and dead keys, and builds the
DLL with a setup package. The current download is version 1.4. Its page lists Windows 10, XP, 2000 and
Server 2003 as supported systems, which shows how old the tool is.

Its main limits:

1. **Age.** Its download page lists only Windows 10 and older systems.
2. **Chained dead keys.** Windows can chain dead keys, where one dead key leads to another.
   Michael S. Kaplan wrote on his blog Sorting It All Out, in 2004, that "this feature is not
   currently supported by MSKLC".

### Other Windows tools

Commercial editors such as KbdEdit go further than MSKLC. Ergopti's Windows installer is currently
built with KbdEdit, as its [installation page](page:ergopti-installation) says. The Ergopti
repository also has its own compiler: it reads a KLC file and writes the layout DLL for 32-bit,
64-bit, ARM64 and the 32-bit copy that 64-bit Windows keeps, without MSKLC, the Windows Driver Kit
or KbdEdit. It then reads every image back to check it against the layout.

After installing, add the layout in **Settings > Time & language > Language & region**, under your
language's options.

## How do you create a custom keyboard layout on a Mac?

macOS reads [.keylayout files](term:keylayout-file). Apple's technical note TN2056 describes the
format: a "valid text XML file" with the `.keylayout` extension, whose top element is `<keyboard>`.
Each key code maps to an output, roughly like this:

```xml
<key code="0" output="a"/>
```

### Where the file goes

TN2056 lists the folders: `/Library/Keyboard Layouts/` for every user of the Mac, or
`~/Library/Keyboard Layouts/` for you alone. Several layouts and their icons can travel together in
a `.bundle` folder, which also allows translated names. The note says you must log out and in again
before the layout appears. TN2056 is archived (last revised in 2009). The format it describes is
still the one that Ukelele, below, saves for current macOS versions.

Then open **System Settings > Keyboard > Text Input > Edit**, click **+**, and pick your layout.
Custom layouts often appear under the language you declared, or under "Others".

### Ukelele

Editing XML by hand is error-prone. [Ukelele](term:ukelele), "a user-friendly Unicode Keyboard
Layout Editor for macOS" by John Brownie of SIL, lets you drag characters onto a keyboard drawing
and saves the .keylayout for you. It is free, and its latest version works with macOS 12 and later.

## How do you create a custom keyboard layout on Linux?

Linux desktops use [XKB](term:xkb), the X Keyboard Extension. The layouts that ship with your system
come from the xkeyboard-config project. Each language has a symbols file. A variant lists keys and
their levels:

```text
xkb_symbols "myvariant" {
    include "fr(basic)"
    name[Group1] = "French (my variant)";
    key <AE02> { [ eacute, 2, asciitilde, Eacute ] };
};
```

Here `<AE02>` is the physical key two places right of the top-left key, and the four names are its
four levels. The xkbcommon documentation describes the full text format.

### X11 and Wayland

How you load a layout depends on your session:

- **X11 (Xorg).** `setxkbmap` "maps the keyboard to use the layout determined by the options
  specified on the command line", for example `setxkbmap fr myvariant`. The X server compiles the
  layout from `/usr/share/X11/xkb`.
- **Wayland.** Each compositor reads the keymap through libxkbcommon, "a library implementing the
  XKB specification". GNOME and KDE Plasma pick layouts in their settings. Compositors such as Sway
  or Hyprland take the layout name in their own configuration file.

Ergopti's Linux installer shows the trade-off clearly. Its recommended method puts the layout in
an extension folder, `/usr/share/xkeyboard-config.d/ergopti/`, without touching system files. That
needs libxkbcommon 1.13.0 or later, xkeyboard-config 2.45 or later, and a Wayland session, because
Xorg compiles layouts with its own tool and never reads that folder. Its legacy method edits
`/usr/share/X11/xkb/` directly, with a numbered backup of each file, and works with every version
and with X11.

The [Compose key](term:compose-key) file, `~/.XCompose`, is a separate table for multi-key
sequences, which Linux layouts often use for extra characters.

::demo{name="layout-format-viewer"}

## Can you remap keys without making a new layout?

Yes. A [key remapping](term:key-remapping) program catches key presses and sends others. It is
quicker to set up than a real layout, and it can do things layouts cannot, like
[tap-hold](term:tap-hold) keys and [layers](term:layer). The cost: the program must keep running,
and some programs or games see the original keys.

- **[AutoHotkey](term:autohotkey)** (Windows). One line such as `a::b` makes A act like B. Its
  documentation warns that this is "generally not as pure and effective as remapping directly via
  the Windows registry" and that the script must stay running.
- **[Karabiner-Elements](term:karabiner-elements)** (macOS), "a powerful and stable keyboard
  customizer for macOS". It is free.
- **[kanata](term:kanata)** (Windows, macOS, Linux), "a cross-platform software keyboard remapper"
  with layers, tap-hold and macros.
- **keyd** (Linux), a system-wide daemon that works at the kernel's input level (evdev and uinput),
  so it does not depend on X11 or Wayland.

[Ergoptia](page:ergoptia), the Ergopti app, takes this approach on top of the installed layout: it
adds tap-hold keys, layers and [hotstrings](term:hotstring) with AutoHotkey on Windows, Hammerspoon
on macOS and an evdev engine on Linux.

## Can you put the layout in the keyboard itself?

On programmable keyboards, yes. [QMK](term:qmk) and [ZMK](term:zmk) are open-source
[keyboard firmware](term:keyboard-firmware). You write a [keymap](term:keymap) and flash it to the
board. ZMK describes itself as "modern, open source keyboard firmware", "wireless first" and MIT
licensed.

Firmware has one big limit for languages like French. The keyboard still sends key codes, and the
computer's layout turns them into characters. So firmware can move keys and add layers, but to type
é you usually still need a system layout that has é, or a dead key on the computer side. QMK can
also send Unicode characters, but its documentation says each operating system then needs its own
setup, so it does not work on any computer you plug into. Our
article on [ortholinear and split keyboards](article:what-are-ortholinear-and-split-keyboards)
covers these boards.

## How does Ergopti publish its layout for three systems?

Ergopti keeps one source and generates each system's files from it:

| System  | What users install                                          | How it is built                                                        |
| ------- | ----------------------------------------------------------- | ---------------------------------------------------------------------- |
| Windows | An installer (`Ergopti_windows.exe`) that registers the DLL | KbdEdit today; the repository's own KLC and DLL generator is ready too |
| macOS   | A `.bundle` with ISO and ANSI `.keylayout` files            | A Python generator that writes and checks every `.keylayout`           |
| Linux   | XKB symbols, types and XCompose files, through a script     | A converter from the `.keylayout` to XKB                               |

The [installation page](page:ergopti-installation) has the steps for each system.

## Can you make your own layout in the browser?

Yes, with [Ergopti Lab](page:lab). Its editor opens a layout, lets you change keys and levels, and
saves the result as files. According to its design notes, it can download:

1. the layout source, as an Ergopti TOML file;
2. a `.keylayout` for each variant (ISO, ANSI), and on the site a macOS bundle as a ZIP;
3. the Linux XKB files as a ZIP (symbols, XCompose and types);
4. a Windows `.klc` file, once you set the Windows options (language tag, LCID and DLL name).

Files open with the browser's file picker and save as downloads, so nothing leaves your computer.
The XKB and KLC files are built by the same code as the repository's own tools. Before you install
anything, you can measure your layout with the [comparer](page:lab-compare).

## What should you remember?

- A layout is a table from physical keys to characters, per shift level.
- Windows: KLC file compiled to a DLL; MSKLC still works but is old and cannot make chained dead
  keys.
- macOS: a .keylayout XML file in `Library/Keyboard Layouts`, easiest to build with Ukelele.
- Linux: XKB symbols files; loading differs between X11 and Wayland.
- Remappers (AutoHotkey, Karabiner-Elements, kanata, keyd) need to keep running; firmware (QMK,
  ZMK) moves keys but still relies on the computer's layout for characters.
- [Ergopti Lab](page:lab) can generate the files for all three systems from one source.
