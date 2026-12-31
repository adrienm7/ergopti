<!-- packages/layout/editor/docs/layout-editor.md -->

# Unified layout editor

The layout editor of the « Layout generator from an Ergopti TOML source » project (`TODO.md`). One page edits every
layer of the [Ergopti layout source](../../format/schema/layout-source-format.md) and runs unchanged on the website and inside
ErgoptiPlus. It follows the maintainer decision « One layout editor for every layer »
(`docs/memory/maintainer-decisions.md`): it is built on the existing models, never as a parallel editor.

## Modules

All in the editor package, `packages/layout/editor/src/common/layout_editor/` (the pure scripts) and `src/web/layout_editor/` (`workspace.js`, `unicode_names.js`), with the page itself in the Lab app, `apps/lab/src/web/layout_editor/`; classic scripts that run in a page and in a Node `vm`. The app and the site still load them from `common/ui/layout_editor/`, a module mount of those folders (restructure plan section 9.12).

| File               | Owns                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `source_io.js`     | The only module that touches the format: TOML through the vendored smol-toml (`vendor/smol-toml.js`, pinned by digest), validation through `LayoutSource` (`layout_composer/source_model.js`), structured import, `.keylayout` compilation of both variants and the per-target report through the shared generator `LayoutSourceCompiler` (`layout_composer/source_compiler.js`, key tables in `_generated/key_tables.js` from `codegen-layout-editor-tables-js.cjs`), the approximate fallback through the composer reader, `layers.toml` through `LayerModel`. |
| `editor_model.js`  | Pure edits returning a new validated document, refusals with stable codes, layer selection by held modifiers, the typing simulation behind the live preview, undo/redo snapshots.                                                                                                                                                                                                                                                                                                                                                                                |
| `board_keys.js`    | What a layer shows on the drawn keys: sign, short words, usual character, holding key, Esc and F row.                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `editor_page.js`   | The DOM: toolbar, layer tabs, the physical board (`LAYER_EDITOR_DATA` geometry, media keys; « Format » hides the blocks a 100 %, TKL, 75 %, 65 % or 60 % keyboard lacks, from the analysis model's `keyboard_formats`), the key inspector, modifiers and dead-key panels, Unicode palette, preview, export report, printable stickers. `LayoutEditorPage.mount(root, host)`.                                                                                                                                                                                     |
| `standalone.js`    | The website host: browser file picker, downloads, `?lang=` locale.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `lua_runner.js`    | Runs the shared Lua export adapter (`packages/layout/layouts/src/common/engine/composer/source_export.lua`) in the vendored fengari VM (`vendor/fengari-web.js`, Lua 5.3), the module list the host fetches included, for the XKB conversion and the canonical `.keylayout` reading the KLC needs.                                                                                                                                                                                                                                                               |
| `toml_prelude.js`  | The `exports` object the unmodified vendored CommonJS file assigns to.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `unicode_names.js` | Decodes the generated Unicode names table: name, aliases and block of a code point, and the name search.                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

A format change touches `source_io.js` and the format owner only; the editor shows the generator's per-target
report as it is.

## Hosts

« New » opens « Start from » (`startPanel`): a blank layout, QWERTY or AZERTY (`LAYOUT_COMPOSER_REFERENCE`), or a
copy of every layout the host lists (`loadSources`: the registry index on the site, `composer_open` in
ErgoptiPlus, so Bépo, Ergo-L and Ergopti). `LayoutSourceIO.startFrom` takes a registry `.keylayout` through the
generator's exact importer and falls back to its five character levels, listing what it drops; the copy is named
« My <layout> » with the id `<id>_custom`, from which its macOS file name and keyboard id derive, so it installs
beside the original. The current system layout is not offered: no OS hands a page its active
layout as a file (Apple's built-in layouts have no `.keylayout`, an XKB keymap has no importer here, a Windows DLL
is read only by `packages/layout/generator/src/common/kbd-dll/reader.cjs`), so the panel says to open its `.keylayout` or `.toml` instead.
Decided by the coordinator on 2026-11-11, to review by the maintainer.

- **Website.** `apps/site/src/web/routes/(site)/[[lang=language]]/lab/+page.svelte` (Ergopti Lab; `/editeur` and `/studio` redirect there) frames `layout_editor/index.html` served from `static/`.
- **ErgoptiPlus, its own window on the three OS.** The editor has a window of its own,
  `layout_editor_window/index.html` (manifest id `layout_editor_window`, bridge `layout_editor_window_bridge`), which
  loads the same scripts and mounts the editor on the host's first `sourceData`. The tray root's « Ergopti Studio… »
  opens it (the layout menu's « Create or edit a layout… » did too until 2026-11-19, when it left as a duplicate), and
  so does the layout manager's « Layout editor » button (shown when `initData` carries
  `source_editor: true`), which posts `open_editor`; a second request brings the open editor to the front and keeps its
  unsaved work, and the editor's « Close » closes the window. The editor window's controller (the shared
  `manager_bridge.lua` with `editor_window`, Windows `editor_window.ahk`) answers the page's `ready` with `initData`,
  then the last saved source, and fetches no catalogue. Decided by the agent on 2026-11-13, to review by the
  maintainer: one page per window rather than the editor inside the manager window.
- **ErgoptiPlus, macOS and Linux.** The page posts `source_open` and
  `{action: "source_save", filename, text}` on `layout_editor_window_bridge`; the shared bridge
  (`packages/layout/layouts/src/common/engine/manager_bridge.lua`) routes them to the registry's `source_open` / `source_save`, which use
  `packages/layout/layouts/src/common/engine/composer/source_store.lua`. The host answers `window.sourceData({text, filename, folder})` and
  `window.sourceResult({ok, code, detail, filename})`. Files go to `layout_sources/` of the configuration folder
  (bounds in `packages/layout/layouts/src/common/data/defaults.json` `[source]`); saving never installs or selects a layout.
  « Install and use » sends `composer_save` with `source`, the compiled `.keylayout` for the host's OS, the
  source's `emulation` table for that OS (`LayoutSourceIO.emulationTable`; none for a preserved import) and
  `use: true`: the composer host (`packages/layout/layouts/src/common/engine/composer/composer.lua`) stores it, replaces any composition, installs
  it as the `composed` layout and switches to it; its `composerResult` is routed back to the editor.
  « Emulate without installing » (shown when `initData` carries `emulate: true`) sends
  `{action: "composer_emulate", source, keylayout [, emulation]}`: the composer's `store` keeps the source, its
  compiled `.keylayout` (`keylayout_file`) and its emulation table in `layout_composer/` and installs nothing; the
  host's `emulate` port then makes `composed` the emulated layout as « Layout to emulate » stores it
  (`layouts/engine/registry/emulation_preferences.lua` `choose`) and reloads the layout emulation, which reads that copy
  (`layouts/emulation_settings.lua` `source`, `read_composed`) while the composed layout is not installed. No
  admin right, no input source; the layout types over the system one while ErgoptiPlus runs. Failures come back as
  `composerResult {action: "composer_emulate", ok: false, code}` with `emulate_not_saved` or `emulate_failed`.
  macOS binds the port from the menu (`ui/layout_manager` `set_emulation_applier`, it holds the preferences
  state); Linux binds it in `layouts/ui/layout_manager/bridge.lua`, whose factory also builds the editor window's handler
  (`M.editor`, loaded as `ui.layout_manager.editor_bridge`). Decided by the coordinator on 2026-11-11, to review by
  the maintainer.
  « Fill a layer from a layout » takes the host's `composer_open` sources (its `composerData` is routed to the
  editor too), so on these hosts the page hides « Compose »: the editor does the composer's job. macOS also sets
  `source_pick` in `initData`: the editor's « Open » posts `source_pick`, the host opens an `NSOpenPanel` limited
  to the layout defaults' `source.pick_extensions` (the file types `LAYOUT_FORMATS.EXTENSIONS` gives the pages'
  pickers; `core/ui/engine/dialog_util.lua`), bounds the file with `SourceStore.read_picked` and answers
  `window.sourcePicked({filename, text} | {filename, data} | {} | {code, detail})`: another tool's file that is not
  UTF-8 (a UTF-16 KLC, a KbdEdit .kbe) comes as base64 `data`, which the page's format readers decode or refuse.
  Linux keeps WebKitGTK's own file chooser.
  « Apply the navigation layer » (shown when the source has the `nav` layer and `initData` carries
  `nav_apply: true`) posts `{action: "nav_save", text}` with the `layers.toml` text `LayoutSourceIO.navLayerFile`
  builds; the shared bridge hands it to the host's `apply_nav`, which runs the navigation layer editor's own save
  (macOS `ui/layer_editor` `apply_text`: every OS's validation, the exact-byte publish against the `layers.toml` it
  reads now, the Karabiner regeneration and the wheel bindings; Linux `ui/layer_editor/bridge.lua` `apply_text`: the
  same save and the remap manager reload) and answers `window.navResult({saved, applied, errors})`. The navigation
  layer editor window keeps working: Windows still needs it. Decided by the coordinator on 2026-11-11, to review by
  the maintainer.
