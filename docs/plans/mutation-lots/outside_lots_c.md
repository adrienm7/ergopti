# Mutation lot: outside_lots_c

The shipped C of Linux and Windows, never measured before. Branch `mutation/outside_lots_c`. Rules:
[README.md](README.md). The launcher of macOS is the lot `outside_lots_c_macos`.

- Configuration: `outside_lots_c.mutation.json`, lane `c`
  ([how it works](../../../apps/ergoptia/docs/testing/mutation-testing.md)).
- Measure: `node tools/mutation/run.cjs tools/mutation/modules/outside_lots_c.mutation.json --check-equivalents`.
- The tests alone: `npm run test:c`; the Windows ones need mingw and Wine.

## A source changes: what about its committed binary?

| Binary                    | Checked by                                                                                       | Rebuilt by                                                                                       |
| ------------------------- | ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------ |
| `ergopti_nav_owner.dll`   | `build_windows_nav_owner.ps1`, in Windows CI: the fingerprint of every file of `platform/native` | `bench.yml` by hand with `native_patch`, then commit its two files                               |
| `ergopti_network_pac.exe` | nothing compares the tracked copy; it may be older than its source                               | each CI run and each release build it from the source                                            |
| `ergopti_lua_export.exe`  | `test-windows-lua-export-identity.cjs`, on any host: the identity beside it names its source     | `build_windows_lua_export.ps1 -Publish` on Windows; the release retains its own build for review |

A binary built on Linux is never committed.

## Repairs waiting for a build of the navigation DLL

[outside_lots_c_dll.patch](outside_lots_c_dll.patch) holds three commits: five repairs of `nav_event_owner.c`,
one of `tray_icon_worker.c`, their tests and their equivalents. The score of 100 % is measured with them.
`git am` applies them; the DLL and its manifest, built from them, go in the same push. Then this section and the patch go.

## Known limits

- `lua_export` and the line hook are judged with Ubuntu's Lua 5.4, not the pinned archive of the release.
- The number of a `#define` is not mutated.
- Duktape can overflow the stack if memory runs out while it builds its own heap, before our code
  can protect a call.

## To try on a real Windows

- The hook put back in front 8 ms, then 64 ms after an AutoHotkey Send really stands before AutoHotkey's.
- The desktop-switch event arrives after UAC, the lock screen and Ctrl+Alt+Del.
- The Ctrl pulse really hides the menu of Alt and Win, and `SendInput` is refused over a higher-integrity window.
- The proxy worker with a real resolver: canceled lookups end, and the order of the sorted addresses.

## To try on a real Linux

- An update published on a file system without `O_TMPFILE` is refused cleanly.
