<!-- docs/plans/shared-core.md -->

# Shared core: one source for data, one implementation for engines

Maintainer rule of 27 December 2026, 18:55 Paris: « En règle générale il faut
centraliser tout pour que cela fonctionne sur tous les OS sans problème de
parité. » This plan measures what is written several times today, makes the
data single-source first (started on this branch), and compares three ways to
have one implementation of each engine, with a prototype of the best one.
Study written on 27 December 2026, about 19:15 Paris, on branch
`shared-core-study` from `origin/dev` 54e57b0d.

## Decided (27 December 2026)

The maintainer chose one core in Rust for every engine (19:44 Paris). With the
coordination, the questions of section 7 are settled as follows:

1. Rust, behind a C interface.
2. The word engine is the core's next migration after the sums. The Lua and
   AutoHotkey port of corrector-computers keeps its shared cases and its
   driver wiring behind an interface; the Rust word engine is written from the
   Java one against the same cases, then Android, iOS and the computers call it.
3. One Windows DLL.
4. The crate `ergopti_core`, in packages/core/ergopti-core.
5. Where the phones' sums differ, the more useful Swift rule wins (a tab is a
   space; the result's separator comes from the caller when the sum has none;
   a number beyond 38 digits gives no result), written into the shared cases.
6. Each library's size is measured, then held by a ratchet that only goes down.

The rule that forces it is skill `shared-first`, loaded by every agent: a
system folder holds adapters only.

## In short

- **What is duplicated.** Nine behaviors exist in two to five languages, about
  165,000 non-blank lines in all (inventory below). Five of them have no shared
  test vector on at least one system: the two phones are the least guarded.
- **Data first, certain.** Every setting default, list, text and rule table
  gets one source generated into each system, and a gate refuses a second
  copy. Started here with the phone setting defaults: Android now has the
  generated `Shared.Defaults`, and `test-phone-setting-defaults.cjs` refuses a
  new Java copy (50 copies left, held by a ratchet that only goes down).
- **Engines: a Rust core.** One Rust library, called from each system the way
  that system already calls native code: JNI on Android, a static library on
  iOS, a DLL through `DllCall` on Windows, a Lua C module on macOS (the bundle
  already ships one), LuaJIT FFI on Linux, WebAssembly on the site.
- **Proof.** The « = » sums engine was written once in Rust. The same 33
  vectors pass through LuaJIT FFI on Linux, a Lua 5.4 module, JNI on a JVM,
  WebAssembly in Node and AutoHotkey under Wine. The Android libraries build
  with the NDK. Each call takes 0.3 to 2.1 µs.
- **Decisions for the maintainer** are listed at the end. The most urgent one:
  the word engine is being ported to Lua and AutoHotkey right now, in session
  corrector-computers. If the Rust core is chosen, that port becomes the next
  migration instead.

## 1. What is written several times

`node tools/audit/shared-core-inventory.cjs --write` measures it from the
tracked tree (`docs/plans/shared-core/inventory.md`, catalogue
`tools/audit/shared-core/behaviors.json`). An app file that is a mount of a
package file is counted once.

| Behavior                                         |  Lines | Languages                        | No shared vector on                 |
| ------------------------------------------------ | -----: | -------------------------------- | ----------------------------------- |
| « = » sums and the hotstrings calculator         |    718 | Java, Swift, Lua, AutoHotkey     | Android, iOS                        |
| Word engine (correction, completion, prediction) | 11,656 | Java, Swift, Lua, AutoHotkey     | —                                   |
| Hotstrings (matching, expansion, undo)           | 84,111 | Java, Swift, Lua, AutoHotkey, JS | iOS (Android: automatic space only) |
| Tap-hold and home row                            | 19,686 | Lua, AutoHotkey, JS              | —                                   |
| Glide typing                                     |    403 | Java, Swift                      | Android, iOS                        |
| Emoji search                                     |  1,188 | Java, Swift, JS                  | all three                           |
| Clipboard history (phones)                       |  1,887 | Java, Swift                      | Android, iOS                        |
| Casing and sentence start                        |    408 | Swift, Lua, AutoHotkey           | —                                   |
| Layouts (loading, keymaps, rows)                 | 44,651 | Java, Swift, Lua, AutoHotkey, JS | Android, iOS                        |

