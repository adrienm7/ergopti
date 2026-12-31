# Repairs of the AI menu: handover

Branch `mutation/repairs_ai_menu`, from `mutation/ai-windows-ui-fin`
(`01c46a27cf`). It repairs what the lot [ai-windows-ui](ai-windows-ui.md) saw and
left under « Product work left ».

## Repaired

Each repair has its own commit, with a test seen red first.

- A damaged entry of the stored prompt profiles threw and took the AI menu with
  it: the profile label and the custom rows skip it. A profile source without
  « present » is refused instead of throwing.
- An API test whose request owner could not be acquired ended in silence. The
  user now reads the text of a request that could not be sent. macOS had the same
  silence when the send raised, in its four probes.
- The getter `llm_profile_parent_ready`, always true, and the number of
  predictions the display rows read without using it are gone.
- Four reasons of a menu build were logged as « other »: `managed_post_pull`,
  `scope_restored`, `local_servers_paused` and `local_servers_paused_view`.
- The minimum request interval of Linux comes from the shared feature manifest.
  Windows and macOS read `defaults.json`, and nothing compared the two values:
  `test-recommended-defaults-rule.cjs` now compares every shared AI default.

## The other systems

| Fault                       | macOS                                     | Linux                                   |
| --------------------------- | ----------------------------------------- | --------------------------------------- |
| Damaged profile             | `set_user_profiles` refuses it            | `load_user_profiles` sets it aside      |
| Test that could not start   | Same fault when the send raised, repaired | `api_remote` answers every refused send |
| Ready state of the profiles | The manifest row is for Windows only      | The manifest row is for Windows only    |
| Build reason                | No build coordinator                      | No build coordinator                    |

## Measured

- The mutants of the changed lines are all settled: 46 on macOS, killed; 52 on
  Windows, 38 killed and 14 equivalent.
- `api_panel.lua` whole: 1442 mutants, 1433 killed, the others equivalent. Two of
  them were in an entry the tool refused for naming three lines; it names one now.
- The five Windows files whole: **not finished**. See `left.md` in
  `replay/repairs_ai_menu/` of the branch `coordination`.

## Seen, not repaired

- `api_entries.ahk`: the key check that follows a save acquires its request owner
  without a guard. A failure there throws after the entry was saved: the user is
  not told that the save held and that only its check did not run.
