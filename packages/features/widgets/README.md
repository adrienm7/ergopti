<!-- packages/features/widgets/README.md -->

# @ergopti/widgets

The widgets of the desktop: what each shows, how it is drawn and placed, their
page and their menu, written once for the three computers.

## Purpose

A widget is a small drawing that stays on the desktop. Some show figures of the
typing statistics, others need none, such as the letters of the active layout: the
statistics are one source among others. This package decides which widgets there
are, what is read for them and when, how each is drawn, where it stands and what
its settings and its menu do. A system only gives its windows, its screens and its
sources.

A user without a widget pays for one read of the file that keeps them: no window,
no timer and no engine until a widget exists or their page opens. A widget that
needs no statistics never asks for them and never loads them.

The widgets are kept in a file of their own, with what belongs to the computer:
their places say nothing on another one, so they are not in the settings. The backup of
the configuration holds them, and a reset takes them away.

The drivers load these files from the app tree, under their `widgets/` folder: each
is a generated mount of this package (manifest/paths.json `mounts`). Edit the files
here, never a mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

- `src/common/widget_desk.lua` (macOS and Linux) and
  `src/windows/engine/widget_desk.ahk`: the desk that holds the widgets. A driver
  gives it the ports `[desk]` of `widgets.toml` lists; one that is missing is
  refused at the start.
- `src/common/widget_service.lua`: starts the desk at the first widget, and
  `widget_menu.lua` holds what the rows of the menu do.
- `src/<system>/adapters/widget_surface`: a window without a frame, under the
  others or above them, which never takes the keyboard.
- `src/<system>/ui/`: the driver's side of the desk, of the page and of the menu.

## The engine and its AutoHotkey copy

The other files of `src/common/` are written in a small part of Lua that
`tools/codegen/widgets/codegen-widgets.cjs` turns into AutoHotkey, in
`_generated/`. `widget_host` is the only one written twice. The three systems replay
the same cases, `tests/common/unit/widget_vectors.json` and
`widget_desk_vectors.json`.

## Data

`catalog/common/widgets.toml` lists the widgets, their sizes, periods, goals and
colors, the programs known to share the screen, and the space between two widgets.

## Tests

`tests/<system>/unit/` replays the cases and drives the desk with fake windows, in
the suite of each driver. `npm run test:ui-pages-behaviour` runs the page.

## How to add…

- A widget: a `[[widget]]` in `widgets.toml` with its theme, its drawing and what is
  read for it, its name in the page's texts, then its cases in
  `widget_vectors.json`. Every system has it once `npm run gen` ran.
- A drawing: a function of `src/common/widget_charts.lua` or of a file beside it,
  called by `widget_drawing.lua`.
- A setting: a field of `widget_board.lua`, its choices in `widget_choices.lua`,
  then its row in the page.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Rainmeter](https://www.rainmeter.net/)**, compared with Rainmeter 5.0.3 on 2026-12-31 (Windows; open-source, free).
  - Does better: Its community shares many skins, and anyone can write one.
  - Deliberate difference: It runs on Windows only; our widgets are the same on the three systems.
  - Deliberate difference: Our widgets are chosen and set with the mouse or the keyboard, without a file to write.
- **[Übersicht](https://github.com/felixhageloh/uebersicht)**, compared with Übersicht 1.6.82 on 2026-12-31 (macOS; open-source, free).
  - Does better: A widget can show the output of any command.
  - Deliberate difference: It runs on macOS only, and a widget is a program; ours only draw what the app already knows.
- **[Conky](https://conky.cc/)**, compared with Conky 1.27.3 on 2026-12-31 (Linux, macOS; open-source, free).
  - Does better: It watches the whole system, and draws whatever its Lua scripts ask.
  - Deliberate difference: It is set up in a file; our widgets are chosen in a gallery.

<!-- competitors:end -->
