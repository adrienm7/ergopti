<!-- common/tap_hold/data/SCHEMA.md -->

# The shared tap_hold.toml

Every driver keeps its tap-hold keys in one file, `tap_hold.toml`, with one
layout, and the manifest's rows in `config.toml` (maintainer decision of
2026-11-11, `docs/memory/maintainer-decisions.md`). A pair of files copied from
one OS to another works as it did, Cmd versus Ctrl aside.

| Home            | What it holds                                                                                                                                                                         |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `tap_hold.toml` | `[_meta]`, `[tap_hold]` `inherit_defaults` and the global delay, `[tap_hold.keys.<key id>]`, `[keyboards.<keyboard>]`, `[home_row]`, macOS `[karabiner]`                              |
| `config.toml`   | every `[[features.*]]` row: `[tap_holds]` `enabled`, `lone_modifier_tap_max_ms`, `sticky_timeout_ms`; the whole `[mod_combos]`; `[category_enabled]`; `[shortcuts.key_combination_*]` |

| Driver  | File                                 | Reader and writer                                                                                                    |
| ------- | ------------------------------------ | -------------------------------------------------------------------------------------------------------------------- |
| Linux   | `<config>/tap_hold.toml`             | `tap_hold/engine/loader.lua`, `tap_hold_writer.lua`, `tap_hold/engine/scope.lua`                                     |
| macOS   | `<config>/hammerspoon/tap_hold.toml` | `keyboard/engine/runtime/config.lua` through `tap_hold/engine/file.lua` and `common/tap_hold/engine/shared_file.lua` |
| Windows | `<config>/tap_hold.toml`             | `tap_hold/engine/loader.ahk`, `tap_hold_writer.ahk`, `tap_hold_migration.ahk`                                        |

`tap_hold.schema.json` (in `common/settings/data/config_schema/`) is the JSON Schema of
the file; `shared_file.toml` beside this page is the part of this
specification a reader needs as data.

## Version

`[_meta] schema_version` is the version of the file, migrated by the ordered
steps of `migrations.toml` (current version 1). A file without the stamp is
version 0. A driver that writes the file writes the stamp; a driver never
writes a file stamped newer than it knows, or one whose stamp is not a
non-negative integer, and reads such a file as it is.

## Ids

- A key is named by its catalogue id, `[tap_hold.catalog]` `id` in
  `defaults.toml`: `caps_lock`, `left_ctrl`, `left_option`, `space`, `enter`,
  `backspace`. Never by a driver's own spelling (`left_control`, `spacebar`,
  `return_or_enter`).
- A key combination is `<first>_then_<second>` over the same ids, the first key
  pressed first: `escape_then_tab`.
- A driver that has no such key or combination leaves the entry untouched.
- A Mac thumb key is written under the PC key at its place (maintainer
  decision TCL-004, « follow the position », `shared_file.toml`
  `[thumb_positions]`): `left_command` is `left_alt`, `right_command` is
  `alt_gr`, `right_option` is `right_ctrl`. Every driver reads an entry still
  under a Mac thumb id as that key, unless the file names the key too.
- An action is named by the id Windows and Linux bind (`enter`,
  `one_shot_shift`, `caps_word`). macOS translates its own spelling (`return`,
  `sticky_shift`, `capsword`) on read and write through the generated action
  catalogue's `tap_hold_spellings`, built from the one-to-one equivalents and
  `[karabiner_aliases]` of `common/shortcuts/data/actions/actions.toml`.

## Sections

### `[tap_hold]` (every driver)

| Field                     | Type    | Meaning                                                                                   |
| ------------------------- | ------- | ----------------------------------------------------------------------------------------- |
| `inherit_defaults`        | boolean | Windows and Linux: lay the file over the shipped keys. macOS writes every key it binds.   |
| `time_activation_seconds` | number  | The global delay, in seconds, in `0 < x <= 10`. Absent: `tap_hold.default_activation_ms`. |

A delay, global or of one key, is applied in whole milliseconds on the three
systems, half a millisecond upwards: `0.3005` waits 301 ms. The file keeps the
number as it was written.

`enabled`, `sticky_timeout_ms` and `lone_modifier_tap_max_ms` are `config.toml`
`[tap_holds]` rows (below). A copy left here by a build before config.toml
schema v22 is warned once as outdated and never read.

### `[tap_hold.keys.<key id>]` (every driver)

