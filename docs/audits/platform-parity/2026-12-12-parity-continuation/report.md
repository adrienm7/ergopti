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

- **Remaining census work.** Done: the units below rank 56 are read in
  « Census units 57 to 61 » below.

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

| Id      | OS           | Sequence                                                                                                  | Reference                                                                                     | Before                                                                                                                                                                                                                  | Regression                                                                                                                                                                                                                                                                                                                                                                                       |
| ------- | ------------ | --------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| CTX-01  | Windows      | Open Ergopti Studio and type a built-in corpus text, or install a registry layout                         | Linux stops the transfer past the bound                                                       | Every registry download ran to the shared 8 MiB transport ceiling and was refused by size afterwards, so a corpus text between 8 MiB and `max_corpus_text_bytes` (16 MiB) could not be downloaded at all (`919b56733b`) | `transport: a request bounds its body by its owner's size (corpus-text-bound)` (`test_keylayout_emulation.ahk`), the download size in `a built-in corpus text is downloaded once into the cache folder (studio-corpus-text)` and the registry file bound in `layout catalogue: a verified download is installed and read back by the emulation (layout-catalogue)` (`test_layout_catalogue.ahk`) |
| URL-01  | Windows      | Add an API entry whose base URL carries userinfo, a query or a fragment (`https://user:secret@host/v1?x`) | macOS and Linux refuse it through `_shared/ai/engine/api/base_url.lua`                        | Windows checked `^https?://\S+$` only and sent every request to that address (`510caafa70`)                                                                                                                             | `LLM remote: the base URL boundary replays the shared corpus (remote-base-url)` (`test_remote_requests.ahk`) and the Linux `test_api_remote_base_url.lua`, both on `_shared/tests/corpus/llm/remote_base_url_vectors.json`                                                                                                                                                                       |
| EMU-01  | macOS, Linux | Open « Layout to emulate › Others… »                                                                      | Windows sorts with `StrCompare(..., "Locale")`                                                | The shared `layouts/engine/emulation/menu.lua` sorted the registry layouts by bytes: « Ergo-L, Ergopti ANSI, Ergopti+ ANSI, bépo » (`c44ccb9cbc`)                                                                       | `(emu-01) « Others… » orders the layouts as the shared vectors` (`keylayout_emulation_contract.lua`, both Lua drivers) and `layout to emulate: « Others… » orders the layouts as the shared vectors (emu-01)` (`test_emulation_quick_picker.ahk`), both on `_shared/tests/corpus/layouts/emulation_order_vectors.json`                                                                           |
| EMU-02  | Windows      | Choose a registry layout to emulate, uninstall it in the layout manager, reload                           | macOS and Linux emulate the shipped copy (`settings.lua` `M.source`), the maintainer's choice | The boot reported « emulation failed » until the layout was chosen again (`f5c2f978a4`)                                                                                                                                 | `keylayout emulation: a chosen layout without an installed copy emulates the shipped one (emu-02)` (`test_keylayout_emulation.ahk`)                                                                                                                                                                                                                                                              |
| STU-02  | Windows      | Open Ergopti Studio, choose a built-in corpus whose tables the page cannot run                            | The Lua hosts answer `studio.failures.corpus` when `run_script` fails                         | `studioCorpus` answered `ok` whatever the page did: `Host.Eval` queued the tables and returned nothing (`75d88b48f0`)                                                                                                   | `Layout editor window: a corpus script that threw is answered as a failure (stu-02)` and `… the WebView refused …` (`test_keystats_reader_ngram_sources.ahk`), `WebView script: the completion value reaches a result consumer (stu-02)` (`test_script_outcomes.ahk`)                                                                                                                            |
| AI-02   | Windows      | Predict with an Ollama reasoning model (`qwen3.5:0.8b`)                                                   | macOS and Linux send `think: false` only, the maintainer's choice                             | `/no_think` was appended to the system turn on top of `think: false` (`92715fbb0d`)                                                                                                                                     | `LLM_BuildOllamaPayload: a reasoning model gets think:false and no /no_think suffix (ai-02)` (`test_ollama.ahk`)                                                                                                                                                                                                                                                                                 |
| TAIL-01 | Windows      | A PREFIX and TAIL profile handed an empty tail                                                            | The shared `build_messages` sends `TAIL: ""`                                                  | `_LLM_Ollama_BuildMessages` and `_LLMRemote_BuildRequestContext` filled TAIL with the whole text; no caller passes an empty tail today (`2b2a93cbf4`)                                                                   | `llm shared vectors: prompt messages an-empty-tail-is-sent-empty` (`test_shared_vectors.ahk`) and the Linux `test_messages.lua` replay, both on `_shared/tests/corpus/llm/prompt_messages_vectors.json`                                                                                                                                                                                          |
| AI-03   | macOS        | Predict through MLX with a reasoning model (rewrite or correction profile, chat path)                     | The AI-02 decision: the API option only                                                       | `mlx_inference.lua` prepended `/no_think` to the merged user turn on top of `chat_template_kwargs.enable_thinking = false` (`f81c3836d9`)                                                                               | `MLX switches reasoning off by the request option alone (ai-02)`, plain and streamed (`test_rewrite_uses_chat_endpoint.lua`)                                                                                                                                                                                                                                                                     |

