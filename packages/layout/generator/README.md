<!-- packages/layout/generator/README.md -->

# @ergopti/generator

Builds Windows keyboard layout DLLs on any system, without Microsoft Keyboard Layout Creator or a compiler.

- **From a `.klc`** to the four DLLs Windows wants: x86, WOW64, x64 and ARM64, which MSKLC cannot build.
- **Back again**: any layout DLL, yours or one shipped with Windows, becomes a layout you can read or change.
- **Checked**: a key, a ligature or a dead key that a DLL cannot hold is refused by its name, never dropped.
- **Reproducible**: the same layout gives the same bytes, on Linux, macOS and Windows.

It writes files in memory; installing a layout (the registry entry and the copy to `System32`) stays yours. With
`@ergopti/format`, the same layout is one TOML file for the three systems.

```sh
npm install @ergopti/generator
```

<!-- example -->

```js
import { buildDlls, readDll, readKlc } from '@ergopti/generator';

const layout = readKlc(`KBD\ttiny\t"Tiny"
COPYRIGHT\t"(c) 2027 Example"
COMPANY\t"Example"
LOCALENAME\t"en-US"
LOCALEID\t"00000409"
VERSION\t1.0

SHIFTSTATE

0\t//Column 4
1\t//Column 5 : Shft

LAYOUT\t\t;

10\tQ\t\t1\ta\tA
11\tW\t\t1\t00e9\t00c9

KEYNAME

01\tEsc

KEYNAME_EXT

1c\t"Num Enter"

DESCRIPTIONS

0409\tTiny

LANGUAGENAMES

0409\tEnglish (United States)

ENDKBD
`);

const dlls = buildDlls(layout);
console.log(Object.keys(dlls).join(' '));
console.log(String.fromCharCode(...dlls.arm64.slice(0, 2)));
console.log(JSON.stringify(readDll(dlls.x64)) === JSON.stringify(readDll(dlls.arm64)));
```

It prints:

```text
x86 wow64 x64 arm64
MZ
true
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The generator writes what an operating system installs from a layout:

- Windows: the KLC generator (`.keylayout` to MSKLC file and keyboard DLL
  sources) and the DLL writer, which builds the x86, x64, ARM64 and WOW64
  images and their installer on any OS (`src/common/`);
- macOS: the Python generator that turns a KbdEdit export into the corrected
  ISO, ANSI and Plus `.keylayout` files and their `.bundle`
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
as `physicalKeys`. In this repository, `tools/lib/layouts/generator.cjs` binds them.
The layout editor page bundles the same files through its codegen, so they
require only each other.

npm receives `src/node/index.js`: the Windows part, bound to a copy of the
registry (`readKlc`, `readDll`, `buildDlls`, `checkLayout`, `fromSource`,
`toSource`).

PyPI receives the Linux converter as `ergopti` (`pip install "ergopti[xkb]"`):
`pyproject.toml` names its files, `src/linux/xkb_package/` is its entry and
[docs/pypi.md](docs/pypi.md) its page.

The macOS generator is `src/macos/generate_keylayouts.py`: its `main()` takes
the KbdEdit export folder and the bundle output folder. In this repository,
`python3 tools/build/generators/generate_macos_keylayouts.py` passes the exports of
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
  run `python3 tools/build/generators/generate_macos_keylayouts.py`, which checks every
  file it writes with `src/macos/keylayout_generation/tests/` and rewrites the
  bundle (each run draws new keyboard ids).
- How to change the KLC output: edit `src/common/windows-keyboard-layout.cjs`,
  then run `npm run codegen:windows-keyboard-layout`.