| Field                     | Type    | Meaning                                                                                                                     |
| ------------------------- | ------- | --------------------------------------------------------------------------------------------------------------------------- |
| `tap_action`              | string  | The action of a tap. `""` or absent: the key itself. `"none"` on Windows and Linux: nothing.                                |
| `hold_modifier`           | string  | The modifiers a hold holds, `+`-joined in the order of `shared_file.toml` `[modifiers] order`: `ctrl+shift`. `""`: no hold. |
| `hold_layer`              | string  | The layer a hold enters, one of `[tap_hold.hold_picker] layers`: `nav`.                                                     |
| `hold_action`             | string  | macOS only: a hold that is neither a modifier nor a layer, a macOS action id.                                               |
| `time_activation_seconds` | number  | The key's own delay, in seconds. Absent: the global delay.                                                                  |
| `enabled`                 | boolean | `false` switches the key off on every driver; a driver that rebinds the key removes it.                                     |

The tap-dance fields (every driver; the machine is
`common/tap_hold/engine/tap_dance.lua`). `{n}` is a number of taps, and the
most a dance counts is `max_tap_count` in `shared_file.toml` `[tap_dance]`, the
one place it is written:

| Field                 | Type   | Meaning                                                                                                                          |
| --------------------- | ------ | -------------------------------------------------------------------------------------------------------------------------------- |
| `tap_action_{n}`      | string | The action of `{n}` quick taps, from 2 to the maximum: what `tap_action` takes. Absent: the single tap, that many times.         |
| `hold_after_taps_{n}` | string | The hold after `{n}` taps, from 1 to one less than the maximum: a hold-picker id (`ctrl+shift`, `nav`) or a tap action run once. |

A field with a number outside its range is refused when the file is read: the
log and a notice name the key, the field and the maximum, and the rest of the
key applies.

The key's threshold is the term of every count: a press longer than it is a
hold, a gap longer than it ends the dance. A key with none of these fields
never waits for a second tap; one with them waits only while a later count
has an action, and not even then when every later count supersedes the tap
(`[tap_dance.superseded_by]`: Copy, then Cut). Another key struck in the gap fires the counted taps first;
struck under the key it takes the hold, except on the typing keys of
`[tap_hold.rollover]`, where it types the tap.

A hold is one of `hold_modifier`, `hold_layer`, `hold_action`; writing one
removes the other two. `cmd` and `fn` are macOS modifiers: Windows and Linux
warn once and hold nothing on a key that holds them, and keep its tap.
`alt_gr` is written for the macOS AltGr hold (`altgr`).

### `[keyboards.<keyboard>]`

The keyboards whose keys do something else than on the other keyboards. Linux
and macOS run it; Windows names a key's keyboard only once the key is
delivered, so it cannot, and leaves the table as it is.

| Field    | Type   | Meaning                                                                                                            |
| -------- | ------ | ------------------------------------------------------------------------------------------------------------------ |
| `name`   | string | What the menu calls the keyboard.                                                                                  |
| `keys`   | table  | `[keyboards.<keyboard>.keys.<key>]`: the fields of `[tap_hold.keys.<key id>]`.                                     |
| `chords` | table  | `<modifiers>_<key> = "<action>"`: `ctrl`, `alt`, `shift`, `super` in this order, then the key (`ctrl_shift_KeyA`). |

- `<keyboard>` is the model, `<vendor id>_<product id>` in lowercase
  hexadecimal (`046d_c31c`), or `built_in` for the computer's own keyboard. Two
  keyboards of one model share the entry. No serial number and no address is
  stored.
- `<key>` is the physical key's W3C `KeyboardEvent.code` (`CapsLock`, `KeyA`),
  never a catalogue id: the entry is of one physical keyboard, whose keys keep
  their code on every OS, where catalogue ids follow positions. A key without a
  code is its HID usage: `usage_000c_0184`, the page then the number, on the
  keyboard page (`0007`) or the consumer page (`000c`). Karabiner takes the
  number; Linux reads its evdev code in `hid_usage_keys.json`, and leaves the
  usages the kernel reports as one unknown key.
- A key named here is the whole key on that keyboard. Nothing of the general
  key or of the recommendation is laid under it; `enabled = false` gives the key
  back to the keyboard.
- Combinations and the navigation layer are common to every keyboard.
- An action runs under the binding `tap_hold__<keyboard>__<key>`, so its
  parameter is that keyboard's own.