Most of the hotstrings and layout lines are platform work (key hooks, text
injection, menus, files) that stays in each driver. Only the pure part moves to
a core: the matcher, the template evaluator, the decision tables.

Data written in more than one place, measured the same way:

- **Phone setting defaults.** `pages.json` holds 104 defaults. iOS reads them
  from the file, but Android typed 32 of them again as Java literals and 18
  through hand Java constants (`KeyboardView.SPACE`, `ROUND`). None disagrees
  today. But `captures` is read as `true` on one screen and as `false` on
  another (`Reglages.java` lines 521 and 1911), and `last` with two different
  defaults.
- **Texts.** 1,400 texts of sixteen characters or more are typed in two source
  files or more; 564 of them in two languages: AutoHotkey + Lua 516 (mostly log
  and error messages), Java + Swift 18 (French labels of the phone keyboards,
  « Supprimer le mot suivant », « Curseur à gauche »), and a few others.
- **Mounts.** 2,034 app files (61 MB) are tracked copies of package files.
  They are generated and guarded (`check-mount-edits.cjs`), so they are not a
  parity risk, but they double the size of every search.

The computer drivers already have strong single sources:
`config.schema.json` generates the config keys for the three drivers, the
keystats queries compile to two dialects, and `shared-literal-inventory.cjs`
ratchets the literals that macOS and Linux share. The phones had no such gate.

## 2. Data and rules: one source, generated, guarded (do first)

The rule for every setting id, default, range, text key, list and rule table:

1. It lives once, as data, in the module that owns it (`packages/*/catalog`,
   `config.schema.json`, `manifest.toml`, an i18n catalogue).
2. Each system gets it generated (`make-data.cjs` for Android, the iOS
   resources step, `codegen-config-keys.cjs` for the computers), or reads the
   file at run time (iOS settings, the Lua drivers).
3. A gate refuses a copy: a literal that disagrees fails at once, and the
   copies still left are a per-file ratchet that only goes down.

Done on this branch:

- `make-data.cjs` writes `Shared.Defaults`: one Java constant per default of
  `pages.json` (104), so Java can read `Shared.Defaults.CAPS` instead of typing
  `true`. It refuses two rows that give one id two defaults, or two ids that
  map to one Java name.
- `tools/test/test-phone-setting-defaults.cjs` (`npm run
test:phone-setting-defaults`, always run) refuses a Java default that
  disagrees with `pages.json`, a new copy, and a new setting read with two
  defaults. It first checks itself on a planted fixture. Baseline:
  `tools/lint/baselines/phone-setting-default-copies.json` (50 copies in 10
  files, plus `captures` and `last`).

Next, in this order (one small commit each, owner session in brackets):

1. Migrate the 50 Android copies to `Shared.Defaults`, file by file, and
   `--shrink` [keyboard-settings]. Give `captures` one default.
2. Move the 18 French labels that Java and Swift both type into the
   touch-keyboard catalogue, through skill `i18n` [keyboard-*].
3. Turn the two phones' sums tests into a shared vector file that both
   replay. The prototype's `sum_vectors.json` holds the union of the cases of
   `SumTest.java` and `SumTests.swift`. The two had already drifted: only Swift
   checks `2/3=` and the « . » separator [parity-to-phones].
4. Add shared vectors for glide, emoji search and clipboard history before any
   engine moves, so that a migration has something to pass.
5. Extend the Lua-and-AutoHotkey message census to a ratchet on the 516 shared
   messages (most belong in the closed log vocabulary or in i18n).

## 3. Engines: three ways to have one implementation

### The measurements

All figures come from the prototype (section 4) on this Linux container. Per
call is the time to sum « Il reste 100 - 37,5 = » from the host language,
crossing included.

