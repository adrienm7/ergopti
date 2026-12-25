# Keyboard-layout registry

This folder is the catalogue of keyboard layouts ErgoptiPlus can install or
emulate. The drivers download `index.json` and the chosen `.keylayout` straight
from this folder of the repository (the URL template, branch and folder are
declared once in `packages/layout/layouts/src/common/data/defaults.json`).

## Contents

```
<id>/<id>.keylayout   the layout itself, a macOS keyboard layout file
<id>/meta.toml        name, family, version, author, licence, homepage, languages,
                      variants, source_url, platforms, keycode_convention
<id>/LICENSE          the licence text, required when it is not MIT
<id>/sources/*.toml   the layout written in the Ergopti source format, when it
                      has one; tools/test/test-layout-sources.cjs proves it
                      builds the same .keylayout
index.json            generated catalogue: id, checksum, size, licence, ...
```

One layout is one `.keylayout`, and that file is what every driver reads; a
`sources/` file is the editable form it was built from. Nothing derived from
the `.keylayout` is stored here:

- macOS installs the `.keylayout` as it is, in `~/Library/Keyboard Layouts`,
  and adds it to the enabled input sources
  (`packages/layout/layouts/src/macos/engine/registry/registry.lua`). The app ships this folder, so
  its layouts install offline;
- Windows (AutoHotkey) parses the `.keylayout` when the layout is loaded or
  changed and emulates it; there is no Windows version of a layout. The
  emulated layout is `[layout] emulated_layout` in `config.toml` (a registry
  id, empty for none), installed with the layout manager: its verified copy
  stays in `<configuration folder>/layouts/` with the entry it was verified
  against (`installed.json`, `packages/layout/layouts/src/windows/engine/keylayout/catalogue.ahk`),
  and the boot installs it when it is missing. The Windows Ergopti
  emulation itself reads `ergopti.keylayout` and `ergopti_plus.keylayout`
  from the copy of this folder the driver ships
  (`packages/layout/layouts/src/windows/engine/registry/ergopti.ahk`), so editing an Ergopti
  file here changes what Windows types too;
- Linux converts the `.keylayout` to XKB symbols and an XCompose file on the
  device (`packages/layout/layouts/src/linux/engine/registry/registry.lua`), with the converter of
  `packages/layout/generator/src/linux/xkb_generation` that the Linux package ships, and
  installs them in the user XKB tree without sudo
  (`apps/ergoptia/src/linux/layouts/adapters/xkb_installation/user_layout_installer.py`); it needs
  python3 (3.8 or newer), like every Linux layout installer of this project.
  The package ships this folder, so its layouts install offline.

## The extension a layout carries

Each layout is also an extension in the existing format: the folder named by
`extension_source` (the layout's own folder by default) holds a
`manifest.toml` and may hold `hotstrings/*.toml` packs and
`shortcuts/menu.{ahk,lua}`. Installing a layout makes that content available
without enabling it. An optional manifest table describes the layout itself:

```toml
# A hotstrings file that supplies rules of a bundled category which only make
# sense on this layout's geometry. The rules keep their historical category,
# feature section and common priority tier, so existing preferences still
# address them; without `sections` the file replaces the whole category.
[extension.hotstring_bindings.repeatcorrections]
category = "magickey"
feature_section = "hotstrings.magic_key"
sections = ["repeat_corrections"]
source = "common"
```

The Ergopti extension (`ergopti/`) binds its SFB reduction, rolls and repeat
corrections this way. A layout's extension is installed when the layout
manager commits it (its generation under the configuration folder); the
Ergopti family's extension also counts as installed wherever a driver ships
this folder, because every driver types Ergopti from the shipped copy without
an installation record. The shipped copy follows the installed generations in
the discovery order, and the user's own `extensions` folder still overrides it.

The index builder refuses a manifest the driver scanners would refuse, so a
published layout can never make the drivers reject their extension catalogue.

## Adding a layout

Adding a layout is a data-only change:

1. Create `<id>/` (a lowercase letter, then lowercase letters, digits and `_`)
   and put the layout in it as `<id>.keylayout`. A third-party layout is
   vendored unmodified: record the digest its upstream release publishes as
   `source_sha256`.
2. Write `<id>/meta.toml`. `family` groups the layout with its variants;
   the Ergopti-only features and hotstrings apply only to the family named
   `registry.ergopti_family` in the shared defaults. `keycode_convention`
   says how the file numbers the two keys whose macOS codes differ between
   Apple ISO and ANSI keyboards: `iso` when code 10 is the key left of 1
   (Ergopti), `ansi` when code 50 is (layouts generated by Kalamine, such as
   Ergo-L). The optional `geometry` (`iso` or `ansi`) names the board a
   layout is made for when its family ships one layout per board (Ergopti and
   Ergopti ANSI): the Studio's Comparer ticks by default the variant of the
   chosen keyboard's geometry.
3. Ship the licence text next to the layout unless it is MIT, and credit the
   author in `author`.
4. Run `npm run build:layouts-index` and commit the folder with `index.json`.

`npm run test:layouts-registry` checks the schema, the checksums, the vendored
digests and that `index.json` is in sync.
