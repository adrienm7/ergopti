<!-- packages/layout/generator/README.md -->

# @ergopti/generator

Turns a keyboard layout into the files each system installs: the Windows KLC
and keyboard layout DLLs, and the generators of the other formats as they join.

## Purpose

The generator writes what an operating system installs from a layout:

- Windows: the KLC generator (`.keylayout` to MSKLC file and keyboard DLL
  sources) and the DLL writer, which builds the x86, x64, ARM64 and WOW64
  images and their installer on any OS (`src/common/`);
- macOS: the Python generator that turns a KbdEdit export into the corrected
  ISO, ANSI, Plus and Plus Plus `.keylayout` files and their `.bundle`
  (`src/macos/`), with its shared Python helpers (`src/common/utilities/`).
- Linux: the Python converter from a `.keylayout` to the XKB symbols, types
  and XCompose files, with the conversion data the Linux app ships
  (`src/linux/xkb_generation/`). It writes the version folders of
  `@ergopti/layouts` (`catalog/platforms/linux/`), which the app's XKB
  installer (`ergopti.linux.xkb_installation`) installs.

The layout data lives in `@ergopti/layouts`, the source format in
`@ergopti/format`. The browser model's target compilers join in a later step
(restructure plan section 9.8).

## Public API

The public entry is `src/common/index.js`. It exports `windowsKeyboardLayout`
(`buildModel`, `generate`, `encodeKlc` and the rest) and `kbdDll`, one object
per DLL writer module (`klc`, `model`, `source`, `peWriter`, `build`,
`installer`, `reader`, `compare` and the rest). No module reads a repository
file: `kbdDll.source.toSource` and `fromSource` take the physical-key registry
as `physicalKeys`. In this repository, `tools/lib/generator.cjs` binds them.
The layout editor page bundles the same files through its codegen, so they
require only each other.

The macOS generator is `src/macos/generate_keylayouts.py`: its `main()` takes
the KbdEdit export folder and the bundle output folder. In this repository,
`python3 tools/build/generate_macos_keylayouts.py` passes the exports of
`@ergopti/layouts` and the bundle folder the site links.

## Data

None. The tables it reads (the physical-key registry, the layout defaults) are
passed in by the caller.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/generator
```

`tests/common/unit/` checks the package alone: the source converter refuses a
call without the physical-key registry, and every module loads with no
repository file. The full checks (DLL bytes, KLC tables, round trips) are the
repository's gates, such as `node tools/test/test-kbd-dll.cjs` and
`node tools/test/test-windows-keyboard-layout-codegen.cjs`.

## How to add…

- How to change what the Windows DLL holds: edit `src/common/kbd-dll/model.cjs`
  and `emit-c.cjs`, then run `npm run codegen:layout-editor-kbd-dll:js` so the
  editor page writes the same bytes.
- How to change the macOS output: edit `src/macos/keylayout_generation/`, then
  run `python3 tools/build/generate_macos_keylayouts.py`, which checks every
  file it writes with `src/macos/keylayout_generation/tests/` and rewrites the
  bundle (each run draws new keyboard ids).
- How to change the KLC output: edit `src/common/windows-keyboard-layout.cjs`,
  then run `npm run codegen:windows-keyboard-layout`.