| Path                                 | System it stands for | Vectors |     Per call |                                         Library size |
| ------------------------------------ | -------------------- | ------: | -----------: | ---------------------------------------------------: |
| Rust core, LuaJIT FFI                | Linux                |   33/33 | 0.32–0.52 µs |                                         330 KB `.so` |
| Rust core, Lua 5.4 C module          | macOS (Hammerspoon)  |   33/33 |      0.36 µs |                            330 KB (as a Rust module) |
| Rust core, JNI on the JVM            | Android              |   33/33 | 0.46–0.68 µs |            325 KB arm64, 352 KB x86_64, 235 KB armv7 |
| `Sum.java` today, same JVM           | Android              |   33/33 | 0.24–0.32 µs |                                                    — |
| Rust core, WebAssembly in Node       | site, emulator       |   33/33 | 0.71–0.76 µs |        48.5 KB (21 KB gzipped), starts in 0.6–2.6 ms |
| Rust core, `DllCall` under Wine      | Windows              |   33/33 |       2.1 µs |                                   883 KB DLL (mingw) |
| Option (b): `calc.lua` on LuaJIT     | Linux                |       — |       3.5 µs |                                              sources |
| Option (b): `calc.lua` on Lua 5.4    | macOS                |       — |       7.2 µs |                                              sources |
| Option (b): `calc.lua` on LuaJ 3.0.1 | Android              |       — |     24–26 µs | 354 KB jar, 92 ms to start a desktop JVM interpreter |

Notes on the figures:

- A keystroke budget is counted in milliseconds; every path above is far
  below it. For an engine as small as the sums, crossing JNI costs more than the
  work: pure Java is faster. The core wins on the heavier engines (word
  engine, matcher), where the work dominates.
- Option (b) times `calc.lua`, the existing Lua engine closest to the sums,
  because the sums have no Lua port. It parses a longer expression than the
  sums do, so compare the interpreters with each other, not with the Rust rows.
- The Windows DLL is built by mingw here. The repository's native DLL is built
  by MSVC (`ergopti_nav_owner.dll`, through the official builder). Its native
  call costs 3.4 µs from AutoHotkey (windows-ahk memory,
  `project-native-export-lookup-is-not-for-the-keystroke-path`), the same
  order as here. The address is taken once at start, never per call.
- A clean build of the sums crate takes 0.35 s per target. The toolchains cost
  much more: 100 to 180 MB per Rust target, and the NDK takes 2.0 GB on disk.
  The GitHub Ubuntu runners already have the NDK and rustup.
- Not measured here: running on a real Android device (no emulator in this
  container), the iOS and macOS link (they need Xcode; their static libraries
  do build here), MSVC, and memory per process (a few hundred KB of code;
  measure it on the field runs).

### (a) One core in Rust (or C), compiled for every system

| Concern               | Finding                                                                                                                                                                                                                                                                                                                                                                                                                              |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Speed                 | 0.3–2.1 µs per call, every system (above).                                                                                                                                                                                                                                                                                                                                                                                           |
| Size                  | 235–352 KB per Android ABI; 330 KB on Linux; 48 KB in WebAssembly; 883 KB for the mingw DLL (std included once, shared by every engine of the core).                                                                                                                                                                                                                                                                                 |
| Startup               | `dlopen` and WebAssembly instantiation are below 3 ms. Nothing is parsed at start.                                                                                                                                                                                                                                                                                                                                                   |
| Debugging             | Each system's native debugger. Release builds abort on a panic, so every operation is checked and an error is returned instead. A shared vector replayed through each binding catches mistakes in the glue code (the AutoHotkey run found a reserved variable name on its first try).                                                                                                                                                |
| Build                 | `cargo build --target` for each system. Android needs the NDK linker (already on the GitHub runners), iOS and macOS need Xcode (on the macOS runner, which builds the app already), Windows mingw or MSVC.                                                                                                                                                                                                                           |
| CI time               | The crate builds in under a second. Installing the targets with a cache costs about 20–40 s per lane. The current lanes take Android 253 s, iOS 308 s, the Windows build 229 s and the Linux packages 322 s (dev run of 27 December, 15:31 Paris).                                                                                                                                                                                   |
| Licenses              | Rust std is MIT or Apache-2.0, compatible with the repository's MIT. The prototype has no crate dependency.                                                                                                                                                                                                                                                                                                                          |
| App Store             | A static library linked into the app is compiled code shipped with the app: allowed (guideline 2.5.2 forbids code that is downloaded). The core is never downloaded.                                                                                                                                                                                                                                                                 |
| Signing, notarization | macOS: the dylib is signed and notarized with the bundle. The bundle already ships a signed Lua C module that Hammerspoon loads (`installed_physical_source.so`, `build_macos_app.sh`), so the path exists. It must be built universal (arm64 and x86_64, `lipo`). iOS: linked into the extension, signed with it. Android: `lib/<abi>/` in the APK, signed with the APK; the javac and d8 build of `build-apk.cjs` has to add them. |
| Windows antivirus     | One more unsigned PE in the bundle raises the reputation risk that `windows-exe-flagged-by-proxy.md` describes. Mitigate it: build through the same MSVC builder as `ergopti_nav_owner.dll`, reproducibly (`/Brepro`), with version metadata, listed in `windows-exe-av-surface.json`. Better still, put the core into the existing native DLL instead of adding a second one.                                                       |

