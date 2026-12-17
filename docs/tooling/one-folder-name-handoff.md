<!-- docs/tooling/one-folder-name-handoff.md -->

# One folder name: handoff

## Since 2026-12-16: the application's name, from `app.former`

These migrations are permanent infrastructure (maintainer decision,
2026-12-17): they are driven only by `products.json` `current` and `former`,
spell no application name and have no removal date. A later rename adds the
replaced names to `former` and the same code moves their folders, App Cloner
profiles and shortcuts, and the Windows storage registry key.

Every app-owned folder now takes the application's name (`Ergoptia` on macOS
and Windows, `ergoptia` under every XDG base), resolved from
`manifest/products.json`; the sections below describe the earlier single name
and stay as its record. Each driver's migration moves every former folder name
(`app.former`, newest first: the single-name `Ergopti`/`ergopti` folders, then
the `ErgoptiPlus`/`ergopti_plus` ones) in every place the application keeps a
folder; the custom-logs rename is retired (a custom `LogsDirPath` is the
user's), and a refused move stops the start with
`startup.folder_migration_failed`. The checks below apply with the new name:
after the first start of 1.2.1, `~/Library/Application Support/Ergoptia`,
`~/Library/Logs/Ergoptia`, `~/.config/ergoptia` (macOS),
`%LOCALAPPDATA%\Ergoptia` (Windows) and `~/.config/ergoptia`,
`~/.local/state/ergoptia`, `~/.local/share/ergoptia` (Linux) hold the data, the
`Ergopti` and `ergopti` folders are gone, and the log lists each move.

TODO item "One folder name for Ergopti on the three OS", maintainer decision of
2026-11-03: `Ergopti` on macOS and Windows, `ergopti` under every XDG base on
Linux, no "Plus" in folder names, each driver's data under one root named once,
and the old folders migrated once at boot with a backup. Branch
`next/one-folder-name`, rebased on `origin/dev` on 2026-11-04.

## Target layout

All folders come from `_shared/core/fs/data/paths/app_dirs.toml`.
`tools/codegen/codegen-app-dirs.cjs` turns it into `_shared/core/fs/engine/app_dirs.lua`,
`windows/_generated/app_dirs.ahk` and `AppDirs.generated.swift`; Node tools and
tests read it through `tools/test/lib/app-dirs.cjs`; PowerShell and Python
read the TOML itself.

| OS      | Root and purpose folders                                                                                                                                                                                                                                                                      |
| ------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| macOS   | `~/.config/ergopti/` (the default configuration, since 2026-12-01), `~/Library/Application Support/Ergopti/` (paths.toml, `control/`, managed runtimes, locks, LeaseGuardian, pty-sources, RemapRuntime), `~/Library/Logs/Ergopti/`, `~/Library/Caches/Ergopti/`                              |
| Windows | `%LOCALAPPDATA%\Ergopti\` (paths.toml, `config\`, `logs\`, `cache\`, `control\`, `updater\`, `updates\`, `diagnostics\`, `bundle\`, `_generated\`, `field-run\`, `ollama\`)                                                                                                                   |
| Linux   | `$XDG_CONFIG_HOME/ergopti` (config, storage.json, api_keys.json), `$XDG_STATE_HOME/ergopti` (logs, agent_learning.json, llm_thinking_refused.json), `$XDG_DATA_HOME/ergopti` (metrics, managed Ollama), `$XDG_CACHE_HOME/ergopti` (updater ETags), `$XDG_RUNTIME_DIR/ergopti` (control, lock) |

The Windows managed Ollama runtime is `%LOCALAPPDATA%\Ergopti\ollama` (maintainer
decision, 4 November). `Open-OllamaManagedRoot` creates it with a protected
DACL (the user and SYSTEM only) and admits it only below a direct
LocalApplicationData child that is not a reparse point and grants no write,
delete, re-permission or take-ownership right to any principal but the user,
SYSTEM and Administrators; that parent is held open without DELETE sharing.
`test_ollama_install_files.ps1` weakens each ACL on the real folders and
expects a refusal.

One deliberate exception, documented in the TOML:

- **macOS owned Karabiner runtime** keeps `ErgoptiPlus`
  (`[owned_runtime.macos]`): the root-owned
  `/Library/Application Support/Ergoptia/**` tree and the per-user
  `~/Library/Application Support/Ergopti/karabiner` are compiled into the
  patched C++ sources (`remap_runtime_patch.py`) and the pending runtime
  artifact (TODO item 31). Rename them in the change that rebuilds the
  runtime; `tools/test/test-legacy-folder-names.cjs` exempts exactly these two
  spellings.

The log file prefixes `ErgoptiPlus_`, the app and script names and the bundle
ids `fr.ergopti.*` are not folder names and are unchanged.

`tools/test/test-legacy-folder-names.cjs` reads every tracked text file but the
owners and `docs/audits/`: it fails on an old spelling from the `[migration]`
tables and on a root followed by the name in another case or with "Plus"
(`~/.local/state/Ergopti`, `~/Library/Logs/ergopti`, `%LOCALAPPDATA%\ErgoptiPlus`).
The maintainer's note of 2026-11-25 (the dev logs are in
`~/.local/state/ergopti/logs`, without "\_plus", where v1.0.9 used
`~/.local/state/ergopti_plus/logs`) is this rule: the Linux migration moves the
old folder at the first boot of a dev or later build.

## One-time migration

The shared core is `_shared/settings/engine/migration/legacy_folder_migration_core.lua`, replayed from
`_shared/tests/corpus/paths/legacy_folder_migration_vectors.json` by the Lua
contract (macOS, Linux) and by
`windows/tests/unit/settings/engine/migration/test_legacy_folder_migration.ahk`
(on a private tree under `A_Temp`). Rules:

- A move is a rename and never overwrites. An empty destination folder gives
  way. An entry whose destination holds something is renamed into
  `<root>/before-folder-migration/<its old path below its base>` and logged as
  a warning, so every old folder empties and is removed and the next boot has
  nothing to do. Only a taken backup slot or a failed rename keeps an entry in
  place, with a warning naming both paths.
- A paths.toml whose ConfigDirPath or LogsDirPath named an old default folder
  is rewritten, after its previous text is kept as
  `paths.toml.before-folder-migration` (never replaced).
- A custom logs folder whose last name is exactly the old folder name (or its
  application-named subfolder, as the logs owner saves it) becomes the same
  parent's `Ergopti` (`ergopti` on Linux), and the logs written into its
  application-named subfolder move there; the user's own entries of the old
  folder stay, and any other custom folder is kept (validated by the
  maintainer on 2026-11-13). macOS and Windows rewrite LogsDirPath, Linux the
  `paths.logs_dir` setting.
- Every outcome is logged through the central logger.

Drivers:

- **macOS** `core/fs/adapters/legacy_folder_migration.lua`, from `init.lua` before
  `config_paths`: every entry of `ErgoptiPlus/` (paths.toml, RemapRuntime and,
  since 2026-12-14, the stale locks, LeaseGuardian and pty-sources too), then
  the emptied folder is removed; `~/.config/ergopti_plus` to `~/.config/ergopti`,
  and every entry of `~/Library/Logs/ergopti_plus`,
  `~/Library/Caches/ergopti_plus` and `~/Library/Application Support/ergopti_plus`.
  Only `ErgoptiPlus/karabiner`, the owned runtime's home, stays while
  `[owned_runtime.macos] folder_name` names that folder; it moves once the
  rebuilt runtime names the Ergopti root.
- **Linux** `settings/engine/migration/legacy_folder_migration.lua`, from `ergopti_hotstrings.lua`
  before the logger sink: each XDG base's `ergopti_plus` merges into its
  `ergopti`; the backup is `<base>/ergopti/before-folder-migration/`.
- **Windows** `settings/engine/migration/legacy_folder_migration.ahk`, from `boot.ahk` before the
  transition recovery and never under the startup smoke: the Roaming
  `%APPDATA%\Ergopti\paths.toml` and the `bootstrap.log` those builds wrote
  beside it (into `%LOCALAPPDATA%\Ergopti\logs`), `%USERPROFILE%\.config\ergopti_plus`, every
  entry of `%LOCALAPPDATA%\ergopti_plus`, then `ergopti_plus_ollama` and the
  `Ergopti-ollama` sibling into `%LOCALAPPDATA%\Ergopti\ollama` (the second one
  to the backup when the first already moved).

The migration was first meant for the maintainer's machines only and to be
deleted once they were moved (superseded on 2026-12-17: it is permanent), but the stable Linux v1.0.9 still writes the
`ergopti_plus` folders under each XDG base (a field log of 2026-11-25 showed
`~/.local/state/ergopti_plus/logs` beside `~/.local/state/ergopti/logs`). It
stays until no supported stable release writes the old folders; a user who
runs the stable build after a newer one gets the old folder moved, or backed
up whole, at every boot of the newer one.

## What the maintainer checks on each machine

- **Windows:** after the first boot, `%LOCALAPPDATA%\Ergopti\logs\` holds the
  "Moved legacy folder entry" lines; `%APPDATA%\Ergopti`,
  `%USERPROFILE%\.config\ergopti_plus`, `%LOCALAPPDATA%\ergopti_plus` and
  `ergopti_plus_ollama` and `Ergopti-ollama` are gone; `%LOCALAPPDATA%\Ergopti\config\` holds the
  configuration; anything under `%LOCALAPPDATA%\Ergopti\before-folder-migration\`
  was a clash to look at.
- **macOS:** after the first launch, `~/Library/Application Support/Ergopti/`
  holds `paths.toml` and `RemapRuntime/`, and the configuration is in
  `~/.config/ergopti/` (see the 2026-12-01 move below); the old Logs, Caches and
  `ergopti_plus` support folders are gone; `ErgoptiPlus/` holds only
  `karabiner` (the owned runtime's home, until its rebuild) or is gone.
- **Linux:** `~/.config/ergopti_plus`, `~/.local/state/ergopti_plus` and
  `~/.local/share/ergopti_plus` are gone; the daemon log lists each move;
  delete the old ETag files `~/.cache/ergopti_updater_etag_*.txt`.

## macOS configuration folder moved to `~/.config/ergopti` (2026-12-01)

Maintainer decision: the macOS default configuration folder is
`~/.config/ergopti` (lower case like the Linux XDG one), no longer
`~/Library/Application Support/Ergopti/config`. Windows and Linux are unchanged.
`app_dirs.toml` `[config.macos]` declares it (`{xdg_app}`), `[migration.macos]`
`previous_config` names the folder it replaces, and `paths.toml` stays in the
support root. Logs and caches stay where macOS puts them.

- The move is the macOS legacy folder migration's: one rename at boot, only for
  a user who kept the default (`ConfigDirPath` absent, empty, or resolving to
  the new default, judged by `config_paths.config_override_is_default`). A
  custom `ConfigDirPath`, including one that spells an old default, or a
  `paths.toml` that cannot be read, leaves every folder untouched: no move, no
  copy, no marker, no `~/.config/ergopti`; one INFO line (WARN when unreadable)
  says the migration was skipped.
- A taken destination is never replaced: the old folder is renamed into
  `<support>/before-folder-migration/Library/Application Support/Ergopti/config`
  with a warning. A rename the system refuses (for example `~/.config` on
  another volume) keeps the old folder and warns; the next boot retries.
- `<support>/config-moved-to-dot-config.txt` records where the configuration
  went; it is written once, and a second boot moves and writes nothing.
- The oldest default (`~/.config/ergopti_plus`) now moves straight to
  `~/.config/ergopti` under the same rule. `paths.toml` `ConfigDirPath` is
  never rewritten by this migration.