- **ErgoptiPlus, Windows.** Done on 2026-11-12 as planned in [Windows host](#windows-host), in its own window since
  2026-11-13: `editor_window.ahk` hosts the page through `WebViewHost` and accepts its actions, which
  `LayoutManager_HandleEditorAction` (`init.ahk`) answers (`source_pick` is refused there, WebView2's own file
  chooser opens files); its `initData` sends `source_editor`, `emulate` and `nav_apply`; the layout editor's strings
  travel with `sourceData`, since this host does not seed `window._i18n_strings`; an install or an emulation from the
  editor refreshes an open layout manager; `source_store.ahk` keeps the files; `composer.ahk` takes the source form of
  `composer_save` and `composer_emulate`; `kbd_register.ahk` is the elevated helper (`kbd_register_core.ahk` holds
  its steps behind ports; the compiled driver runs them with `--kbd-register`); `keylayout_emulation.ahk` reads the
  composer copy and performs the emulation table through `source_emulation.ahk`. The composer section of the layout manager
  page was retired on 2026-11-14 (its view, its three page messages and its 66 strings). Left: the maintainer's
  checks on a PC (install, type, uninstall).

## Windows host

Plan for the maintainer (WebView2 host, AutoHotkey), written so it lands in one pass. The shared parts it calls are
done and tested on macOS and Linux: the page, the message contract below, the emulation table, the composer
folder layout and `tools/kbd-dll.cjs`. Decided by the coordinator on 2026-11-11, to review by the maintainer.

**Message contract** (the page sends these on the WebView2 channel exactly as on `layout_manager_bridge`):

| Action                   | Payload                                                      | Host answer                                                                      | Refusal codes                                                                                                         |
| ------------------------ | ------------------------------------------------------------ | -------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `source_open`            | —                                                            | `sourceData {text, filename, folder}` (the last saved source, else `text: null`) | —                                                                                                                     |
| `source_save`            | `{filename, text}`                                           | `sourceResult {ok, code, detail, filename}`                                      | `source_invalid_file`, `write_failed` (`source_store.lua`)                                                            |
| `source_pick` (optional) | —                                                            | `sourcePicked {filename, text \| data} \| {} \| {code, detail}`                  | as `source_save`                                                                                                      |
| `composer_save`          | `{source, keylayout, emulation?, use: true, dll_name, dlls}` | `composerResult {action, ok, code, detail, used, pending}`                       | `invalid`, `write_failed`, `use_failed`, `install_failed`, `elevation_refused`, `foreign_layout`, `profile_not_added` |
| `composer_emulate`       | `{source, keylayout, emulation?}`                            | `composerResult {action: "composer_emulate", ok, code, detail, used}`            | `invalid`, `write_failed`, `emulate_not_saved`, `emulate_failed`                                                      |
| `composer_remove`        | —                                                            | `composerResult {action, ok, code, detail}`                                      | `write_failed`, `uninstall_failed`                                                                                    |
| `nav_save`               | `{text}`                                                     | `navResult {saved, applied, errors}`                                             | the layer editor's codes                                                                                              |

`initData` then carries `source_editor: true`, `emulate: true` and `nav_apply: true`. The checks are the shared
composer's (`packages/layout/layouts/src/common/engine/composer/composer.lua` `check_source` and `check_emulation`): the source is TOML of format
`ergopti-layout` version 1, the `.keylayout` is named after `exports.macos.internal_name` or the layout id, the
emulation table compiles and names the source's layout and `windows` as its platform (the page compiles one per
host platform; `LayoutSourceIO.emulationTable(doc, "windows")`). Bounds and file names come from
`packages/layout/layouts/src/common/data/defaults.json` `[composer]` (`layout_source.toml`, `layout_source.keylayout`,
`layout_source_emulation.json`) and `[source]`.

