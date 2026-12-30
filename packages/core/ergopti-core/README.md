<!-- packages/core/ergopti-core/README.md -->

# @ergopti/ergopti-core

The one implementation of every engine the systems share, in Rust: the sums first, called by JNI, a static library, a DLL, a Lua module, LuaJIT FFI and WebAssembly.

## Purpose

The maintainer decided on 27 December 2026 that every engine is written once
(skill `shared-first`, `docs/plans/shared-core.md`). This crate,
`ergopti_core`, is that one implementation; each system calls it through a
thin adapter and keeps only its own input and output. Today it holds the
« = » sums: the result of what is written before « = », with exact decimals.
The word engine is its next migration. No driver calls it yet.

## Public API

The C interface of `src/common/lib.rs`, the same on every system:

- `ergopti_core_abi_version()`: the interface version an adapter checks first.
- `ergopti_sum(text, length, separator, out, capacity)`: UTF-8 in and out, no
  memory crosses the boundary. It returns the bytes written, or -1 (no sum),
  -2 (invalid input), -3 (buffer too small).

Each system's adapter wraps it:

- `src/linux/index.lua`: LuaJIT FFI, `require("index").open(path).sum(text, separator)`.
- `src/windows/index.ahk`: `ErgoptiCoreSums(DllPath).Sum(Text, Separator, &Found)`.
- `src/macos/index.c`: a Lua 5.4 C module for Hammerspoon, `require("ergopti_core").sum(text, separator)`.
- `src/android/jni.rs`: the JNI entry `keyboard.SumCore.of`, built with the `jni` feature.
- `src/web/index.mjs`: `await openSums(wasmBytes)`, then `sum(text, separator)`.

## Data

None. The shared cases are tests: `tests/common/unit/sum_vectors.json`.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:ergopti-core
```

`tests/common/unit/` holds the shared cases and the Rust test that replays
them (`cargo test`, any system with Rust). `tests/common/integration/`
replays the same cases through every adapter and prints its size and speed:
`bash packages/core/ergopti-core/tests/common/integration/run-bindings.sh`
on Linux, with `--with-android` (`NDK=` the Android NDK) and `--with-wine`
(the cloud host's AutoHotkey, as a user that is not root).

## How to add…

- How to add an engine: write it in `src/common/`, export one C function
  that takes and gives UTF-8 bytes, add its shared case file under
  `tests/common/unit/`, then one adapter function per system folder.
- How to change a result: change the shared case first, then the engine; every
  adapter test replays the same file.
