# ErgoptiPlus — macOS driver (Hammerspoon / Lua)

The macOS implementation of ErgoptiPlus.

> **The three driver trees do not currently mirror each other** (18.9 % tree
> identity, measured). Use the cross-driver path table in
> [`docs/ERGOPTI_PLUS.md`](../../../../docs/ERGOPTI_PLUS.md) §2.1 to locate the
> counterpart of a file; making the trees identical is invariant I1, measured
> and ratcheted by `tools/test/test-driver-tree-parity.cjs`.
>
> Name collision to know first: `tap_hold/engine/` is the **hotstring expansion
> engine** here, while on Windows the same path is the **physical layout remap**.
> The layout remap lives in `tap_hold/engine/` plus
> `tap_hold/engine/{layout_install,input_sources}.lua`.

## Install with Homebrew

Releases are published as casks in the
[`adrienm7/homebrew-ergopti`](https://github.com/adrienm7/homebrew-ergopti) tap,
one cask per update channel of
[`packages/services/updater/catalog/common/channels.json`](../common/updater/data/channels.json):

```bash
brew tap adrienm7/ergopti
brew install --cask ergoptia           # main (stable) channel
brew install --cask ergoptia@dev      # dev channel: every X.Y.Z-dev.N prerelease
```

- **Channel.** The cask installs that channel's newest build, and a build
  follows its own channel until another one is picked in the app's About menu.
  The two casks conflict: to switch, `brew uninstall --cask ergoptia@dev`
  then `brew install --cask ergoptia` (or the reverse); the settings in
  `~/.config/ergoptia/` stay. A channel chosen in
  the About menu is kept in `config.toml` and wins over the installed build's
  channel. The stable cask
  exists once the first stable release is published.
- **Updates.** Two paths update the same app. `brew upgrade` updates it with
  the other casks: brew quits the app, replaces it and relaunches it if it was
  running. The app also keeps updating itself (Sparkle): _Check for updates_
  in its About menu, and automatic checks at the frequency chosen there. After
  an in-app update, the next `brew upgrade` reinstalls that same version once,
  since brew only knows the version it installed itself.
- **Gatekeeper.** The app is not notarized; the cask clears its quarantine
  flag after installing, as the manual `xattr` step does.
- **Rename (1.2.0).** The casks were `ergoptiplus` and `ergoptiplus@dev` before
  the app became Ergoptia. The release job writes `cask_renames.json` to the tap,
  so `brew upgrade` moves an installed old cask to `ergoptia` or `ergoptia@dev`.
- **Uninstall.** `brew uninstall --cask ergoptia` removes the app;
  `--zap` also removes the Ergoptia folders
  (`~/Library/Application Support/Ergoptia/`, `~/.config/ergoptia/`,
  `~/Library/Logs/Ergoptia/`, `~/Library/Caches/Ergoptia/`, which also holds the
  owned Karabiner runtime's per-user `karabiner` folder), and the launcher's
  preferences and caches.

The release job (`Publish Homebrew cask` in
[`ci-release.yml`](../../../../.github/workflows/ci-release.yml)) renders the released channel's
cask with [`tools/build/macos/release/homebrew-cask.cjs`](../../../../tools/build/macos/release/homebrew-cask.cjs)
and pushes it to the tap. It needs the `HOMEBREW_TAP_TOKEN` repository secret:
a fine-grained token with _Contents: read and write_ on
`adrienm7/homebrew-ergopti` only. Without it the release still publishes and
warns that the tap kept its previous cask.

## Entry point

`init.lua` is the driver entry: it requires the modules, wires shared state, and
runs the boot sequence. Like the Windows entry it holds orchestration only —
feature logic lives in the modules it loads.

## Layout

| Path                 | Role                                                                                                                                                                                                      |
| -------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `init.lua`           | Thin entry: module wiring + boot sequence.                                                                                                                                                                |
| `adapters/`          | OS-isolation layer — every `hs.*`, `io.open`, `os.execute` call lives here (one file per port). The purity guard `tests/meta/architecture/test_port_adapter_coverage.lua` enforces it.                    |
| `lib/`               | Infrastructure & domain helpers (no UI windows).                                                                                                                                                          |
| `modules/<feature>/` | One folder per feature (`gestures/`, `keystats/`, `llm/`, `keymap/`, `karabiner/`, …).                                                                                                                    |
| `ui/<window>/`       | One folder per UI window (`menu/`, `tooltip/`, `onboarding/`, `changelog/`, `wpm/`, `model_browser/`, `hotstrings_config_window/`, `hotstring_editor/`, the webview editors, …), each with an `init.lua`. |
| `data/`              | Pure data + `generate_models.py` (MLX model-list codegen) and its `pyproject.toml` / `uv.lock` venv pins.                                                                                                 |
| `tests/`             | `meta/` (source-introspection + port-coverage guards), `unit/`, `helpers/`, `stubs/`.                                                                                                                     |

> AI runtimes: neither is bundled, and neither is fetched at startup, when the
> AI is enabled with another backend, or after an update. The first selection
> of the MLX backend runs `ai/engine/ensure-mlx-deps.sh`, which builds the
> venv from the pinned `pyproject.toml`; later selections reuse it. When its
> packages stop importing (a `uv.lock` bump in an update, a partial venv), the
> model check marks it not installed and the next MLX selection rebuilds it.
> A backend row switches only after its runtime install succeeds. The first
> selection of the Ollama backend reuses Ergoptia's own installed runtime
> (`ai/engine/ollama/binary.lua`; a user's own Ollama is never used) or offers
> to install it (`ai/engine/ensure-ollama-native-deps.sh`).
> `ai/ui/menu/runtime_install_offer.lua` is the only caller of the
> checkers' install entries. `ai/engine/local_servers/mlx_deps_checker.lua`
> resolves its script relative to the Hammerspoon root, so moving these files
> requires updating their path resolution — the Lua unit suite does not exercise
> the bash/venv runtime.

## Running the tests

```
lua tests/run.lua
```

Pure-Lua unit/meta tests run headlessly with stubbed `hs.*`. The canonical
commands for every layer live in [`../../../../docs/TESTING.md`](../../../../docs/TESTING.md).

## Conventions

Repository-wide delivery rules live in [`AGENTS.md`](../../../../AGENTS.md), macOS
semantics in the
[`hammerspoon-driver` skill](../../../../.agents/skills/hammerspoon-driver/SKILL.md),
and logging in the shared [`logger contract`](../common/core/logger/data/SPEC.md).
Hard-won gotchas live in
[`../../../../docs/memory/README.md`](../../../../docs/memory/README.md). Work that is
known but not done lives in the gate that measures it: each ratchet under
`tools/test/` carries its own count and, in its header, what would move it.

## Generated files

`_generated/` holds what the build writes for this system; never edit it by hand.
`tools/build/generators/generators.cjs` names the script of each file, and `npm run gen`
runs them all. What a reader may miss:

- `config_template.toml` has no reader at run time: it is this system's projection of the
  common template, checked against its schema and shipped in every `.app`. The field launch
  gate and the start-up test seed a neutral configuration with it.
- `registry_limits.lua` holds the byte limits of the modules that load before
  `infra.timings`: the log transport, the TOML cache and the shell runner.
- Every entry of `features_manifest.lua` carries a `description_key` that only the Windows
  menu reads. It stays because `tools/test/test-manifest-parity.cjs` compares the two files.
- There is no `terminators.lua`: the catalogue is generated once, in the `layouts` package,
  and `hotstrings/engine/expander/terminators.lua` gives access to it.
- There is no `prompt_builder.lua`: this driver requires the shared Lua module. AutoHotkey
  cannot, so only Windows has a generated copy.