**Files and functions.**

1. `packages/layout/layouts/src/windows/ui/layout_manager/init.ahk`: add `source_open`, `source_save`, `nav_save`, `composer_emulate` (and
   `source_pick` if WebView2's chooser is not enough) to `LAYMGR_ACTIONS`; the three flags in the `initData` that
   `LayoutManager_HandleMessage` pushes on `ready`; `LayoutManager_OpenEditor()` (retired on 2026-11-19 with its menu row) = `LayoutManager_Open()` then, once
   `ready` arrives (`_LayMgrWeb_OnNavigationCompleted` / the page's `ready`), the same answer as `source_open`. Then
   empty `windowsPending` in `tools/test/test-layout-manager-page.cjs`.
2. `packages/layout/layouts/src/windows/ui/layout_manager/source_store.ahk` (new): the rules of `packages/layout/layouts/src/common/engine/composer/source_store.lua` (file
   name `^[a-z][a-z0-9_]*\.(toml|keylayout)$`, at most `max_name_length`, UTF-8 text at most `max_file_bytes`, folder
   `layout_sources\`, `last_file`), replaying its Lua tests' cases.
3. `packages/layout/layouts/src/windows/ui/layout_manager/composer.ahk`: `LayoutComposer_Handle` gains the source form of `composer_save` and
   `composer_emulate`. Both store the three files in `layout_composer\` and delete `composition.json`.
   - `composer_emulate` installs nothing: it writes `[layout] emulated_layout = "composed"` and
     `ergopti_base = true` (the leaves `_LayMgrWeb_SelectionOperations` already writes for a registry choice) and
     reloads the emulation.
   - `composer_save` stages the DLL images the page sent and registers them through the elevated helper (below),
     then switches to the layout.
4. `packages/layout/layouts/src/windows/engine/keylayout/emulation.ahk`: in `KeylayoutEmulation_Boot`, when the id is the
   composer's and `read_local` fails, read `layout_composer\layout_source.keylayout` (what `read_composed` does on
   macOS and Linux) instead of logging « save it again »; and perform `layout_source_emulation.json` for what the
   `.keylayout` cannot hold (tap-holds, layer holds, multi-character outputs): an AHK port of
   `packages/layout/layouts/src/common/engine/composer/source_emulation.lua`, tested by replaying `common/tests/corpus/layouts/source/
emulation_vectors.json` like `test-layout-source-emulation.cjs` does.
5. `packages/layout/layouts/src/windows/ui/layout_manager/kbd_register.ahk` (new): the elevated helper below, `install <staging dir>` and
   `uninstall <dll>`.
6. Menu (the row `open_layout_editor` left the layout menu on 2026-11-19: Ergopti Studio's top-level row opens the
   same window): in `catalog/common/menu/menu.toml` row `open_layout_editor`, drop `platforms`, `unavailable` and `reason_key`
   (and the locale key `platform_reason.layout_editor_is_on_the_website_on_windows`); in `windows/menu/ui/builder/menu_init.ahk`
   bind `Commands[MenuCommand.OPEN_LAYOUT_EDITOR] := LayoutManager_OpenEditor` next to `LAYOUT_MANAGER` (line 700).

**Installing from Windows.** No Node, no NSIS, no clang on the user's PC. The page writes the four DLL images itself
(`_generated/kbd_dll_writer.js`, the repository tool's compiler-free writer, proven equal to the clang images in
[layout-windows-dll.md](../../generator/docs/layout-windows-dll.md#what-is-proven-and-how)). On a host whose `initData` platform is
`windows`, `composer_save` adds `dll_name` and `dlls: {x86, wow64, x64, arm64}`, each the image in base64
(`LayoutSourceIO.installPayload`). The host checks each image before anything is elevated: decoded size at most
1 MiB, an `MZ` header, and `dll_name` matching `^[a-z][a-z0-9]{0,7}$` (the model's DLL name rule) and equal to the source's `exports.windows.dll_name`.

1. **Staging (unprivileged, `composer.ahk`).** Decode the four images into
   `%LOCALAPPDATA%\Ergoptia\layout_composer\dll\<dll>\<arch>\<dll>.dll`, and write `request.json` there:
   `{action: "install", dll, text, lcid, company}`. The text, the LCID and the company come from the stored source's
   `exports.windows`, the same fields `packages/layout/generator/src/common/kbd-dll/source.cjs` reads.
2. **Elevation.** `RunWait('*RunAs "' A_AhkPath '" "' A_ScriptDir '\ui\layout_manager\kbd_register.ahk" "' Staging
'"')`. This is the one UAC prompt. A refused prompt (`RunWait` throws, or exit code 1223) answers
   `composerResult {ok: false, code: "elevation_refused"}`.
3. **`kbd_register.ahk install` (elevated, new file).** The same steps as the NSIS installer of
   `packages/layout/generator/src/windows/kbd-dll/installer.cjs`, in this order:
   - Read `HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ergopti_kbd_<dll>` `KLID`. When present, it is
     an upgrade: keep that KLID and its `Layout Id`.
   - Otherwise, take the first free KLID `a0nn<lcid>`, with `nn` from `01` to `ff` and no `Layout File` under
     `HKLM\SYSTEM\CurrentControlSet\Control\Keyboard Layouts\<KLID>`. The `Layout Id` is one above the largest
     `Layout Id` of every key there, as 4 hexadecimal digits.
   - Copy the images with `DllCall("Wow64DisableWow64FsRedirection")` around the System32 copy:
     - ARM64 Windows: `arm64` into `%WINDIR%\System32` and `wow64` into `%WINDIR%\SysWOW64`;
     - x64 Windows: `x64` into System32 and `wow64` into SysWOW64;
     - 32-bit Windows: `x86` into System32.
     - The machine comes from `IsWow64Process2` (native machine `0xAA64`, `0x8664`, or none).
   - Write `Layout File` = `<dll>.dll` (REG_SZ), `Layout Text` = text (REG_SZ), `Layout Display Name` =
     `@%SystemRoot%\system32\<dll>.dll,-1000` (REG_EXPAND_SZ) and `Layout Id` (REG_SZ) under the KLID key.
   - `DllCall("input\InstallLayoutOrTip", "WStr", "<LCID upper>:<KLID>", "UInt", 0)`. A zero return is reported
     as `profile_not_added`; the layout is installed and can be added in Settings.
   - Write the uninstall entry: `DisplayName`, `Publisher` (the company), `KLID`, `NoModify` = 1, `NoRepair` = 1,
     and `UninstallString` = `"<AutoHotkey>" "<...>\kbd_register.ahk" uninstall <dll>`.
   - Write `result.json` `{ok, code, klid}` next to `request.json`; exit 0 on success, 1 on failure.
4. **Switching (unprivileged).** Read `result.json`, then call `LoadKeyboardLayoutW("<KLID>", KLF_ACTIVATE)` and post
   `WM_INPUTLANGCHANGEREQUEST` with that HKL to the foreground window. Answer `composerResult {ok, used: true}`.
5. **Already installed.** The uninstall entry `Ergopti_kbd_<dll>` holds the KLID. A `Keyboard Layouts` key whose
   `Layout File` is `<dll>.dll` but no entry is someone else's layout: refuse with `foreign_layout` and never
   overwrite it, as the Linux host refuses a file it does not own.
6. **`kbd_register.ahk uninstall <dll>` (elevated, from `composer_remove` or Settings → Apps).** The NSIS uninstall
   section:
   - `InstallLayoutOrTip("<LCID>:<KLID>", ILOT_UNINSTALL = 1)`.
   - The current user's `HKCU\Keyboard Layout\Substitutes` values whose data is the KLID, and every
     `HKCU\Keyboard Layout\Preload` value naming that substitute or the KLID.
   - The KLID key.
   - The DLLs in System32 and SysWOW64. When one is still loaded, `MoveFileEx(path, 0,
MOVEFILE_DELAY_UNTIL_REBOOT)` removes it at the next start.
   - The uninstall entry.
   - `result.json` as above.

`tools/kbd-dll.cjs build … --writer pe` remains the developer's route to the same images plus a signed-or-not
NSIS installer for distribution ([layout-windows-dll.md](../../generator/docs/layout-windows-dll.md#signing-maintainer)).

**Tests to add (AHK).**

- The actions list (the page test above).
- `source_store.ahk` against the Lua store's cases.
- The composer's source save and emulate: files written, `composition.json` gone, `[layout]` leaves written, the
  emulation reloaded.
- The emulation's composer-folder fallback.
- The emulation vectors replayed through `keylayout_emulation.ahk`.
- The menu row bound and enabled.
- The « already installed » and « foreign layout » detection on a fake registry, the KLID and Layout Id allocation,
  and `kbd_register.ahk`'s install and uninstall steps against a fake registry and file system (the helper's
  `DllCall`s and registry writes injected), each step in the NSIS script's order.
- The staged images: the base64 of `installPayload(doc, "windows")` decodes to the bytes
  `test-layout-editor-model.cjs` proves equal to the tool's.
- A manual check on a PC: install, type, uninstall, as in [layout-windows-dll.md](../../generator/docs/layout-windows-dll.md).

## Ergopti Studio: « My typing »

The editor window is Ergopti Studio. Its « Analyse my typing » button (`keystats_ngrams`) reads the user's own
character, bigram and trigram counts from the local keystats store so the Studio analyses the layout on what this
user really types. The contract (schema, families, refusal codes) is `common/metrics/data/studio_ngrams.json`.

- Read only and local: macOS opens `db.sqlite` read only, Linux runs `sqlite3 -readonly`, Windows projects the
  journals in a keystats worker (`KLPF_RequestStudio`, mode `studio`) that writes one private stage. Nothing is
  written to the store and nothing leaves the machine; the counts go to the Studio window alone. The window reads
  them once when it opens, so « My typing » is the default corpus of the editor's panel and of « Comparer »
  (maintainer, 2026-11-14), and again on « Analyse my typing »; no store yet keeps the built-in corpus and says so
  calmly, an unreadable one is an error.
- Two texts (schema 2, maintainer 2026-11-17): the top-level tables are the keys typed, with hotstring expansions,
  AI completions and other synthetic sources subtracted; the contract's `final_field` (`final`) holds the same
  families and a total with every source counted, the text the user wanted
  (`common/metrics/engine/view/studio_ngrams.lua`, `KLR_BuildStudioNgramsJson`). The Comparer's text modes choose
  which one each layout types ([layout-analysis.md](../../../analysis/analyzer/docs/layout-analysis.md), « Text modes »). The abbreviation a
  hotstring erased stays counted in the final text: the store keeps per-source counts, not the erasures.
- Fail fast: an absent store answers `keystats_absent`, a refused or partial read `keystats_unreadable`; the page
  shows the translated reason and keeps no partial data.
- Computed once per store version: macOS and Linux keep the projection with the store's `meta.rev` (bumped by every
  ingest), Windows with a hash of the keystats files' paths, sizes and modification times (the `cache` folder left
  out: it holds only derived projections); an unchanged store answers at once, without a read.
- Saved read (every driver): each complete read is saved in the contract's snapshot format (a header line, the
  format word then the store stamp, then the JSON) and pushed as soon as a window asks, before the fresh read; a
  saved read of the unchanged store is the answer. Windows keeps it in `metrics\cache\studio_ngrams.json`: its
  worker validates and replays the new events and may re-save the reader image before it answers (30 s and more on
  a 1.1 GB image). macOS keeps it beside `db.sqlite` in its keystats cache folder, Linux beside `metrics.sqlite`
  (created 0600 like the store), and both read on the main loop's next turn, after the saved read reached the page
  (the first read after a restart pays the whole store: 4.5 s with a cold page cache on a 1.1 GB image). The file
  holds the same n-gram counts as the store beside it, in clear like them (at-rest encryption covers typed text,
  not these aggregates), in a folder no sync carries. A saved read out of its format, of another schema or of
  another source is logged and never shown; the format's accepted and refused cases are the vectors of
  `packages/services/metrics/tests/common/unit/studio_ngrams_snapshot_vectors.json`, replayed by the three drivers. A metrics
  purge and the dashboard's cache reset remove it (a purge reports success only once it is gone), and a macOS
  cache rebuilt from the ledgers, whose `meta.rev` starts again, drops the previous one. On Windows a read that
  overlapped a purge is read again rather than saved; macOS and Linux read and save on the main loop, so the
  purge's completion, which removes the file, runs after any save of a read made before it.
- The page publishes each host answer as a `studio-ngrams` DOM event for the analysis panel and « Comparer »; a
  host may answer twice (a saved projection at once, then the fresh one). The first arrival selects « My typing »,
  even before the panel or the Comparer exists; a later one replaces its tables without changing the user's corpus
  and analyzes again only while « My typing » is the chosen corpus.
- The analysis panels open their « i » links through `window.LAYOUT_ANALYSIS_HOST.openLink(url)`: the page posts
  `open_link`, and the host opens an https URL (and nothing else) in the system browser.

## Ergopti Studio: « Éditer » and « Comparer »

The window has two tabs: « Éditer » (the layout editor) and « Comparer » (the layout comparer of
`common/ui/layout_analysis`, the page the site shows at `/studio/comparer`). The tab placement and the way the
comparer is embedded were decided by the agent, to be reviewed by the maintainer.

- Mounted, not framed: the app's pages forbid frames (`frame-src 'none'`) and macOS and Linux inline every
  script, so the window loads the comparer's scripts and `script.js` calls
  `LAYOUT_ANALYSIS_COMPARER.mount(#studio-comparer, {host: window.LAYOUT_ANALYSIS_HOST})` the first time the tab
  opens: opening the window runs no analysis.
- Personal layouts in the data folder: the host's `store` (`studio_layouts`, `studio_layout_save`,
  `studio_layout_remove`, each with the page's request number) keeps the layouts imported in « Comparer » in
  `layout_sources/studio_layouts.json`. Each layout is stored as the JSON text the page sent and returned
  unchanged (`packages/layout/layouts/src/common/engine/composer/studio_store.lua`, Windows `StudioStore_*`). An unreadable store
  refuses every operation and is never overwritten. The store waits for initData (`studio_store`), and a host
  without one refuses its calls. The Comparer's list renames an own layout (a save of the same id), duplicates it
  (a save of a new id) and removes it (`studio_layout_remove`, with an « Undo » that saves it again); the site keeps
  the same layouts in this browser's storage.
- Built-in corpora on request: `LAYOUT_ANALYSIS_HOST.loadCorpus(id)` posts `studio_corpus`; the host reads
  `packages/analysis/analyzer/_generated/corpus_<id>.js` (an id of `[a-z0-9_]`, so it names no other file; bounded by
  `studio.max_corpus_bytes`), runs it in the page as a classic script and answers `studioCorpus`, or refuses with
  `studio_corpus_unavailable`. The comparer uses it in place of a corpus script tag once worker R's corpus loader
  asks the host (packages/analysis/analyzer/docs/layout-analysis.md).
- The user's hotstrings: `LAYOUT_ANALYSIS_HOST.loadHotstrings()` posts `studio_hotstrings {request, sections}` with
  the generated catalogue's section ids, defined only when initData offers `studio_hotstrings`; the host answers
  `studioHotstrings {request, ok, hotstrings}` (the enabled ids among those sent, the personal hotstrings, end
  characters and cascade bound) or `{ok: false, code}` (`hotstrings_request_invalid`, `hotstrings_unreadable`).
  Windows `LayoutEditorWindow_StudioHotstrings`, macOS and Linux `hotstrings/engine/catalogue/studio_ports.lua`
  over `packages/features/hotstrings/src/common/studio_hotstrings.lua` (packages/analysis/analyzer/docs/layout-analysis.md).
- A built-in corpus's text: `LAYOUT_ANALYSIS_HOST.loadCorpusText(corpus)` posts `studio_corpus_text {request, path,
sha256, bytes, refresh}`, defined only when initData offers `studio_corpus_text`; the host reads the text from its
  cache folder or downloads it from the repository's static folder, and answers `studioCorpusText {request, ok,
data}` (base64) or `{ok: false, code: corpus_text_unavailable, detail}`. The page checks the size and SHA-256 the
  codegen pinned and asks once more with `refresh` before it refuses. Windows `LayoutEditorWindow_StudioCorpusText`,
  macOS and Linux `packages/layout/layouts/src/common/engine/composer/studio_corpus_text.lua` through the layout registry
  (packages/analysis/analyzer/docs/layout-analysis.md, « Built-in texts in the app »).
- Fingering profile: the comparer's « Doigté » profile is `store.loadProfile()` / `store.saveProfile(profile)`
  (`studio_profile_load`, `studio_profile_save` with `text` or `reset`). Each user has one profile, kept in
  `layout_sources/studio_profile.json` as the JSON text the page sent, separately from the layouts; `null` (reset)
  restores the defaults, and an unreadable profile is reported, not replaced by the defaults.
- « Compare with other layouts »: the editor's analysis panel offers it when its page gives `onCompare` (the
  editor's host option `compare`); the Studio window then opens « Comparer » and adds the edited layout, ticked,
  beside the layouts chosen there, so it is ranked against that selection on the chosen corpus, a pasted text or
  a file included. It is not stored with the personal layouts. The site's editor and Comparer are two pages and do
  not offer it yet.
- « My typing »: the keystats counts loaded with « Analyse my typing » become the comparer's default corpus
  (`studio-ngrams` event).

## Ergopti Studio: several layouts, never lost

« Éditer » holds several personal layouts, one tab each, above the toolbar (`editor_page.js` « Tabs » and
« Autosave »; the stored text and the backup are `layout_editor/workspace.js`, `LayoutEditorWorkspace`). The tab
bar's place and the backup format were decided by the agent on 2026-11-15, to review by the maintainer.

- Tabs: each tab has its own document and undo history; « + » opens a blank layout in a new tab with « Start from »
  open (a file, a blank layout, QWERTY, AZERTY or a catalogue layout); « × » closes one, asking first when it has
  changes not saved to a file; closing the last one leaves a blank layout. « New » and « Open » still act on the tab
  shown.
- Autosave: 300 ms after the last change the page stores every tab as its Ergopti TOML source (the text « Save »
  writes, an imported `.keylayout` included), whether it differs from its file, and the tab shown:
  `{schema: 1, active, tabs: [{text, dirty}]}`. The next mount restores them, so a reload, F5 or a crash loses at
  most the last 300 ms; a page hidden or closed saves at once. The status next to the tabs says « saving », « saved
  on this device » or why a save failed.
- Where: the website keeps the text in the browser's IndexedDB (database `ergopti-studio`, store `workspace`) and
  asks `navigator.storage.persist()`; a browser that refuses it is said (« the browser may clear them when it runs out
  of space: export a backup »), and one without IndexedDB (a private window) says the tabs are not kept. The app keeps
  it in `layout_sources/studio_workspace.json` of the user's data folder through the host
  (`studio_workspace_load`, `studio_workspace_save {text}` with the page's request number, answered by
  `studioWorkspace {request, ok, workspace}` and `studioWorkspaceResult`; initData `studio_workspace`), on the three
  OS: `studio_store.lua` (macOS and Linux) and `StudioStore_Workspace*` (Windows `source_store.ahk`), bounded by
  `studio.max_workspace_bytes`. « Close » saves the last edit before the window closes. Nothing is sent to a server.
- Fail fast, never lose: a stored workspace that does not read (damaged JSON, a tab whose source no longer reads) is
  refused with the reason, the tabs open as they were before it, and nothing is saved over it until the user acts;
  a host file that cannot be read answers `studio_unreadable` and is never replaced by a load.
- Backup: « Export all » downloads `ergopti-studio-layouts.zip`, one `<layout id>.toml` per tab (a second tab of the
  same id is `<id>-2.toml`), through the host's download (`source_export` in the app, into the Downloads folder).
  « Import » opens, each in a new tab, every `.toml` and `.keylayout` of the chosen files and of the chosen ZIP
  archives; a file that does not read is named and the others still open. The editor's own backups are stored
  (uncompressed) and read everywhere; an archive deflated by another tool needs the webview's `DecompressionStream`
  (Chromium, WebView2, Safari 16.4 and WebKitGTK 2.40 or later), and an older webview refuses it with
  `backup_deflate_unsupported` instead of reading it wrong.
- Saved versions (2026-11-25, an idea seen in the Layouts Wiki playground's Versions pane): the « Versions » tool
  keeps up to `LayoutEditorWorkspace.MAX_VERSIONS` (20) named snapshots per tab beside the undo history, each its
  TOML source and the time it was taken, stored in the same workspace text (`tabs[i].versions: [{name, text, at}]`,
  absent when a tab has none, so a workspace without versions is stored as before), hence bounded by
  `studio.max_workspace_bytes` like the tabs on the three OS and in IndexedDB; a host without a workspace keeps them
  until the page closes and says so. « Compare » lists the keys a version maps differently from the layout
  (`LayoutEditorModel.differences`, per layer and OS override) in a table; « Restore » makes the version the layout
  as one step Undo takes back (« restore {name} »); « Delete » asks first. A 21st version or a name over 80
  characters is refused with the reason, never dropped in silence.
  The branch graph (2026-11-25, the playground draws one): each version keeps `from`, the `at` (its id, kept
  distinct) of the version the layout came from when it was saved, and the one the layout now comes from (the last
  saved or restored) has `base: true`. The list shows each version under its origin, indented with a branch mark,
  its « Made from » cell naming the origin in words and the base saying so; deleting a version hangs its branches
  from its own origin and hands it the base.

## Limits stated to the user

- An imported `.keylayout` stays verbatim (exportable unchanged) until « Convert to an editable source »: the
  generator's importer converts it exactly or refuses it; only after a refusal does the page offer « Convert
  approximately », which lists what it drops (sided modifiers, ANSI described on ISO, ambiguous compositions).
  Both keep the records saved beside the XML (names, board, modifiers, keys, remaps, shortcuts, tap-holds, magic
  tables, Windows and export settings, added layers and dead keys); an added layer or dead key whose id the file
  already uses gives way to the file's, and the list says so.
- The page downloads the source, `layers.toml`, a `.keylayout` per variant (ISO, ANSI) compiled in the browser and,
  on the site, the macOS bundle as one stored ZIP (`zip_writer.js`), the Linux XKB files as one stored ZIP (the
  `export-xkb` tree: symbols, `XCompose`, `xkb_types.txt`, `export.json`) and the Windows `.klc` (MSKLC bytes). The
  XKB and KLC downloads run the repository tool's own steps, byte for byte (`test-layout-editor-target-exports.cjs`):
  the shared target export (`layout_composer/target_export.js`, also loaded by `tools/lib/layouts/layout-source-xkb.cjs` and
  `layout-source-klc.cjs`), the shared Lua export adapter in fengari (the tool runs it with Lua 5.4 through
  `tools/lib/layouts/layout_source_export.lua`) and the tool's KLC generator wrapped verbatim
  (`_generated/klc_generator.js`, from `codegen-layout-editor-klc-js.cjs`). The site host (`standalone.js`) loads the
  VM, the Lua sources, the XKB data (`packages/layout/generator/src/linux/xkb_generation/data/`) and the generator on the first
  click only. The `.klc` needs the Windows metadata (language tag, LCID, DLL name) set in « Windows options ». The
  ErgoptiPlus layout editor window (`layout_editor_window/`) offers the same downloads offline on the three OS: it
  loads the VM, the generator and `_generated/export_assets.js` (the Lua sources of `LayoutLuaRunner.MODULES` and
  the XKB data, from `codegen-layout-editor-export-assets-js.cjs`) as static scripts, since the hosts inline the
  page and cannot fetch, and builds the files in the page as the site does. The macOS and Linux windows keep a
  strict content policy, without 'unsafe-eval', so fengari cannot run there (maintainer, 2026-11-15): their host
  offers `lua_export` in initData and runs the shared adapter's step with its own Lua (`lua_export {request, step,
input}`, the registries' `source_export_step`, `packages/layout/layouts/src/common/engine/composer/export_step.lua`, answered by
  `luaExportResult`), and the page builds the same files from that result. The Windows host takes the
  same path (maintainer, 2026-11-15): a restricted Lua 5.4 host executable, `windows/platform/script_native/ergopti_lua_export.c`
  (only the base, string, table, math and utf8 libraries; its own `require` reads text modules of `common` only),
  built from the pinned lua.org archive (`ergopti_lua_export.pin.json`) by `tools/build/windows/build_windows_lua_export.ps1`
  and committed in `vendor/` with its identity (`ergopti_lua_export.json`). The AutoHotkey host offers `lua_export`
  only when that executable's SHA-256 matches its identity, stages the input in a private file, runs the step for at
  most `source.export_step_timeout_ms` of the layout defaults and answers `luaExportResult`; until the executable is
  committed its page keeps fengari, which stays the site's runner. A host with neither shows « converters cannot run
  in this window ». The export test builds the
  files through the hosts' path under Lua 5.4 and checks they are the site's bytes. It hands each file's bytes (base64) to
  the host with `source_export`; the host's store (`composer/source_store.lua` on macOS and Linux,
  `packages/layout/layouts/src/windows/ui/layout_manager/source_store.ahk`) writes them to the user's Downloads folder under the page's name,
  or « name (2).ext » when that name is taken, never over a file, and answers `exportResult` with the path. Decided
  by the agent on 2026-11-14, to review by the maintainer: the Downloads folder rather than a save dialog, because
  Hammerspoon and the WebKitGTK host have no save panel and the metrics export already lands there. Each report
  row names its status, reason and the elements the target does not carry.
- A `layers.toml` binding using `primary` is written per OS on the way back (same effect on every OS, pinned by
  `test-layout-editor-model.cjs`); a sequence of several chords is refused.
- KbdEdit-style editing: drag a key onto another to swap (Ctrl copies), copy and paste a mapping, ISO or ANSI board,
  locate a character, exact sticker size. The palette searches characters by Unicode name or alias (every word must
  match; `*` any text and `?` one character inside whole words; a glyph or `U+XXXX`; a result cap of 1000 by
  default, at most 20000), and its results insert into the mapping or drop onto a key. The character magnifier
  shows the hovered or focused key legend, palette cell or result large, with each code point, its name and block,
  and copies it.
- The names are Unicode 17.0.0: `_generated/unicode_names.js` (418 KB, from `tools/codegen/hotstrings/codegen-unicode-names.cjs`
  over the files vendored in `tools/codegen/unicode/`) is decoded by `unicode_names.js`. The site loads the table
  lazily, beside the decoder, the first time a search or the magnifier needs a name; the layout manager page lists
  it among its scripts, because the macOS and Linux hosts inline the page and cannot fetch a file (decided by the
  coordinator on 2026-11-11, to review by the maintainer: inlining doubles the scripts the window injects, about
  410 KB to 830 KB, rather than add a host action that serves the table on demand).
- The macOS open panel and the install are not yet checked on a real Mac.
