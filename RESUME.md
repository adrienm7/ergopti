# RESUME: computer_widgets

State: the widgets of the computers are finished on dev 2b7effe7ee; the joiner deletes this file.

- Live check on a real Windows, then in one other language: `node tools/maintainer/windows-live-checks.cjs --keep --strict --only private-windows-chrome,private-windows-edge`. Once green, remove the sentence that says the private windows of Chrome are not always recognized (21 languages, privacy pages, features).
- Place the guide of the widgets (written, in English and in French) once the format of `feature_guides` is on dev.
- `ui_themes`: one package `packages/services/themes`, after the next push of `ios-boards-rest`. A draft (colors, scales, text format, in Lua) exists outside the repository.
- Then the own widgets of a person, the other widgets of the phones and the shared composed widget.
- To try on a real Mac: dragging, right click, several screens, private windows. To try on a real Windows: a shared screen, a presentation, the fonts, backup and reset. To try on a real Linux: GNOME and KDE under Wayland, Chrome with Orca.
- The memory of each widget is measured on Linux only.
- Seen and left alone: the count of the characters per application leaves Backspaces out on Linux only; Linux turns the statistics on without the warning of the two others.
- `test-svelte-site-behaviour` (a dead key of the drawn keyboard) was already red on dev 3d4f65a5b8.
