---
type: article
slug: how-to-create-an-extension
locale: en
title: How do you create an extension for Ergoptia?
summary: An extension is a folder with a manifest, files of hotstrings and, on macOS and Linux, a menu of your own. You copy it into the settings folder of Ergoptia, reload the app and turn it on in the menu.
description: Write an Ergoptia extension with your own hotstrings and menu. The files to write, where to put the folder and how to try it on each system.
category: text-expansion
sources:
  - title: The example extension
    url: https://github.com/adrienm7/ergopti/tree/dev/apps/ergoptia/src/extensions/ergopti-demo
    publisher: Ergopti
    accessed: 2026-12-31
  - title: What Ergoptia reads in an extension
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/features/hotstrings/src/common/extensions.lua
    publisher: Ergopti
    accessed: 2026-12-31
last_reviewed: 2026-12-31
related_terms:
  - hotstring
  - snippet
  - magic-key
related:
  - article:what-is-a-hotstring
  - article:how-to-import-snippets
keywords:
  - ergoptia extension
  - create a hotstring pack
  - share hotstrings
pages:
  - ergoptia-hotstrings
---

An extension groups [hotstrings](term:hotstring) under one name. It is a plain
folder, so it can be copied, shared or kept with other files. The example of
this page is part of Ergoptia's source code. The app does not install it, and
its files are shown here as they are.

## What does each system offer?

| Part of the extension | Windows | macOS | Linux {{data:platforms.ergoptia.linux.badge}} |
| --------------------- | ------- | ----- | --------------------------------------------- |
| Hotstrings            | Yes     | Yes   | Yes                                           |
| A menu of its own     | Not yet | Yes   | Yes                                           |

On Windows the menus are part of the app when it is built, so the app cannot
add one from a folder. The hotstrings of the extension work all the same.

## Which files does an extension hold?

- `manifest.toml` gives the name of the extension.
- `hotstrings` is a folder with one `.toml` file per group of hotstrings.
- `shortcuts/menu.lua` adds a menu. It is optional.

The name of the folder identifies the extension. Lowercase letters, digits and
hyphens are safe in the names of the folder and of the hotstring files. A dot or a
colon is refused: it leaves out the file, or the whole extension when it is in the
name of the folder.

## What goes in the manifest?

The menu shows the text of `name`. The other lines are for people who read the
file.

::file{name="extension-manifest"}

## How do you write a file of hotstrings?

Each line gives what is typed, then what replaces it. The lines are grouped in
sections, which can be turned on one by one. The `_meta` part gives the texts of
the menu, the color of the preview, the order of the sections and `delay`, the
seconds allowed between two keys.

::file{name="extension-hotstrings"}

- `output` is the text that is written.
- `is_word` set to `true` waits for a whole word, so that the middle of another
  word changes nothing.
- `auto_expand` set to `true` writes the text at once. With `false`, a space or a
  punctuation mark is needed first.
- `is_case_sensitive` set to `true` tells capitals from small letters.
- `final_result` set to `true` keeps the written text from starting another
  hotstring.

The ★ stands for the [magic key](term:magic-key) chosen in the Hotstrings menu.
It is not required: any characters can start a hotstring.

## How do you add a menu on macOS and Linux?

This file runs when Ergoptia builds its menu. Each `add_item` adds one row, with a
title and what a click does. The rows appear under the name of the extension in
the Shortcuts menu.

::file{name="extension-menu"}

This file is a program and runs with the rights of the app. An extension from
someone else deserves a look before it is installed.

## Where does the folder go?

1. In the Configuration menu, open the row about paths. It shows the settings
   folder.
2. In the settings folder, create a folder named `extensions`.
3. Copy the folder of the extension there, for example
   `extensions/my-words/manifest.toml`.
4. Reload Ergoptia from its menu.

An update of Ergoptia never touches this folder.

## How do you turn it on and try it?

A new extension is off.

1. Open the Hotstrings menu. The extension has a submenu under "Extensions".
2. Turn everything on with the row at the top of that submenu. On Windows, each
   group of hotstrings has this row.
3. Type `helo★` in any text field. `Hello, world!` replaces it.

## What if nothing happens?

- The extension is not in the menu: check that its folder is directly inside
  `extensions`, then reload Ergoptia.
- A group is missing: the name of its file may hold a dot, or a line may be badly
  written. The log says why.
- The menu is there but nothing is written: check that the group and its sections
  are on.