macOS keeps the size check after the transfer: `hs.http` buffers the whole
response and offers no streaming bound, so the registry's HTTP owner cannot
stop it early. `/usr/bin/curl --max-filesize`, which the remap downloads use,
is no clean substitute: before curl 8.4 (macOS 11 to 13) it refuses only a
declared length, not a chunked body, and its proxy prelude has no route client
for the registry (`dce9fbfa37`, `packages/analysis/analyzer/docs/layout-analysis.md`).

`73b723a28d` reviews the Windows prefix watcher's behavior owner after the hot
path segments of `eb14507e88`, whose stale hash blocked the feature inventory
generator.

### Open

None. The latent TAIL and the MLX `/no_think` are fixed above (TAIL-01,
AI-03).

Notes:

- **EMU-01.** The shared `core/text/engine/fold_collation.lua` compares names
  with case and accents folded through `text_fold.json`, then the unaccented
  spelling first, then the id; both Lua menus hand it the folding map
  (`fold_collation.load`).
- **EMU-02.** A layout `installed.json` does not list is read from the
  shipped registry and verified against the shipped index; a damaged
  installed copy or an unusable record is still reported, never replaced, and
  the boot still never downloads.
- **STU-02.** `WebView_RunScriptAsync` can hand its callback the script's
  completion value and `WebViewHost.EvalForResult` runs a script in the ready
  page for it. The tables end on `true`: WebView2 answers it once they ran to
  their end and `null` when they threw or did not parse.

## Census units 57 to 61

Audited source: `92715fbb0d` (`dev` with the fixes above), the same day. The
never-campaigned units below rank 56 of the census table, in rank order:
`shared/ui/layout_analysis` (57), `shared/ui/layout_composer` (58),
`shared/ui/layout_optimizer` (59), `shared/ui/layout_analysis/board` (60) and
`shared/ui/layer_editor` (61). Each is a page or a pure model with one shared
source: parity can only fail where it crosses a host, or where a driver keeps
a twin of it. Source reading of those crossings and twins; the ranks 62 to 74
(`shared/ui/*.js` helpers) were covered by the re-campaign above.

Checked and kept:

- **Layout analysis.** Its host crossings are `LAYOUT_ANALYSIS_HOST`
  (`loadCorpus`, `loadCorpusText`, `saveBinary`), read by the ninth census
  campaign and the Studio host reads above; the rest runs in the page alike.
- **Layout composer.** `source_emulation.js` and its Lua twin replay
  `source/emulation_vectors.json` (`test-layout-source-emulation.cjs`,
  `source_emulation_contract.lua`), as the Windows emulation does
  (`test_layout_source_emulation.ahk`); `composer_model.js` imports a
  `.keylayout` as the three drivers' parsers do, pinned by
  `keylayout_vectors.json`; `target_export.js` reaches the hosts only through
  `lua_export`, read in the re-campaign. The compilers run in the page alone.
- **Layout optimizer.** Its runner works in slices on the page where a host
  inlines it (macOS, Linux) and in a worker otherwise, with one protocol and
  the engine's score on the whole corpus: the same result on the three.
- **Board.** `board_image.js` saves through `LAYOUT_ANALYSIS_HOST.saveBinary`,
  the Downloads path the three hosts share, with the same file name rule.
- **Layer editor.** `layer_model.js` refuses exactly what the loaders refuse
  (the shared `keymap_layers` corpus, `test-layer-editor-model.cjs`) and the
  file it writes is read back by the three drivers' `test_nav_layer_save`.

No drift. Every unit of the census table is now covered.
