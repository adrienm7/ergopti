# Parity audit continuation

Audited source: `c4d896af` for the first four units, `e9059c2c5d` (`dev`) for
the rest. Date: December 12, 2026. The units left after the nine campaigns of
the [2026-11-19 census](../2026-11-19-census/report.md), taken one at a time in
its rank order, with the open item of the
[core text campaign](../2026-11-25-core-text/report.md) and the Studio host
reads added since the layout tool pages campaign.

## Scope

- `macos/clipboard` (rank 23), the borrowing registry, against the Windows
  one-slot admission and the Linux synchronous paste stage;
- `linux/hotstrings/adapters` (rank 24), the programmable hotstring
  destination, against Windows and macOS;
- `linux/platform` (rank 50), the `alt_tab_monitor` worker, against the
  Windows and macOS window filters;
- `linux/ui/user_action_editor.lua` (rank 55), the `open_path` editor, against
  Windows `gestures/engine/config.ahk` and macOS `ui/menu/shortcut_utils.lua`;
- `macos/native/SystemSwitcherState.swift` (rank 25) with
  `adapters/system_switcher_*.lua` and
  `gestures/adapters/native_app_switcher_action.lua`, against the Windows and
  Linux `app_switcher` keystroke;
- the hotstring catalogue's override writes: macOS
  `core/text/engine/toml/record_editor.lua` against the shared
  `toml_codec/writer.lua` the Linux catalogue writes through, replayed on one
  hand-edited `hotstrings_overrides.toml`;
- the Studio host reads of the layout editor window (`studio_hotstrings`,
  `studio_corpus_text`): the shared `hotstrings/engine/studio_hotstrings.lua`
  and `layouts/engine/composer/studio_corpus_text.lua` with each Lua driver's
  `studio_ports.lua`, against Windows `ui/layout_manager/editor_window.ahk`.

The medium-rank units of the census table were already covered by the pickers
and prompts, update windows, metrics views, small native units, permission
guidance and layout tool pages campaigns; only `linux/ui/user_action_editor.lua`
was left. Source reading, a replay of the two override writers under Linux
LuaJIT in WSL and the AutoHotkey `studio` tests; nothing ran on a desktop.

Checked and kept:

- **Clipboard borrowing.** macOS keeps a registry of borrowers; Windows' one-slot
  admission and Linux's synchronous paste stage cover the same race, no drift.
- **Programmable hotstring destination.** The three refuse a secure field and
  recheck the focused element before each output.
- **`alt_tab_monitor`.** The same active, minimized, untitled and no-monitor
  rules; each driver keeps its native window filters.
- **System switcher helper.** Unchanged since the small native units campaign
  (`6d92a18c8c`): read-only, admitted by the signed bundle's digest and inode.
  The `system_app_switcher` action emits one Command+Tab, the single Alt+Tab
  Windows and Linux emit for `app_switcher`. A source run without the packaged
  helper refuses the action with an error log; only developer runs reach it.
- **Override writes.** Both writers keep the file's comments, blank lines,
  other tables and line endings byte for byte, add a missing key and append a
  missing table the same way, and encode strings alike. Two differences change
  nothing that is read: the rewritten line's trailing comment (macOS keeps it;
  the shared writer, like the Windows serializer for an owned row, writes the
  line canonically) and a table emptied by a delete (macOS removes its header,
  the shared writer keeps it).
- **Studio hotstrings.** Same request bound (`studio_hotstrings.json`), same
  section id pattern and refusal codes, the effective section gate, the main
  and the adopted personal files with their short `trigger = "output"` entries
  under the loader's flags, the inherited priority, the end characters (the
  magic key's slot as ★, the user's own characters included) and the cascade
  bound. Only the template test differed (STU-01).
- **Studio corpus texts.** Same path, SHA-256, size and refresh checks, cache
  name, temporary file, size check before the rename and shared waiters.

## Fixed

| Id     | OS             | Sequence                                                                                                               | Reference                                 | Before                                                                                                                                                                   | Regression                                                                                                                                                                                                                               |
| ------ | -------------- | ---------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| UAE-01 | Windows, macOS | Bind a gesture to « Open a file or folder », pick a path, edit the binding again                                       | Linux opens its picker on the stored path | The Windows pickers opened on their default folder and the macOS panel on the home folder, so the user browsed back to the path the binding already opens (`19af76efb8`) | `user actions: the open_path editor opens on the stored path (user-actions)` (`windows/tests/unit/gestures/engine/test_user_actions.ahk`), `the picker opens on the stored path's folder (uae-01)` (macOS `test_user_action_owners.lua`) |
| STU-01 | Windows        | Write `template = false` on a main personal-file entry, open Ergopti Studio, type a corpus with the Ergopti+ shortcuts | macOS and Linux judge the flag's value    | Windows left out every entry that carried a `template` key, whatever its value, so such an entry never reached « Typed with the Ergopti+ shortcuts » (`002c82ab7c`)      | `Layout editor window: a template = false personal entry reaches the Studio (stu-01)` (`windows/tests/unit/modules/keystats/reader/test_keystats_reader_ngram_sources.ahk`)                                                              |

## Open

- **Remaining census work.** The never-campaigned units below rank 56 of the
  census table, in rank order.

## Re-campaigns for drift

Audited source: `69d571f0ec` (`dev`), the same day. The areas the census
ranked first for drift since their last campaign: `shared/layouts` (with the
Studio host reads above), `shared/core`, `shared/ui/layout_editor` and the
`ai` areas, then the small `shared/ui/*.js` helpers, whose single source can
only drift through what a host gives them. Source reading of each shared
contract changed since `b90ad8de` against each driver's consumer, the AHK
`studio`, layout registry and remote tests, and the Linux base URL test under
LuaJIT in WSL.

