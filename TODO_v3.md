<!-- TODO_v3.md -->

# After 2.0, up to 3.0

Not now: read this page only for work the maintainer asks for after 2.0. What 2.0 needs is in [TODO.md](TODO.md).

Decision and shape:
[maintainer decisions](docs/memory/maintainer-decisions.md#20-keeps-native-code-30-moves-the-engines-to-one-rust-core-2026-12-27).
Plan: `docs/plans/shared-core.md` (branch `shared-core-study`), [hotstrings](docs/plans/core-hotstrings.md),
[tap-hold](docs/plans/core-tap-hold.md), [layouts](docs/plans/shared-core-layouts.md).

- [ ] **Cover or remove `tools/prototypes`**: 224 places no check runs.
- [ ] **Engines in one Rust core,** in this order. The tested prototypes go under
      `packages/core/ergopti-core/src/common/`; each passes every shared case on a system before the copy there is
      deleted.
  - [ ] **Sums:** replace `Sum.java`, `Sum.swift` and the three ports of the computers; the emulator of the site
        through WebAssembly.
  - [ ] **Word engine,** then the reader of `next_word.bin`, mixed half and half with the counts, with its own
        download per language.
  - [ ] **Hotstrings** with typography, CapsWord, dates and personal information (branch `core-hotstrings`,
        `2dbb8cce`; 0.33 µs a key against 4.7 µs in Lua), then on both phones.
  - [ ] **Tap-hold** with home row, tap dance and one-shot keys (branch `core-tap-hold`). Karabiner keeps executing it
        on macOS, its rules generated from the core.
  - [ ] **Clipboard, emoji search and glide** (branch `core-clipboard`): replay `history_vectors.json`,
        `emoji_search_vectors.json` and `glide_vectors.json`. Clipboard patterns need lookbehind, a backreference and
        a named group: `fancy-regex` for the match and `regex` for a superset that finds where it can start took 4.6
        µs a text against 16.4 µs in Java. Convert Java's ASCII `\d` and `\w` first. No copied text in a log, a panic
        message or a cache.
  - [ ] **Layout formats and key mapping** (branch `core-layouts`, `tools/prototypes/shared-core/layouts`): casing,
        the phones' reading, the canonical `.keylayout` reader, emulation, then the writers. Casing tables come from
        `codegen-unicode-case.cjs`, never from the Rust toolchain.
- [ ] **The core in each application:** the NDK build in the APK (three ABIs, size measured with the maintainer), a
      static library in the iOS keyboard, LuaJIT FFI on Linux, a universal signed Lua module on macOS, DllCall on
      Windows merged into the existing native DLL. Panics are caught at every exported function: the crate builds with
      `panic = "abort"` today. Before relying on it: the unsigned DLL on the maintainer's PC (antivirus), the module
      on a real Mac.
- [ ] **Mutation of the phones, once the engines are in Rust:** the core once, then the thin Java and Swift adapters that
      stay; `tools/mutation/run.cjs` reads neither language today.
- [ ] **When the Java tap-hold engine leaves for the core:** delete `tools/build/gen-tap-hold-android-data.cjs` and
      `apps/ergoptia/src/android/tools/tap-hold-cases.mjs` with it: they feed nothing else and have no mutation measure.
- [ ] **Hotstring editor:** suggest a trigger for a text in a non-Latin alphabet too (`hotstring_trigger_conflicts.js`), and
      let Stryker mutate `HotstringEditor.svelte` (`packages/features/hotstrings/web/stryker.config.mjs`).
- [ ] **3.0, everything in Rust, decided system by system on measures:** first a study of the Windows and Linux shells
      with one small prototype each. Java and Swift stay as thin entries on the phones.
- [ ] **Legacy Linux updater probes:** `tools/build/add-linux-legacy-update-probes.sh`, its call,
      `test-linux-legacy-update-probes.cjs` and the helpers of `tools/test/fixtures/linux-pre-move-ownership` let
      v1.0.9 and older update themselves. The Linux packages keep the folder name `_shared`, which the updaters of
      v1.0.10 to v1.2.0 require; it becomes `common` there too, and the probes go, once a release after 2.0.0 has been
      out for one full release cycle.
- [ ] **Ergoptia rename, macOS:** retire the `ErgoptiPlus.app.*` aliases, switch the appcast to `Ergoptia.app.tar.xz`
      and drop `macos_former` once two stable releases after 1.2.0 are out and 2027-02-12 has passed; 2.0.0 keeps
      them.
- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md)): after
      the maintainer's pass (`owned_runtime_wp9`), delete the shared mode and set the three macOS `follow_up` rows of
      `owned_runtimes.json` to done.
- [ ] **The open screen of a foldable iPhone, from edge to edge:** build the iOS app with the iOS 27.1 SDK once the build
      machine has it. With the SDK of iOS 26, [Apple](https://developer.apple.com/iphone-duo/prepare/) shows an app in
      the middle of that screen. Then see whether its fold areas (`reservedRegions`) work in a keyboard, and run the UI
      tests on that simulator.
- [ ] **The other Windows tests that read source.**
- [ ] **A web translation platform** (Weblate, for instance), on an account the maintainer opens; its pull requests
      pass the same locale gates.
- [ ] **Compiled-module cache on macOS,** to drop if a Mac measures less than 100 ms on its « Boot stage requires »
      lines. It also needs an authenticated cache, since Lua does not verify bytecode and any program of the user can
      write the folder.
- [ ] **Test runners:** key the ledger of `ahk-parallel` on the working tree; state the limits and the heading levels of the
      screen reader walk; have the Go relay and route-plan runners refuse a skipped test; find what depends on the order in
      `test_keyboard_layout_load_behaviour` under Wine.
- [ ] **Stickers with any background** cost too much on Android today, and nothing in size on iOS 17:
      [study](packages/features/touch-keyboard/docs/stickers.md). Look again if Android offers the cut itself.