Rust or C? C needs no new toolchain (MSVC, mingw and the NDK are there) and
matches `windows/platform/native`. But the cores are parsers and word engines
that read user text, and they run inside every keyboard process: memory safety,
128-bit integers, checked arithmetic and one `cargo` command per target weigh
more. Recommended: Rust, with the C ABI as the only boundary.

### (b) One core in Lua, run everywhere

- Windows: an embedded Lua DLL from AutoHotkey, then a second marshaling
  layer from AutoHotkey into Lua.
- Android: LuaJ (Lua 5.2 on the JVM) is 3.5 times slower than Lua 5.4 on this
  measure, and 7 times slower than LuaJIT. It starts in about 100 ms on a
  desktop JVM, which matters for a keyboard that the system kills and starts
  again often.
- iOS: an embedded Lua 5.4 interpreter with bundled scripts is allowed, but
  not LuaJIT's JIT, and every engine then runs interpreted.
- Dialects: the code must run on LuaJIT (5.1), LuaJ (5.2) and Lua 5.4 at once.
  The benchmark failed on LuaJ and LuaJIT at its first run because of `//`.
- Upside: the macOS and Linux drivers already share Lua (`_shared`), and the
  engines would stay debuggable as text.

Verdict: this is the slowest path on the two phones, and it adds an interpreter
to two systems that have none today. Rejected for engines. Shared Lua stays
right for the macOS and Linux driver logic.

### (c) Keep the ports, generate them from one description

The repository already does this where the description is data:
`config.schema.json` generates the config keys, `queries.sql` compiles to two
SQL dialects, `pages.json` generates Android's settings table. That is part 2,
and it should go further: decision tables (tap dance, the home row), key
catalogues, limits and texts.

For an engine (a parser, a word corrector, a glide matcher), the description
would have to be a programming language with five back ends, maintained by
hand. The prototype found two drifts between Java and Swift in one 130-line
engine. A tab inside a sum: `2+<tab>3=` gives nothing on Android, while the
Swift rules give 5. And Java's test lacked two of Swift's cases. A generator
would not have prevented either: only one implementation and shared vectors do.

Verdict: use (c) for data and rule tables, (a) for engines.

## 4. The proof: « = » sums

Files: the crate `packages/core/ergopti-core` (it began as a prototype under
`tools/`, moved there once the maintainer chose Rust).

- `src/common/`: the Rust crate (`ergopti_core`, no dependency). `lib.rs` is
  the engine and the C entry point
  `ergopti_sum(text, length, separator, out, capacity)`: UTF-8 in and out, no
  memory crossing the boundary. `decimal.rs` is the exact decimal
  arithmetic that matches Java's BigDecimal: exact sums and products, quotients
  to 16 digits rounded half to even, the result to 12 digits rounded half up.
- One adapter per system folder: `src/android/jni.rs` (the JNI entry, written
  against the JNI table, so Android needs no C glue), `src/linux/index.lua`
  (LuaJIT FFI), `src/macos/index.c` (Lua 5.4 module),
  `src/windows/index.ahk` (`DllCall`), `src/web/index.mjs` (WebAssembly).