Checked and kept:

- **Layouts.** The emulation recents, choice writes, game keys and game chat,
  the chat detection references, the picker session, the Studio settings,
  magic and repeat keys and the registry failure codes agree. Windows refuses
  an empty installer stub the Lua hosts hand the page, whose SHA-256 check
  refuses it there. A 304 without a cached index: the Lua catalogue asks once
  more without a validator (`6037b1ab7a`), Windows falls back to the shipped
  index; only a proxy answering for another client sends one.
- **Core.** The TOML dotted-key writer, the template `{enter}` and `{tab}`
  preservation, the keep-awake allowed apps, `text_fold.json`, the log export,
  the log level and format failure, the followed configuration folder, the
  proxy override parsing and prompt, the tray icon contract, the i18n keys
  removed and `identifiers.json` agree. Latent, nothing read today: a
  millisecond timing written `500.0` passes the Lua `timings.ms` check and
  fails `TimingsGet` on Windows; and macOS and Linux hard-code the gesture
  steps (`incremental.lua` `FIRST_STEP`, `direction.lua`) that Windows reads
  from the shared constants registry, pinned equal by the gesture corpora.
- **Layout editor.** The page's 23 actions, the 13 capability flags, the
  installer stub, `lua_export`, `open_link` and the Studio layout, profile and
  workspace requests answer alike on the three hosts.
- **AI.** The temperature ladder, the concurrent candidates, the word
  boundaries, the typed text as the last turn, the thinking-field refusals and
  the MTPLX rows agree.
- **`shared/ui/*.js`.** All 27 helpers get the locale, the reading
  preferences, the bridge, the program path syntax and the redaction context
  from the three hosts before the page scripts run; the Linux document
  handshake and the Windows rebuild banner are host features by design. Only
  macOS sends the typing metrics freshness banner (loading, failed refresh);
  Windows builds the data fresh on each open and Linux replays the same
  generation, so no host shows stale data without it.

### Fixed

| Id     | OS      | Sequence                                                                                                  | Reference                                                              | Before                                                                                                                                                                                                                  | Regression                                                                                                                                                                                                                                                                                                                                                                                       |
| ------ | ------- | --------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| CTX-01 | Windows | Open Ergopti Studio and type a built-in corpus text, or install a registry layout                         | Linux stops the transfer past the bound                                | Every registry download ran to the shared 8 MiB transport ceiling and was refused by size afterwards, so a corpus text between 8 MiB and `max_corpus_text_bytes` (16 MiB) could not be downloaded at all (`919b56733b`) | `transport: a request bounds its body by its owner's size (corpus-text-bound)` (`test_keylayout_emulation.ahk`), the download size in `a built-in corpus text is downloaded once into the cache folder (studio-corpus-text)` and the registry file bound in `layout catalogue: a verified download is installed and read back by the emulation (layout-catalogue)` (`test_layout_catalogue.ahk`) |
| URL-01 | Windows | Add an API entry whose base URL carries userinfo, a query or a fragment (`https://user:secret@host/v1?x`) | macOS and Linux refuse it through `_shared/ai/engine/api/base_url.lua` | Windows checked `^https?://\S+$` only and sent every request to that address (`510caafa70`)                                                                                                                             | `LLM remote: the base URL boundary replays the shared corpus (remote-base-url)` (`test_remote_requests.ahk`) and the Linux `test_api_remote_base_url.lua`, both on `_shared/tests/corpus/llm/remote_base_url_vectors.json`                                                                                                                                                                       |

macOS keeps the size check after the transfer: `hs.http` buffers the whole
response and offers no streaming bound, so the registry's HTTP owner cannot
stop it early (stated in `docs/design/layout-analysis.md`).

`73b723a28d` reviews the Windows prefix watcher's behavior owner after the hot
path segments of `eb14507e88`, whose stale hash blocked the feature inventory
generator.

### Open

- **EMU-01, « Layout to emulate › Others… » order.** Windows sorts the
  registry layouts with `StrCompare(..., "Locale")` (`menu_layout.ahk`
  `_LAY_SortByName`): « bépo, Ergo-L, Ergopti ANSI… ». The shared
  `layouts/engine/emulation/menu.lua` sorts by bytes: « Ergo-L, …, bépo » on
  macOS and Linux. Fix in the shared module with a case- and accent-folded key
  read from `core/text/data/text_fold.json`, which needs a port from both Lua
  menus.
- **EMU-02, a chosen layout without an installed copy (maintainer decision).**
  macOS and Linux emulate the copy the app ships
  (`layouts/engine/emulation/settings.lua` `M.source`, `ports.shipped`);
  Windows reports « emulation failed » until the layout is chosen again
  (`KeylayoutEmulation_Boot`, whose comment says it matches macOS and Linux).
  Both came in `61c09a9ab5`; one side has to change.
- **AI-02, `/no_think` on Windows Ollama (maintainer decision).** Windows
  appends `/no_think` to the system turn of a reasoning model
  (`ollama_payload.ahk`, tested by `test_ollama.ahk` and
  `test_shared_vectors.ahk`) on top of `think: false`; macOS and Linux send
  `think: false` only. With an empty tail Windows also fills TAIL with the
  whole text where the shared builder sends `""`.
- **STU-02, a Studio corpus script the page could not run.** Windows answers
  `studioCorpus` with `ok` whatever `Host.Eval` did (it queues and returns
  nothing); the Lua hosts answer `studio.failures.corpus` when `run_script`
  fails. Needs a script completion signal from the Windows WebView host.