- A key outside the tap-hold catalogue runs its tap at the press, once however
  long it is held, unless the tap is itself a key. While a modifier is held it
  is itself: `Ctrl+A` stays `Ctrl+A` when only `KeyA` is set.
- A chord is exactly its modifiers, held on any keyboard, and its key on this
  one. `AltGr` picks a level of the layout, so no chord has it; a modifier key
  ends none.
- On macOS, where Karabiner runs the keys, an action it has no keys for (play/pause,
  a screenshot) is relayed: the rule types the action's number on F17 and
  Hammerspoon runs it (`packages/features/keyboard/src/macos/engine/runtime/relayed_actions.lua`). A
  general tap-hold key keeps the actions of `actions.json`.
- The keys no layout types (F13, a media key) are in `keyboard_only_keys.json`,
  read only for a file that sets a keyboard apart. On Linux many keyboards report
  the media keys on a node of their own: it is read for a keyboard named here.
- The table needs no new file version: a build that does not know it keeps it
  through its own writes. Linux and macOS run every key those registries name
  for them, and the chords. What a build does not run stays in the file, and the
  log says so.

`common/tap_hold/engine/keyboards.lua` owns these names. The window that edits
the table is `common/ui/keyboards_editor`, its session `keyboards_editor.lua`.

### `[home_row]` (every driver)

The home row modifiers: a letter of the home row types itself when tapped and is
a modifier while held. Off until the user turns it on. The defaults, the bounds,
the keys of each hand and the ready-made orders are `home_row.toml` beside this
page; `home_row_settings.lua` reads the table and `home_row.lua` decides.

| Field             | Type    | Meaning                                                                                                                    |
| ----------------- | ------- | -------------------------------------------------------------------------------------------------------------------------- |
| `enabled`         | boolean | The home row keys are modifiers while held.                                                                                |
| `opposite_hand`   | boolean | A modifier acts on the keys of the other hand only; a key of its own hand makes both letters. On by default.               |
| `hold_ms`         | integer | How long a key held alone waits before it is its modifier.                                                                 |
| `prior_idle_ms`   | integer | A letter struck sooner than this after the one before is always a letter; `0`: no such rule.                               |
| `quick_tap_ms`    | integer | Tapped and struck again within this time, the key is its letter and repeats; `0`: no such rule.                            |
| `layer_one_shots` | boolean | While a layer is held, the home row keys are one-shot modifiers (« Callum mods »), in place of what the layer does there.  |
| `one_shot_hand`   | string  | Whose keys those are: `left`, `right` or `both`.                                                                           |
| `preset`          | string  | A ready-made order of `home_row.toml` `[presets]`. Absent: the system's own, which has Cmd on macOS on the finger of Ctrl. |
| `keys`            | table   | `[home_row.keys]` `<key> = "<modifier>"` (`ctrl`, `shift`, `alt`, `super`), the whole choice in place of a preset.         |
| `hands`           | table   | `[home_row.hands]` `<key> = "left"` or `"right"`: the keys the user types with the other hand than `home_row.toml` says.   |

- Keys are named by their W3C `KeyboardEvent.code`, so the same places work on
  every layout. `super` is the Windows key, Super, or Cmd.
- What decides, in this order: a real modifier or a layer is held, the other hand
  already holds one, the key was just tapped, or the user is typing: a letter at
  once. Else the letter waits: released first it is a letter, a key of the other
  hand struck and released under it makes the modifier, and so does `hold_ms`.
- Several keys of one hand add up. A key with no hand (Space, the arrows, the
  function keys) is for both. The middle columns belong to the index that reaches
  them: T, G and B to the left hand, Y, H and N to the right.
- A modifier nothing used and released within `lone_modifier_tap_max_ms` still
  types its letter.
- A key a keyboard sets apart (`[keyboards]`) is that keyboard's own there.
- The table needs no new file version: a build that does not know it keeps it.
- The window that sets and tries it is `common/ui/home_row`, its session
  `home_row_editor.lua`. It writes only what differs from the defaults.

`common/tests/corpus/home_row/` holds the streams every driver must decide alike
(`vectors.json`) and what each table must be read as (`settings.json`).

## The config.toml rows

### `[tap_holds]` (config.toml)

