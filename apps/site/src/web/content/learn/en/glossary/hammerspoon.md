---
type: term
slug: hammerspoon
locale: en
title: Hammerspoon
term: Hammerspoon
aliases: [hs, Hammerspoon 2]
category: operating-systems
summary: Hammerspoon is a free automation tool for macOS that connects system features, including keyboard events, to scripts the user writes.
description: What Hammerspoon is, how it can intercept and send key events on macOS, and how the Ergoptia app uses it.
related_terms: [karabiner-elements, autohotkey, hotstring, key-remapping, tap-hold]
sources:
  - title: Hammerspoon
    url: https://www.hammerspoon.org/
    publisher: Hammerspoon
    accessed: 2026-12-21
  - title: Getting Started
    url: https://www.hammerspoon.org/go/
    publisher: Hammerspoon
    accessed: 2026-12-21
  - title: 'Hammerspoon docs: hs.eventtap'
    url: https://www.hammerspoon.org/docs/hs.eventtap.html
    publisher: Hammerspoon
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Hammerspoon is mostly a bridge. Its modules expose pieces of macOS, such as
windows, the clipboard or the keyboard, to a scripting language. The original
Hammerspoon, now called Hammerspoon 1, runs Lua scripts from
`~/.hammerspoon/init.lua`. Its site now also presents Hammerspoon 2, a
rewrite scripted in JavaScript, which was still in beta and required macOS 27
or later when this page was reviewed. The site says Hammerspoon 1 "isn't going
anywhere".

For typing, the key module is `hs.eventtap`. Its documentation says it can
"tap into input events (mouse, keyboard, trackpad) for observation and
possibly overriding them", and send keyboard events. With it, a script can
build [hotstrings](term:hotstring), [tap-hold](term:tap-hold) keys or
[layers](term:layer).

The Ergoptia app's macOS driver is written in Lua for Hammerspoon. It plays
the same role as the [AutoHotkey](term:autohotkey) driver on Windows. The
letters themselves still come from the installed
[.keylayout file](term:keylayout-file). See [Ergoptia](page:ergoptia).

For key remapping without writing code, many Mac users choose
[Karabiner-Elements](term:karabiner-elements) instead.
