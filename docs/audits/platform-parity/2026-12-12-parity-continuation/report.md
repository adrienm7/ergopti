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

- **Corpus text download bound.** macOS and Linux stop a corpus text download
  past the size the page asked for; Windows downloads the whole response under
  the registry's timeout and refuses it by size afterwards. The file comes
  from the repository and is refused either way, so no user sees a
  difference; bound the Windows request when `LayoutRegistry_Request` gains a
  byte limit.
- **Remaining census work.** The re-campaigns for drift (`shared/layouts` with
  S29, `shared/core`, `shared/ui/layout_editor`, the `ai` areas) and the
  low-rank shared page helpers (`shared/ui/*.js`, one source each, so only a
  host difference can drift).
