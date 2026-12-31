# What X11 composes for the standard dead keys

`accents.json` is not a file of libX11: it holds what libX11's Compose table (`nls/en_US.UTF-8/Compose.pre`,
https://gitlab.freedesktop.org/xorg/lib/libx11) types for one standard dead key then one character, extracted on
2026-12-29 (Paris time) from the table Ubuntu's libx11-data 1.8.7 installs. The keypad keys are left out. Its notices are
in `LICENSE.txt`.

`tools/test/analyzer-formats/layout_formats.read_xkb.test.cjs` holds the analysis page's XKB reader to it.