- `tests/common/unit/`: the shared cases `sum_vectors.json` and the Rust test
  that replays them (`npm run test:ergopti-core`, a JS check that needs cargo).
- `tests/common/integration/`: one replay of the same cases through each
  adapter (LuaJIT FFI, Lua 5.4 module, JNI with `SumCore.java` timed against
  `Sum.java`, WebAssembly, AutoHotkey under Wine), the option (b) benchmark,
  and `run-bindings.sh`, which builds and replays everything and prints the
  figures: `NDK=<ndk> LUAJ=<luaj jar> bash
packages/core/ergopti-core/tests/common/integration/run-bindings.sh
--with-android`, plus `--with-wine` as a user that is not root.

Rules the core fixes for every system, where the two ports differed or could
differ:

- Spaces are Unicode white space except line breaks (Swift's rule). Android
  today ignores a sum that contains a tab.
- A number or an intermediate result beyond 38 digits gives no result. Java
  computes them exactly, Swift's Decimal stops at 38 digits. One vector should
  pin this once the maintainer agrees.
- The decimal separator of the result comes from the sum, else from the
  caller, as Swift does. Java reads the device locale itself.

Not done in the prototype: the APK does not carry the library yet, there is no
Swift caller, and no app code calls the core.

## 5. Migration order

Each step lands only with its shared vectors passing on every system it
reaches; each step replaces ports, never adds one.

1. **Data** (section 2): defaults, texts, lists, vectors for the unguarded
   behaviors. No native code. Start now.
2. **Core infrastructure**: the crate moves to `packages/core` (name to
   decide), with CI building it on the four runners and a size budget per
   library. The Android build packs `lib/<abi>/`, the iOS project links the
   static library, the macOS bundle signs the module, the Windows builder
   builds the DLL. No behavior moves yet.
3. **Sums** on both phones (they have no vector today), then on the computers
   when parity-to-computers brings the sums there: they call the core instead
   of a new Lua and AutoHotkey port.
4. **Word engine**: the largest gain. It exists in four languages
   (11,656 lines), and session corrector-computers is porting it again now.
   The core replaces the Java and Swift engines first (they have the
   `context.cases.json` and `learned_vectors.json` vectors), then the computers.
5. **Glide, emoji search**: phone-only today, small, and they reach the site's
   emulator through WebAssembly.
6. **The hotstrings matcher and template evaluator**: the pure matching core,
   with the 49 shared vector files. Injection, hooks and menus stay in each
   driver.
7. **Tap-hold decisions** last, if at all: on macOS they run in Karabiner
   rules, and on Linux they sit on the timing-critical input path. The
   decision table can still become data (option c).

## 6. Risks

- **A crash in the core takes the keyboard down** on every system at once.
  Every operation is checked, panics abort, and the vectors plus a fuzz target
  per entry point run in CI.
- **Toolchains in CI**: NDK, Rust targets and Xcode linking add 20–40 s per
  lane and a cache. A broken Rust release breaks every system at once: pin the
  toolchain (`rust-toolchain.toml`).
- **Windows antivirus reputation** of a new unsigned PE (see the table).
- **Hammerspoon library validation and notarization** for a new module:
  proven for one module already, to check again on a field run.
- **JNI glue**: the hand-written JNI table offsets are frozen by the
  specification, but a mistake there crashes. Prefer one reviewed binding
  module per system, tested by the vectors.
- **Concurrent sessions**: the phones' code changes daily. Each migration is
  one engine, in coordination with the owner session.

## 7. What the maintainer had to decide (decided: see the top)

1. Rust (recommended) or C for the core.
2. Whether to stop the Lua and AutoHotkey ports of the word engine
   (corrector-computers) in favor of the core, or let them land and replace
   them later.
3. One DLL on Windows: extend the existing hardened native DLL, or add
   `ergopti_core.dll` (MSVC builder either way).
4. The core's package name and place (`packages/core`?), and whether it is
   published.
5. The sums rules where the phones differ today: the tab, numbers beyond 38
   digits, and which separator to use.
6. A size budget per library (proposed: 512 KB per Android ABI, 1 MB per
   desktop library, 100 KB of WebAssembly).