| Field                      | Type    | Meaning                                                                                                                            |
| -------------------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `enabled`                  | boolean | The Tap-Holds switch on macOS and Linux. Absent: the manifest default. Windows keeps its switch as `[category_enabled] tap_holds`. |
| `sticky_timeout_ms`        | integer | How long a one-shot Shift waits for its key, in ms. Absent: `tap_hold.one_shot_shift_timeout_ms`.                                  |
| `lone_modifier_tap_max_ms` | integer | How long a modifier key pressed alone still taps, in ms; `0` is the strict tap-hold.                                               |

### `[mod_combos]` and `[mod_combos.config.<pair id>]` (config.toml)

| Field                        | Type    | Meaning                                                       |
| ---------------------------- | ------- | ------------------------------------------------------------- |
| `enabled`                    | boolean | The key combinations switch. Absent: on.                      |
| `simultaneous_threshold_ms`  | integer | The longest gap between the two keys of a combination, in ms. |
| `symmetric`                  | boolean | `A then B` also fires `B then A`'s combination.               |
| `config.<pair>.combo`        | string  | The action of the combination. Absent or `"none"`: none.      |
| `config.<pair>.tap`, `.hold` | string  | macOS only: the action of the pair's tap and hold slots.      |

Every driver reads and writes this section in `config.toml`, beside the pair
taps and holds (`[shortcuts.key_combination_taps]` and `_holds`) and the
`[category_enabled] key_combinations` switch. A `[mod_combos]` left in
`tap_hold.toml` by a build before schema v22 is warned once and never read.

### `[karabiner]` (macOS only, tap_hold.toml)

`integration_enabled`, `runtime`, `close_other_instances`: « Ergoptia uses
Karabiner » and the runtime choice (ADR 011). Windows and Linux never read or
write it.

## Writing

A driver writes only the leaves it owns and changed, and keeps every other
section, key, field and spelling: a file carried between machines keeps the
settings of every driver. A hold chosen on Windows or Linux replaces a macOS
`hold_action`, and a key rebound on any driver loses an `enabled = false`. Two writes replace the whole file: the macOS
« Restore » that clobbers an unparseable file (`save_user_config` with
`overwrite_corrupt`) and the first save over no file at all.

## Old files

The old homes move once:

- macOS `hammerspoon/config_karabiner.toml` (`migrations.toml`
  `[legacy_imports.hs]`): translated by `shared_file.from_karabiner`,
  published as `tap_hold.toml`, then renamed `config_karabiner.toml.migrated`.
  Only while `tap_hold.toml` does not exist; the macOS boot runs it before it
  versions config.toml.
- macOS and Linux `tap_hold.toml` `[tap_hold]` `enabled`, `sticky_timeout_ms`,
  `lone_modifier_tap_max_ms` and `[mod_combos]`: step `v21_to_v22` of
  `common/settings/data/config_schema/migrations.toml` (op `import_companion`) copies
  them into config.toml where it holds none, after config.toml's own backup,
  then deletes them from tap_hold.toml line by line after a backup
  `tap_hold.pre-v22-<stamp>.toml` beside it. The config.toml stamp makes it
  run once.
- Windows kept these rows in `config.toml` already: nothing moves.
- macOS `[mod_combos.config.<key>_then_caps_lock] tap`: step `v30_to_v31` (op
  `set_if_absent_when`) writes `caps_word` once for a pair without a value
  whose first key holds the navigation layer or AltGr here, or is right Option
  without a tap-hold. Those keys started CapsWord by a fixed rule; the pair's
  own setting decides now, so « none », chosen later, stays. The step reads
  tap_hold.toml and leaves it unchanged: an absent or malformed file holds
  nothing, as for the driver. A `config.toml` written by hand without a
  `schema_version` counts as current and is not migrated.

## Cross-driver corpus

`common/tests/corpus/tap_hold_shared_file/` holds, for each driver, the
`tap_hold.toml` its writers write (`<driver>_written.toml`) and the config.toml
rows written beside it (`<driver>_written.config.toml`), and what each driver
must read from every pair (`expected.toml`, `[reads.<name>.<driver>]`). Each
suite pins its own `tap_hold.toml` byte for byte and its own rows as values,
and reads the three pairs with its own readers: Linux
`tests/unit/keyboard/tap_hold/test_shared_file.lua`, macOS
`tests/unit/keyboard/engine/config/test_tap_hold_shared_file.lua`, Windows
`tests/unit/keyboard/engine/tap_hold/test_shared_file.ahk`; the layout
of every pair is pinned by `common/tests/lua/keyboard/tap_hold_shared_file_contract.lua`.
