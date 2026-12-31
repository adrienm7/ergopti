<!-- apps/ergoptia/docs/memory/macos-hammerspoon.md -->

# macOS and Hammerspoon memory

### published-startup-needs-real-dependencies

The launcher alert `Embedded Hammerspoon stopped unexpectedly with exit code 0`
can hide a Lua startup failure; inspect the managed Lua error log as well as
`~/Library/Logs/Ergoptia/launcher.log`. The published v0.0.0-dev.126 archive
reproduced this on macOS in run `34865561172`: `log_transport` required LuaSocket,
but Hammerspoon 1.1.1 does not ship it. Injecting `bootstrap_socket_factory` in
unit fixtures cannot verify that distribution dependency. Test the extracted
archive with the real launcher and runtime, require completed onboarding or UI
startup, and keep watching both processes after the first log appears. The old
smoke test stopped at log creation and missed the subsequent abort; keeping an
`open -W` helper alive did not establish startup readiness.

### project-packaged-launch-gate-user-states

Three packaged-app launch failures escaped a green CI because every smoke
test started from a pristine runner: an arm64-only launcher, a legacy
`ConfigDirPath = "~/..."` in paths.toml (dev.108 to dev.117), and a
`hammerspoon/logs` folder that is a symbolic link (users version their config
in Git). The last one was an `O_NOFOLLOW` open of the final component in the
native log sink; Hammerspoon reports exit code 0 even after Lua `os.exit(1)`,
so the launcher could only say "stopped unexpectedly with exit code 0".
The `launch` job of `.github/workflows/ci-macos.yml` now runs
`tools/diagnostics/macos_launch_gate.py` on the archive that `package-macos`
built in the same run, installed over those user states. A run that does not
publish uses the `ci` profile on Apple silicon; a release run uses the `release`
profile on Apple silicon and macos-15-intel, against the archive that ships.
Apple silicon spans two versions: its last lot runs on macOS 26 (macos-latest),
the others on macos-15, and `testbuildCells` in `tools/ci/verdicts/macos-stage-roles.cjs`
refuses a macOS 26 lot holding `clean` or `karabiner_config`, whose deferrable
AppleEvent receipts name only the two macOS 15 runners. Either
way a failed launch fails the macOS lane, and `Release` needs that lane.
The launcher XCTest appends to the real
`~/Library/Logs/Ergoptia/launcher.log`, while `macos-release-launch.py`
refuses to judge a launch over an existing launcher log. It therefore runs in
the E2E cell `Launcher XCTest and native probes (macOS 26)` (role
`launcher-native` of `tools/ci/verdicts/macos-stage-roles.cjs`) on a runner of its own,
never on the Build runner that smoke-tests the release archive; Build only
builds, packages and signs behind that crash-on-launch smoke test
(`test-macos-stage-roles.cjs` refuses any other test step in it, the cold MLX
bootstrap included). The macOS 26 lot receives that cold bootstrap after its
scenarios, from an application it builds, once the runner is restored, so its
launcher log never meets a launch verdict. Any new step that runs launcher code on a runner that later launches the
packaged app must leave that folder absent.
Add a scenario to `SCENARIOS` there for every new launch failure that depends
on existing user state: `--print-matrix` derives both profiles from it, and
only `RELEASE_ONLY_SCENARIOS` stay out of the `ci` profile. Hosted runners
cannot grant Accessibility without interactive approval, so healthy scenarios
omit config.toml and complete at the first-run wizard; `configured_symlink` alone
has one, and its boot must complete without the permission
(project-macos-boot-without-accessibility). The menu Quit row remains outside the
gate. v0.0.0-dev.128 passed them all
and still vanished for a user with config.toml: the untrusted packaged runtime
(its own identity, never asked because onboarding was skipped) died at the
first eventtap, and the launcher took the exit status 0 after logger readiness
for a Quit. Never infer a clean exit from Hammerspoon's status: every fatal Lua
path writes `diagnostics/adapters/boot_fatal.lua`'s report, which the launcher turns into
a modal alert, and `plain_open` launches without `open -n`. Logs left the configuration folder
(2026-09): `symlink_logs` keeps a legacy linked `hammerspoon/logs` that must
stay untouched, `symlink_logs_dir` points LogsDirPath through a link and checks
the picked folder keeps its permissions, and `dangling_logs` is a LogsDirPath
link to nothing that must be refused by name. To see where a boot stopped, read
`~/Library/Logs/Ergoptia/boot_journal.log` (`[logs.macos] boot_journal`, the default logs folder, beside
launcher.log; it was the shared `/tmp` root until 2026-09 and `ErgoptiPlus_boot.log` until the topical
sub-files were retired on 2026-11-25, a name the retention sweep now deletes): every `Boot.stage`/`Boot.mark` pair is appended
there synchronously by `core/logger/adapters/boot_journal.lua` (and to launcher.log until
the native logger commits); the last START without SUCCESS is the stage. Log folders are resolved once with
realpath and opened with `O_NOFOLLOW_ANY` (`OwnedLogDirectory.swift`); never
reintroduce a final-component-only no-follow check on a user folder.
A package built without `SPARKLE_PUBLIC_KEY` (empty `SUPublicEDKey`) opens a
Sparkle updater error at launch; while it is up, the launcher's blocks
dispatched to the main queue from its worker and exit-monitor queues did not
run in CI, so logger readiness, refusals and even child death went unobserved
(run 35661113100: the keyless package red, the keyed one green). Every package
the gate judges must embed the public key.

### project-launch-gate-native-features-without-consent

Hosted macOS runners attribute every AppleEvent from the job to the runner's
`hosted-compute-agent`, and its Automation consent dialog is never answered:
`osascript ... execute lua code` against the packaged runtime only ever timed
out after 10 s in `AESendMessage` (runs 37859679168, 37862861495, 37868449649),
and a later no-prompt send then returned -1712 because the earlier prompted
send had left the dialog open. The launch gate therefore never drives the
runtime through AppleEvents for a feature. The delayed-timer, Karabiner and
Script features run through `hs_native_bootstrap_probe.py`, which points
`MJConfigFile` at an owned startup file after the managed launch quits and
exchanges ready/admit/settled/feature files. The only AppleEvent check is the
first event the gate sends, a no-prompt send from
`native_appleevent_probe_sender.c` that must answer exactly -1744
(errAEEventWouldRequireUserConsent). Never send a prompting event to the
runtime before it. The Karabiner budget scales with its variant count because
Intel runners exceed the 10 s that arm64 meets. Each variant journals its
duration to `feature.json.progress`, so a timeout still reports how far it got.

### project-macos-bundle-payload-is-declared

`Contents/Resources/apps` holds only what
`tools/build/macos-bundle-manifest.json` declares, staged from tracked files by
`tools/build/macos-bundle-payload.cjs`, whose `stage` command refuses a local
build while an untracked, non-ignored file the payload would ship exists (git
add or ignore it first); `test-macos-bundle-payload.cjs` scans
the staged Lua, shell, JavaScript and HTML for every path they read. A file
whose name is joined at run time (the logos, the onboarding preview, the MLX
`pyproject.toml`/`uv.lock`) is invisible to that scan: add its reader to
`CURATED_READS`, never a `cp` into the static root. Karabiner-Elements is not
vendored: `keyboard/engine/runtime/onboarding.lua` downloads the pinned DMG, and the
49 MB installer the app carried until v0.0.0-dev.146 had no reader. Do not
strip `docs.json`/`lua.json` from the embedded Hammerspoon: `_coresetup.lua`
requires `hs.doc` at startup, which registers both files. Ollama is not
bundled either (the guard rejects `Tools/Ollama` in the build script).

### project-macos-helpers-never-show-a-dock-tile

The main bundle keeps `LSUIElement` false (notification badges), so every
launcher role that reaches AppKit (`--permission-drag-panel`, the uninstall
alert) starts as a regular app and can flash a Dock tile before it switches
to `.accessory`. One start is harmless; a start in a loop is the blank tile
that flickered twice a second on 2026-12-20 when the assistant's 500 ms follow
timer relaunched an icon that kept exiting with 0. Two rules follow. Every
automatic relaunch of a helper goes through
`common/core/process/engine/relaunch_breaker.lua` or a named bound pinned in
`tests/meta/lua_safety/test_helper_relaunch_bounds.lua`; a refused admission
stays silent because its caller is often a timer. Every other bundle the build
produces or installs declares `LSUIElement` or `LSBackgroundOnly`:
`tools/build/macos_background_bundles.py` checks the real output of both app
builds and the runtime workflow, and `test-macos-background-bundles.cjs` makes
a new bundle name fail until it is classified. Launch Services reads the
string "1" as true (Sparkle's `Updater.app` writes it that way). The
installer plist lives in `owned_runtime_product_build.py`, whose hash is
pinned in a chain (`remap_runtime_build.py` → `operational_core_source.py` and
`remap_runtime_sdk_test.py` → `receive_core_sdk.py` → `run_core_sdk.py`):
refresh every link when it changes.

### project-macos-app-icon-follows-the-grid

macOS 26 draws a bundled app icon in its own rounded shape only when no pixel
lies outside the app icon grid's body (1024 px canvas, 824 px continuous-corner
body, transparent 100 px margin); otherwise Finder, the Dock and Quick Look
shrink it onto a gray or white rounded plate. The full-bleed square logo did
exactly that (field report 2026-11-23). `Ergoptia.icns`, shared by the
launcher and the embedded Hammerspoon, is built from
`apps/site/src/web/static/img/logo/logo_macos_app_icon.png`, which
`tools/codegen/app/codegen-macos-app-icon.cjs` renders from
`logo_simple_square.svg`; change the logo there and regenerate, never feed
`build_icon` a square image. The body must stay opaque: a translucent seam or a
drop shadow outside the body counts as content past the shape.
`test-macos-app-icon-shape.cjs` pins both. If a macOS 26 Mac still shows the
plate, the next step is an Icon Composer `.icon` compiled by Xcode 26 `actool`
into `Assets.car` with `CFBundleIconName`, keeping the `.icns` for macOS 11-15.

### project-macos-python-is-chosen-by-its-slices

`/usr/bin/python3` is the xcode-select shim: it runs the python3 of the active
developer folder (DEVELOPER_DIR, `/var/db/xcode_select_link`, Xcode, then the
Command Line Tools), whatever processor that copy was built for. dev.155 ran it
at every boot for the input-source probe, and on an Apple silicon Mac migrated
from Intel macOS started it under Rosetta and posted "support for Intel-based
apps is ending … Python". Nothing at boot may run Python (the probe reads
`defaults read` through `core/fs/engine/openstep_plist.lua`), and every helper takes
its interpreter from `ai/adapters/python_interpreter.lua`, which reads Mach-O
slices without executing anything and refuses one without the native slice;
a refusal opens `ai/ui/python_runtime_offer.lua`. Never start `python3` by a
fixed path or PATH, and never run an interpreter to ask its architecture.
Unit tests get the real resolver over a modeled Mac through
`helpers.load_with_stubs` (`HEALTHY_PYTHON`); the boot harness declares each
spawned executable's slices and fails on E2E_ROSETTA (`hardening-h-no-rosetta`).
The App Cloner's own scripts still run `python3` from PATH/`/usr/bin`.

### project-macos-download-children-read-the-system-network

A child of Hammerspoon has no relay variables, and uv, Python and Ollama's
Go client never read the macOS network settings; uv also trusts its bundled
Mozilla roots unless told otherwise, and `SSL_CERT_FILE` overrides every
store. The MLX installer exported `SSL_CERT_FILE=/etc/ssl/cert.pem`, so behind
a TLS-inspecting company relay uv and curl refused every download ("error
sending request for url"), and a company filter denying uv network access
("tcp connect error: Operation not permitted") read as a file permission.
Every macOS download child now sources `apply_system_network` from
`ai/engine/network-retry.sh` (the scripts directly, the Ollama service and
the MLX model download through `ai/engine/api/network_env.lua`): relay from
`scutil --proxy`, loopback always in NO_PROXY, `UV_SYSTEM_CERTS=1`, and never
a CA file: an inherited `SSL_CERT_FILE` or `SSL_CERT_DIR` is unset with one INFO
line, the launcher's `--managed-http` and `--managed-bootstrap-download` roles
unset both in `main.swift` before reading their environment, and the managed
daemon owner (`managed_ollama_serve.py`) seals its network snapshot with
`capture(..., inherited_trust=False)`. The Go `native_http` package reads trust
only from that sealed snapshot and stays policy-neutral: a GOOS-wide ignore in
Go also closed the anchor channel of the native model receiver, whose fixture
registry pull then failed with `certificate`. Only fixtures that own their
anchor (the wire-test entry point, `macos_managed_ollama_receiving.py`) pass
`inherited_trust=True`. uv comes from its pinned PyPI wheel (`uv-release.sh`), and a native
Python 3.11–3.14 builds the venv without the managed interpreter download from
GitHub. Failures use the shared classes (certificate, proxy, host_blocked,
offline) and `network.failure.*` sentences with their actions. Never log the
word "proxy" in a normal line: the shared classifier matches it bare. A stock
Ollama daemon Ergoptia starts reads only HTTPS_PROXY, so under a PAC-only
network `network-retry.sh` asks the launcher role `--managed-proxy-route` for
the registry origin (`resolve_system_route_for_probe`, enabled by
`pac_probe_url` of the prelude) and exports the first route, or nothing for
DIRECT. A lookup that fails at a stage of `proxy_policy.json`
`pac_unavailable_fallback` (the PAC or WPAD could not be fetched or evaluated)
goes direct with one WARNING and a `__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:<stage>`
marker the Lua callers read to name both causes if direct fails too; any other
stage, a PAC-named relay that fails, or an unnamed failure stays refused, and an
inherited relay never reaches the lookup. The Swift worker, the spool and the
Python receiver gate on the same generated list. Only the failing stage code
is logged, never the route.

### project-managed-ollama-native-hooks-follow-the-pinned-source

`tools/build/build-macos-managed-ollama.py` patches exact upstream snippets,
gated by the SHA-256 preimages in `managed_ollama_runtime.json`; a release
bump changes them all. Ollama 0.40.4 (needed for `qwen3.5`) removed
`server/internal/client/ollama/registry.go`, moved `x/transfer` to
`transfer/` and gave blob downloads a checked dialer (`transfer/redirect.go`)
that refuses non-public addresses. The native worker and an explicit relay
never reach that dialer, so both transfer seams use
`nativehttp.WrapChecked`, which repeats the decision in `address_policy.go`;
`transfer/redirect.go` is a preimage so an upstream policy change stops the
build, and `publicAddress` copies its special-use lists. Since 0.40.6 the
checked client's transport is upstream's own `checkedTransport`, not an
`*http.Transport`: `WrapChecked` then gives the explicit relay hop a plain
transfer transport, or the relay would come from the process environment
without the bootstrap's TLS anchors. Upstream's own `ValidateRedirectTarget` also refuses any redirect host
this machine cannot resolve, which broke every pull where only the proxy (a
PAC) resolves the download host, so the recipe replaces it and the redirect
`CheckRedirect` with `nativehttp.ValidateRedirectTarget`/`RedirectPolicy`: an
unresolved name is left to the carrier, literal and locally resolved
non-public addresses and loopback names stay refused. The Go side has never
been compiled on the Windows host (no Go): `go vet` and `go test` run only in
the macOS Managed Ollama cells. For a bump, extract the tag tarball (`gh api
repos/ollama/ollama/tarball/vX`) into an empty scratch folder, recompute the
preimages, and run `python tools/test/macos_managed_ollama_source_test.py
--source <folder>`, which applies the real hooks without Go
(`test-ollama-release-pin-parity.cjs` refuses any retired pin). The managed
server must also never contact ollama.com: `managed_ollama_environment.json`
(`OLLAMA_NO_CLOUD=1`) is embedded in the Go package and applied by the
`RunServer` hook (`ApplyServeEnvironment`), passed by Windows to its launcher
with a digest, and appended by Linux to the serve child; only the server a
driver owns gets it (`test-managed-ollama-no-cloud.cjs`). Since 0.40.4,
`ollama create` against a loopback server first probes whether it shares the
server's blob store by writing a blob into the client's own `$HOME/.ollama`
models folder and removing only the blob, so the folder survives; a receiver
that runs the client in an empty home then fails its empty-store check with a
create stage that reads "unknown". Run such a client with
`OLLAMA_CREATE_REMOTE=1` (upload through the server API) and keep every
receiver failure code in its closed list.

### project-managed-ollama-catalogue-is-a-release-output

`common/ai/data/managed_ollama_release.json` is never committed: the build
generates it from the native producer and seals it in the bundle, and each
release attaches it as an asset. The developer app runs the clone's Python and
shared data, so without it the owned Ollama install refused at
`runtime_install` with `OLLAMA_MANAGED_CATALOGUE_MISSING`.
`tools/dev/run-app/run-macos-dev-app.sh` (and the field-report collector when it
reuses a running developer app) therefore runs
`tools/dev/run-app/stage-macos-dev-ollama-catalogue.py`, which runs the release
producer and catalogue generator on the Mac from the clone's own pins: the
official archive admitted by its `ollama_release.json` SHA-256 and size, the
upstream source at the contract's `source_commit`, and the contract's
`go_version` (a downloaded toolchain only through the Go checksum database).
A Mac without Go uses `tools/dev/run-app/macos_dev_go.py`, the digest-pinned private copy
in `build/macos-dev-go` that the developer build's proxy relay shares; it must
keep running on the Xcode tools' Python 3.9, so it may not need tarfile filters.
The catalogue is `unpublished-ci` with no URL; the installer then admits the
archive kept in `build/macos-dev-ollama/` against its pinned digest. Copying a
published catalogue instead failed for every unreleased version (field run
2026-10-28, v1.0.7): never make the developer app depend on a publication. A
build is reused while the contract and every fingerprinted source still match.
After those sources change and rebuild, an intact runtime an earlier build
installed is exchanged for the new one, since its own receipt proves what
Ergoptia put there (`earlier_owned_install`, `managed_ollama_runtime.py`); a
folder that receipt does not vouch for is refused, never displaced: remove
`~/Library/Application Support/Ergoptia/ollama-native-http` to reinstall.
Windows and Linux pin the official Ollama in the
committed `ollama_release.json`, so their source modes never lack a catalogue.

### project-macos-installers-run-from-a-linked-private-snapshot

Endpoint-security agents on managed Macs (Microsoft Defender, Santa, BeyondTrust,
Symantec, Trellix on the maintainer's work Mac) kill fileless script execution:
`/bin/bash /dev/fd/3` over an unlinked file died with SIGKILL about 10 s after it
started, before any output, while the same script ran from a path (field report
2026-10-27 23:55, `fileless_bash_probe.txt`). The native PTY guardian
(`ManagedPTYWorker.swift`) therefore runs its installer from a linked copy:
`~/Library/Application Support/Ergoptia/pty-sources/op.<guardian pid>.XXXXXX/<name>`,
folders 0700 and owned by the user, file created O_EXCL at 0400, its identity
(inode, size, mode, mtime, ctime) and SHA-256 proved through the retained
read-only descriptor after the copy and again right before bash is activated, and
removed after the group retires; folders of dead guardians are swept at start.
The installer recognizes its own snapshot by `ERGOPTI_BOOTSTRAP_SNAPSHOT`. Never
reintroduce `/dev/fd`, `bash -s` or stdin scripts for a child that must run on a
managed Mac, and keep a field probe of the exact exec shape when changing it.

### project-macos-ai-runtimes-install-on-selection

Neither AI runtime ships in the app or downloads at boot, on AI enable with
another backend, or after an update: only `install_native_for_selection()` of
`ollama_deps_checker` (under an issued `ollama_runtime_choice`) and
`install_for_selection()` of `mlx_deps_checker` install, their sole caller is
`ai/ui/menu/runtime_install_offer.lua`, and any other check settles
`missing` without a task. The stock Ollama download and its installers are
retired (owned-runtimes row "Ollama installers (legacy)"):
`ensure-ollama-deps.sh` only verifies the resolved runtime and exits 64 when
none was resolved; never give it a download back. An installed runtime is reused by stat alone
(Ollama: `ollama_binary.resolve()`; MLX: venv `bin/python` plus
`.last_sync_hash`), so a new `uv.lock` in an update never re-syncs the venv.
When the MLX import probe then fails on an installed venv,
`mlx_deps_checker.invalidate_runtime(cause)` flags it broken in memory first
(a refused `.last_sync_hash` removal once left it "installed", so re-selecting
MLX did nothing), then removes the fingerprint; the next MLX selection, or the
repair button, runs the script with `ERGOPTI_MLX_REPAIR=1`. Never re-sync from
the probe itself. The script publishes a venv, and exits 0, only after its
interpreter imported `MLX_IMPORT_PROBE` (keep it equal to the Lua probe of
`models_manager_mlx`); the repair removes only the venv it derives, never a
link or a folder without a Python environment. hs.task hands the streaming
callback everything it reads, so a failure's cause must be kept while it
streams (`mlx_bootstrap_diagnosis.new_tail`); the completion's own output was
empty and every MLX failure read "cause inconnue". Every failure goes to
`ai/ui/menu/models/mlx_repair_offer.lua`, whose dialog names the cause and
carries the button (`mlx-bootstrap-*`). An absent runtime (the import probe,
or a click on the boot notice of `notify_if_missing`) opens the same offer
with kind `missing`: its install button runs `select_mlx()` without the repair
flag, and a failed install comes back with its cause and the repair button
(`mlx-runtime-missing-install`). Never post a runtime notice that names a menu
row instead of carrying the click that opens its fix: hardening-g scans
notifications as well as dialogs. The Ollama checker still builds its failure
tail from the completion alone.
The native Ollama installer publishes the whole runtime (CLI plus the
libraries it loads from its own folder) into
`ollama_binary.native_managed_install_dir()`; never copy the lone binary. Add a
new runtime trigger through the router, and extend
`test_ai_runtime_selection_install_*.lua` (`ai-runtime-*`).

### project-macos-local-model-defaults-are-never-pulled

The AI menu pulls only its own prediction model. A "local" agent System or
screen reading without `|model` names `default_models.local` of `agent.json`
or `vision.json`, which nothing downloads; Ollama 0.24 answers `/api/chat`
with 404 `{"error":"model 'X' not found"}` (or `model "X" not found, try
pulling it first`). `api_ollama.request_prebuilt` therefore posts a model only
after `/api/tags` listed it (exact name, implicit `:latest`), fails both cases
with `MODEL_MISSING` and the name, and `ai/engine/ollama/local_model_offer.lua`
names it with a Download button that the AI menu's installer
(`models_mgr.pull_ollama_model`) serves; the automatic mode notifies instead of
opening a modal. Route any new local-model consumer through that transport and
offer (`ai-agent-local-model`).

### project-macos-ai-off-is-inert

With the AI switch off nothing of the AI runs, as on Windows
(`LLM_Menu_ActivateRuntime`) and Linux. `startup_controller` logs the Windows
line ("Restored AI menu state activated with the AI off…") and returns before
the MLX download reattachment and the profile-shortcut restore;
`trigger_orchestrator.apply_llm_profile_shortcut` keeps a shortcut chosen while
off as a preference with no native hotkey; `models_manager_ollama` neither
pre-warms nor refreshes `ollama list` while `deps.state.llm_enabled` is false.
The switch commit (`commit_enabled` in `menu_llm/init.lua`) calls
`sync_ai_runtime`, which arms (`arm_shortcuts`, `startup_runtime.arm`) or
disarms them; a startup that turns the AI off releases the hotkeys through
`ctx.disarm_shortcuts`. Any new AI hotkey, probe, task or timer gates on the
switch and joins that pair; extend `test_ai_off_runtime_inert.lua`, whose
fakes count bindings, tasks and timers.

The keys bound to an `llm_*` catalogue action follow the switch too:
`shortcuts/engine/ai_actions.lua` answers `blocked(action)` from the
prediction engine, the number-row tap keys (`decide`), the physical shortcut
slots (their `action` lookup) and the gestures ask it at each press, and the
`hs.hotkey` slots, which cannot ask, subscribe to `notify()` (sent by
`set_llm_enabled`) and release or re-arm their registrar handle. No Karabiner
tap-hold or combination can name an `llm_*` action, so there is nothing to
disarm there. Action: a new key-claiming layer asks `AiActions.blocked`; extend
`test_ai_off_disarms_ai_actions.lua`. The agent's manual actions refuse with the
AI off (`agent_runner.admit`, notice `llm.manual_prediction.disabled`) and the
picker grays them: `shortcut_utils.picker_parameter_fields` reads the `ai:on`
token of the generated catalogue. The agent's automatic mode is disarmed too:
`agent_runner.observe_typing` arms no pause and `auto_blocker` refuses a triage
or System 2 request while the AI is off, `set_llm_enabled(false)` cancels the
pause, and the first keystroke after the switch-on re-arms it. The gate is required lazily where a fixture
snapshots `package.loaded`.

### project-macos-private-expansions-never-reach-the-ai-context

`llm_buffer` mirrors the hotstring buffer at each `update_preview`, and a
private (personal-information) mapping is not a `final_result`, so its
replacement stayed in that buffer and the next prediction, the automatic agent
and any remote provider received the SSN, IBAN or phone number. (The @-tag
injectors are final: `commit_suppress_rescan` wipes both buffers.) The
expander now calls `LLMBridge.mark_private_context(buffer)` right after the
buffer commit of any `is_private` replacement, and every read of the mirror
goes through `ContextBuffer.after_private(text, mark)` (shared with Linux and
pinned by `private_mirror` in `context_buffer_vectors.json`): only what was
typed after the mark is visible, Backspace into the secret keeps the surviving
part marked, and the head cut of the 500-character buffer shrinks the mark
(`private_context_trimmed`). Every site that empties `buffer` empties
`llm_private_mark` with it. Action: a new writer of `llm_buffer`, or a new
reader of the mirror for a prompt, goes through `ai_context_of`; extend
`test_private_expansion_never_prompted.lua`.

### project-macos-local-openai-servers-are-keyless-api-entries

Servers the user runs (oMLX, LM Studio, llama-server/LocalAI, Jan) come from
`packages/services/ai/catalog/common/local_servers.json`; `api_remote` registers them as
`openai`-format providers with `local_server = true`, outside `PROVIDER_ORDER`,
so a menu lists one only while `local_servers.lua`'s last sweep saw it answer.
A chosen model is the server's one API entry (`local-<id>`), the only entry
kind whose token may be `""`: `key_missing()` in `api_remote` and
`validate_api_entries` in `ai/engine/init.lua` must agree on that exception.
The engine menu gets its rows through `ctx.local_server_rows`, not a
`backend_panel` require, because the backend fixtures stub `modules.llm`
without `api_remote`. Extend `test_local_openai_backends_*.lua`.

### project-macos-unreachable-ai-backend-is-explained

dev.152 showed "Disabling LLM (requirements check failed)" (the error window)
and, in the diagnostics, "Network request failed" for a local AI. Three causes
hid behind that ERROR in `startup_controller`: a missing runtime, an Ollama that
never answered its start, and the API backend, because
`models_manager.check_requirements` sent every non-MLX backend, a local
OpenAI server included, to Ollama's check. The AI switch also published "AI
enabled" before that check and stayed on when Ollama never answered. Now the
API backend has no local requirement; every readiness failure that leaves
nothing at the endpoint cancels with `OllamaEndpoint.UNREACHABLE` (the step
as detail), without the generic notice when each waiter passes
`reports_unreachable`; the switch and the startup turn the AI off with a WARN
and call `unreachable_backend_offer.lua`. Its dialog (`dialog_util.choose`: an
AppleScript alert holds three buttons, more become a list) names Ollama and its
URL, then offers each answering local server first, start or install. The
neutral backend is MLX on Apple silicon only (W1); on Intel Ollama is the
platform default (see `project-macos-llm-runtime-enable-gate`). Either way the
backend is never replaced silently: a server is only ever a confirmed button.
Action: route a new local-backend
failure through that offer and keep unexplained ones ERROR
(`llm-requirements-error-kept`); extend `test_llm_enable_unreachable_local.lua`.

## Native HID element qualification

### project-hs-hid-and-host-clock-units

HID timestamps are raw Mach ticks, while Hammerspoon 1.1.1 converts
`mach_absolute_time()` to integer nanoseconds using `mach_timebase_info` in
[its timer binding](https://github.com/Hammerspoon/hammerspoon/blob/1.1.1/extensions/timer/libtimer.m).
Query the native rational scale; never assume ticks equal nanoseconds or infer
the scale from architecture. Keep unsigned timestamp strings exact through
conversion, including multiplication intermediates. The repository scheduler
can offset samples after clock regressions or fallback transitions, so its
monotonic timeline is not the raw host clock domain. Matching clock domains
does not establish historical app/privacy context: app and AX callbacks record
observation time and may lag the underlying focus change.
Separate device queues can deliver older timestamps after newer ones. A committed
global stream sequence is not a timestamp watermark for discarding context
history. Retain the observations or retire capture explicitly on exhaustion;
never resolve a missing interval using the current application.

### project-hs-hid-array-leaf-public-count

Do not infer public HID getter results from kernel field names alone.
Apple's kernel converts array key children to one-bit, logical 0..1 leaves,
but retains the original report count in `rawReportCount`.
`IOHIDElementGetReportCount` returns that original count, so requiring a public
count of one rejects valid array-backed keys. Check `IOHIDElementIsArray`
alongside input type, relative flag, report size, logical bounds and usage.
See the pinned [public getter](https://github.com/apple-oss-distributions/IOKitUser/blob/323ead896d04424f87184d8f6ff0cce811aab106/hid.subproj/IOHIDElement.c)
and [kernel array conversion](https://github.com/apple-oss-distributions/IOHIDFamily/blob/777ccd9698845aadf711e32d843c8c9b777431d9/IOHIDFamily/IOHIDElementPrivate.cpp).
The queue also includes array handlers with usage `UINT32_MAX` and inactive
keyboard error indicators. Preserve them as auxiliary records; an inactive
error is not a key press or evidence of lost coverage. Active errors must still
invalidate capture. A descriptor-qualified stream remains distinct from proven
device coverage and production consumer ownership.

## Lua and test isolation

### project-hs-unit-tests-echo-i18n-keys

`helpers.load_with_stubs` injects an `infra.i18n` stub whose `get` returns the
key, and a module captures that table when it loads. Comparing a label with
`i18n.get(key)` then compares two echoed keys. A test that must see real
translations points the captured stub's `get`/`format` at `infra.locale`
for its duration and restores them.

### project-lua-closure-before-local-nil-global

A closure only captures locals declared before its definition. A later `local`
with the same name leaves the closure bound to a nil global, and async wrappers
can hide the resulting error.

### project-lua-nil-and-expr-is-nil

Lua's `x and y or fallback` is not a nil-coalescing operator when `y` may be
false. Use an explicit nil check for booleans.

### project-lua-runners-redirect-a-real-home

Both Lua runners call `test.runner_home` (`common/tests/lua/core/runner_home.lua`)
before any module loads: a HOME outside the temporary directories is replaced,
for that process, by a fresh scratch directory through an `os.getenv` wrapper
that also hides the XDG base directories, and the directory is removed on exit.
It redirects instead of refusing because hosted CI runs with the runner's real
HOME. A child started with `io.popen` still sees the real environment, so a test
that spawns one must pass its own HOME. A fixture that owns a config path still
routes it explicitly (`Config._set_config_file_for_test` with
`tests/support/hotstrings/choices.lua`): the redirect is a net, not a license.

### project-lua-runners-own-their-temporary-folder

Both Lua runners then call `common/tests/lua/runner/temporary_folder.lua`: the
process, and every program it starts, gets a fresh folder inside the TMPDIR it was
given, removed on exit. Before, hundreds of fixtures wrote a fixed or
clock-second name straight into the shared TMPDIR, so a test went red beside
another copy of itself and « killed » mutants nobody notices. luv's `os_setenv`
changes the real environment, also under Lua 5.4. A path that spells `/tmp`
itself is still shared by every process: never write there from a test.

### project-hs-suite-order-contamination

Hammerspoon modules persist in `package.loaded`. Tests must restore globals and
reload stateful subjects, and each file must pass both alone and in the suite.
Fixtures using `helpers.load_with_stubs` need `helpers.with_stub_scope` around
construction and callback work: module-only restoration misses native aliases
and the loader's prefix sweeps. Its journal covers loader writes, not automatic
`require` publications; explicitly own real transitive consumers as well.
`with_fresh_modules` clears each named cache entry before the callback and
restores its exact nil/false/table value on exit. Reload native consumers that
captured `hs` at require time; use `rawequal` for identity checks to avoid
cyclic-table diagnostic expansion.

### project-the-macos-logger-ring-is-per-process

The shared logger core is process-global in tests. Reset or snapshot its ring
when assertions depend on prior records.

### project-hs-stateful-native-test-doubles

Native doubles must preserve independently observable state and failure modes.
A permissive stub can make teardown, iterator, and ownership tests false-green.

### project-hs-fs-dir-drops-state

`hs.fs.dir` returns iterator and state. Production and doubles must preserve both
values or directory scans can silently stop.

### project-lua-zero-byte-file-probe

On POSIX Lua, `file:read(0)` returns nil without an error at EOF for an empty
regular file; a directory returns nil with an error. Test doubles must inspect
both returns instead of treating nil as proof of a directory.

### project-macos-write-lock-lives-outside-the-destination

`core/fs/adapters/file_system.lua` takes a stable advisory-lock inode for every
publication and conditional removal. It cannot unlink that inode after use (a
waiter would lock the orphan while a newcomer locks a new file), so the lock
lives in `~/Library/Application Support/Ergoptia/write-locks/` under an
FNV-1a digest of the canonical destination (`core/fs/adapters/write_lock_path.lua`).
Beside its destination it stayed next to every field-run result and inside
private folders whose exact census then refused retirement (the Ollama pull
slot of 2026-10-31). Tests find a lock with the fixture's `write_lock_path`.
The stub `hs.fs.attributes` ignores its second argument: read the attribute table.

### project-macos-split-module-stub-reload

When extracting a stateful module, add it to every `load_with_stubs` reload list.
Otherwise tests inherit state from previous files.

### project-hs-purity-ratchet-counts-comments

The `hs.*` purity ratchet counts raw substrings, including comments and strings.
Avoid mentioning new `hs.` tokens in guarded modules unless intentionally
updating the baseline.

### project-macos-initlua-no-compile-coverage

A harness that only copies `init.lua` does not parse it. Keep a dedicated Lua
syntax gate for entry files outside the normal require graph.

## Native lifecycle contracts

### project-hs-native-result-contracts

A successful `pcall` only means no Lua exception occurred. Interpret each native
API's actual return contract, including false/nil operational refusal.

`hs.pasteboard.clearContents()` returns no Lua values in the pinned native
binding. Normalize a successful call at its consumer boundary; requiring a
boolean `true` rejects healthy clearing. `writeAllData()` still requires its
actual boolean acknowledgment. Preserve both thrown errors and false/nil
write refusals in tests and diagnostics.

### project-hs-json-native-test-conversions

The shared pure-Lua JSON decoder is not an exact `hs.json` test double for
nulls or empty tables. Native LuaSkin converts `NSNull` to nil, appends array
items at the current Lua length plus one (compacting null entries), and converts
an empty Lua table back to an NSArray. Model these boundaries explicitly when
testing native JSON consumers; do not infer native crashes or object/array
identity from the shared codec. The conversion owner is
[LuaSkin Skin.m](https://github.com/Hammerspoon/hammerspoon/blob/master/LuaSkin/LuaSkin/Skin.m),
used by the native JSON extension.

### project-hs-json-decode-shares-equal-values

`hs.json.decode` returns one Lua table for every array or object equal to one
met earlier in the same document: LuaSkin's `alreadySeenObjects` is an
`NSMutableDictionary`, so its lookup goes by `isEqual:`. Editing a decoded
value in place edits every equal one. dev.148 refused every Karabiner deploy
(« generated rule 1 manipulator 3 has inconsistent managed conditions »)
because CapsWord's 30 identical conditions lists were one table and each
manipulator's generation gate was appended to it. `core/fs/adapters/json_codec.lua`
returns a tree; decode through it. The test stub shares equal values the same
way (`tests/unit/core/fs/adapters/storage/test_json_codec_tree.lua`), and
`tests/meta/lua_safety/test_json_decode_through_codec.lua` ratchets the remaining direct
calls, which only read what they decode.

### project-hs-modal-dialog-parks-the-logger-pump

`hs.dialog.blockAlert`, `textPrompt`, `chooseFileOrFolder` and a synchronous
`hs.osascript` `display dialog` park the main run loop: timers stop, so the
native logger transport can neither resend nor read its ACK. Its stall
budget used wall time, so a user reading a dialog for thirty seconds made the
driver exit ("did not ACK retained sequence 128 within the 30000 ms stall
budget (3 sends)"). The budget now counts running pump time, a parked gap
counting at most `ack_retry_cap_ms` (`transport-parked-run-loop`). Any other
wall-clock watchdog that runs on hs.timer has the same exposure: the Karabiner
lease ACK timeout fenced the live lease ("timeout waiting for PONG 159") until
a timeout that fires late got one grace of running time to read the pipe
(`lease-parked-run-loop`).

### project-hs-task-output-is-read-in-default-mode-only

Hammerspoon 1.1.1 reads a streaming `hs.task` with `readInBackgroundAndNotify`
(`libtask.m`), whose notification runs in the default run loop mode only,
while `hs.timer` (`NSRunLoopCommonModes`) and the task's termination handler
(main dispatch queue) run in every mode. During an open menubar menu (event
tracking) or a modal panel, a deadline therefore fires on time while the
child's answer sits unread, and a completion can arrive before the last
streamed chunk, which `shell_runner` then drops: issue #100 lost seven leases
"0.00 s late" with no worker stderr at all. Never judge a streaming child
silent from a timer alone; prove a read turn with
`core/process/adapters/task_output_turn.lua` (a `/bin/cat` echo) first, as the lease ACK
deadlines do (`lease-output-turn`). Writing stdin works in every mode, so while
that probe is pending the lease writes keepalive PINGs (at the deadline, then
every heartbeat tick, never two within the outer's 2.5 s command budget: the
outer exits 74 on an overlapping PING) and consumes their PONGs without a
deadline; without them the worker's inner fenced itself after 17.5 s of an
open menu (`lease-output-keepalive`, pinned against the Swift budgets in
`test_native_lease_budget_parity.lua`). An answer read after a failure is
logged as late, not missing.

### project-hs-task-without-streaming-reads-output-at-exit

A non-streaming `hs.task` (`ShellRunner.run`, or `spawn` without `on_chunk`)
reads stdout with `readDataToEndOfFile` in its termination handler only
(`libtask.m` 1.1.1). A child that prints more than the pipe buffer (at most
64 KiB) blocks on its write and never exits: the local server sweep's
`ps -axww -o pid=,args=` (every argument of every process of a managed Mac)
was killed at its 6 s deadline (field report 2026-10-28, exit 15 = SIGTERM),
while the collector's filtered `pgrep -ilf` on the same Mac returned. Give
such a child a filtered command (`pgrep -l -f <pattern>`, `ps -p <pids>`, a
pipe into awk inside `/bin/sh -c`), never a whole-machine listing. The Linux
process runner refuses output past 64 KiB (`process_limits.max_output_bytes`).

### project-hs-task-without-streaming-has-no-live-stdin

`hs.task:start` closes the standard input of a task that has neither a
streaming callback nor input queued by `setInput` (`libtask.m` 1.1.1,
`task_launch`), and closes it after writing when input was queued. A child
that lives until its input ends therefore leaves at once: the permission drag
icon exited with 0 « the standard input closed » 0.1 s after every launch and
flashed a Dock tile per relaunch (`drag-icon-stdin-open`). Give such a child
an `on_chunk` in `ShellRunner.spawn`; `set_input` refuses input after the
launch of a non-streaming task. A streaming task hands stderr to `on_chunk`,
so read an exit reason there, not only in the completion callback.

### project-hs-webview-becomes-key-only-with-text-entry

A Hammerspoon webview window becomes key only while it allows text entry
(`libwebview.m`: `canBecomeKeyWindow` returns `allowKeyboardEntry`, off by
default). A window that cannot become key does not activate the app when
clicked, so a window of the inactive Hammerspoon app stays behind the user's
windows however often it is clicked: the error window "never came to the
front". Every window allows text entry; the factory refuses
`allow_text_entry` and `tests/meta/runloop/test_windows_become_key.lua` forbids
turning it off (`windows-become-key`).

### project-capsword-json-is-a-frozen-anchor

`keyboard/data/capsword.json` is the rule every released graph was built
from, so the legacy-graph proofs (`legacy_static_anchors.capsword`,
`legacy_release_fixtures`) read it whole. The deployed CapsWord rule is that
file minus the exits [shortcuts.caps_word] owns (Space, Enter, Tab, the
Ergopti "." and "," keys g and v, the two clicks): `keyboard/engine/runtime/watchers.lua`
ends CapsWord on the typed character and the checked pointer kind instead,
switching CapsLock off synchronously for a keystroke cause. Action: change
CapsWord exits in the generator's setting-exit filter or in the watcher, never
in capsword.json, and re-pin `TAP_HOLDS_ON_PINS` only after proving the rules
after the first one digest unchanged.

### project-karabiner-cli-reads-no-user-variables

`karabiner_cli` can set variables (`--set-variables`) but has no option to
read one: the CapsWord pointer probe called `--get-variable`, and cxxopts
answers any unknown option with exit status 2 ("error parsing options"). Its
real option list is in Karabiner-Elements `src/bin/cli/src/main.cpp`; check
it before passing a new flag. User variables are only visible in
EventViewer, not to the CLI. The probe is gone: a pointer event cancels only a
CapsWord the driver activated or saw through its Karabiner control signal
(`KeVariables.supersede_capsword_activation`); never reintroduce a variable read.

### project-hs-native-task-lifecycle-contract

Task construction, start, callback, timeout, and teardown are distinct failure
boundaries. Central lifecycle adapters own all of them.

### project-hs-process-lifecycle-transaction

Publish a watcher or process only after activation commits. A teardown refusal
leaves cleanup debt whose callbacks must already be inert.

Darwin `ps` exposes the command path through `comm`; it is not the executable
basename that Linux fixtures commonly supply. Use `ucomm` for existing Python
name guards in MLX cleanup, and keep the independent argument and PID/PGID
guards. Exercise the emitted shell with recorded signals, including paths
with spaces and non-Python executables under a directory named `python`.

### project-hs-boot-deferral-unowned-timer

`hs.timer.doAfter(delay, fn)` whose handle nobody keeps is finalized by
Hammerspoon's collector before it fires, and the callback never runs: no
error, no log. `init.lua` scheduled the input-source probe cleanup, the WebKit
warm-up and the unused configuration check that way, and the cleanup never
logged a line in three builds (field report 2026-12-20, v1.2.1-dev.7). Boot
deferrals go through `schedule_boot_deferral`, which uses
`TimerScheduler.after` (a strong table holds every live timer) and logs a
refused arm; `tests/meta/lua_safety/test_init_boot_deferrals_owned.lua`
refuses a discarded `hs.timer.doAfter` handle in `init.lua`. Action: never
discard a timer handle; return it to an owner or use the scheduler.

### project-hs-timer-commit-contract

Timer callers consume both handle and committed status. Retain a live but
uncommitted candidate as cleanup debt rather than losing ownership.

### project-hs-timer-callback-errors-invisible

Errors thrown from timer callbacks can vanish behind framework dispatch. Wrap at
the ownership boundary and log the original traceback.

### project-hs-http-timeout-before-dispatch

An async request is dispatchable only after its timeout capability commits.
Dispatch-first races can leave requests with no owned terminal path.

### project-hs-ordered-startup-transaction

Required input owners commit in startup order and roll back in reverse order.
Boot success is published only after the complete chain commits.

### project-hs-adapter-contract-violations

Adapters translate native semantics into explicit project contracts. Do not let
callers depend on undocumented raw `hs.*` truthiness or callback behavior.

### project-hs-http-proves-no-network-cause

`hs.http` answers a transport failure with status -1 and a localized sentence,
so nothing it returns may be classified as a proxy, offline or certificate
cause. A Lua caller that must name the cause runs the launcher's
`--managed-http-worker` through `core/network/adapters/managed_http_worker.lua`
(the manual update check, UPD-13). The worker's stdout is binary frames, which
hs.task delivers as text: the adapter redirects them to a private file and reads
it back with `io.open(path, "rb")`; never parse the frames from task stdout.
The worker serves GET and HEAD only, and `ManagedHTTPWorkerTests` pins the
refusal of POST: a POST caller that must name a cause, such as the Test-API
probe (`ai/engine/api/probe_network_report.lua`), stays on hs.http and,
when it gets no HTTP answer, has the worker request the endpoint's https origin
once, without the key, to carry its receipt. A Python helper (the managed
Ollama installer) prints a closed fact, `native:<reason>` or `curl:<exit>`,
which `managed_http_protocol.fact_receipt` alone maps to a receipt.

### project-hs-pathwatcher-start-hides-native-refusal

`hs.pathwatcher:start()` returns the watcher object and hides the underlying
`FSEventStreamStart` Boolean. Lua tests can prove the exposed startup transaction
and rollback contract, but an actual native start refusal requires a macOS
binding-level or fault-injection test. That object is userdata: a
`type(watcher) ~= "table"` check refused every real watcher and left the layout
sources cache unarmed on every Mac (2026-12-08), while table fakes passed. Check
for a callable `stop` on userdata or table, and give a test a userdata fake
(`debug.setmetatable` on a closed `io.tmpfile()`).

### A resume inside the pause of one action owner was never reproduced (2026-12-27)

`rollback_resume` (`actions.lua` of `packages/features/actions/src/macos/engine`) could leave paused an owner whose own
`pause` ran a whole resume, then closed. No owner does: a resume was forced at each call made inside the `pause` of the
seven real ones, and each stays open once it has set its pause flag. Only a double that closes last shows it.

Action: an owner sets its pause flag before any native call; one that sets it after would bring the fault.

## Keyboard and OS integration

### project-hs-synthetic-injection-choke-point

Every synthetic keyboard event goes through one adapter with an exact provenance
tag and destination transaction. PID, timing, and text equality are not identity.

### project-hs-synthetic-clicks-go-through-synthetic-click

`SyntheticInput.prepare_mouse_event` refuses a mouse event whose options carry
no `phase` ("phase must be a non-empty string"); the anti-sleep auto-clicker
posted its clicks with no options and never clicked anything on macOS, while
its port test used a double that accepted any call. Action: a producer that
clicks calls `platform/input/synthetic_click.lua` (`click_as(owner, …)` sets
phase and click state and releases a refused up), and a click port's test
drives the real synthetic input ledger on the hs stub, not a permissive double.

### project-hs-physical-fence-pairs-key-ups

`SyntheticInput.claim_physical_fence` consumes a physical event that arrives
behind queued output and replays it after. A key-up is held back only while
its own key-down still waits unposted in that FIFO: holding the release of a
key whose press already reached the application kept it down for the length of
the expansion (the press-and-hold popup on a plain tap). A physical event whose
callback is `STALE_PHYSICAL_EVENT_MS` late (`core/events/clock.lua`
lateness: age minus the smallest age of the last 32 events, so a constant clock
offset cancels) is never consumed, replayed or answered: macOS stops waiting
for a tap that holds an event too long and delivers it without the tap, and a
copy would type it twice. The keymap passes such a key-down untouched and
restarts its buffer; the tap-key, script-control and modifier-injector taps pass
it too (`KeyEventHealth.passes_late_event`, threshold
`EventClock.STALE_PHYSICAL_EVENT_MS`), so no action runs on a key the
application already has. Action: a new fence, emission path or physical-key tap
must keep both rules
(`key-up-fence-pairing`, `stale-physical-event`).

### project-hs-text-carrier-never-a-held-key

A synthetic Unicode text event still names a key code, and a key-down of a key
the user holds is lost downstream. Every text event used key code 0, the A key
on Ergopti and QWERTY: with a rollover (Space pressed before the last A is
released) « asa » expanded to « SA » (2026-10-28). The keymap taps report each
physical edge to `platform/input/unicode_carrier.lua`, and text rides the first plain
character key not held; Return, Tab, Space, Delete, Escape and the keypad are
never carriers because applications act on those codes. Linux releases held
forwarded keys before typing; Windows `{Text}` (VK_PACKET) names no key. Action:
a new emitter of Unicode key events takes its key code from that module, never
a literal (`hsfix-held-carrier`).

### project-hs-key-taps-never-ask-accessibility

Every Accessibility call runs on the main thread with the event taps, and
macOS lets a call to a hung application wait six seconds. Boot sets one
process-wide messaging timeout (`AccessibilityPermission.bound_messaging_timeout`,
1 s, before the first input owner), and code reached from a key tap reads the
typing application from NSWorkspace (`hs.application.frontmostApplication`),
never `hs.window.focusedWindow()` (`text_sender.focusedAppIdentity`, called on
every deleting expansion and every Return, Cmd+A, Cmd+L). Action: no new AX read
inside a tap callback; an off-tap read relies on the timeout, not on luck.

### project-hs-key-event-health-counters

`core/logger/engine/key_event_health.lua` counts per session what the keymap taps see:
key-ups without key-down, key-downs whose key-up was lost, keys stuck 3 s,
character keys held 500 ms or more (with autorepeats and the rule switch they
crossed: lease fence, karabiner.json reload, tap outage), late callbacks, stale
keys passed untouched and lease failures by kind. Every line carries the
session totals and no key code or character. Read those lines first in a
macOS report of swallowed keys or an unasked accent popup: a long hold of
macOS's own stamps with no late callback points upstream (Karabiner), a late
key-up points at the main thread. The same totals are the `key_*` counts of
the diagnostics report's input section (`collect_input`; schema, projection and
`healthcheck.field.key_*` labels). A Karabiner lease failure is also held by the
error window for `RECOVERY_GRACE_SEC` (`ui/error_dialog`) and dropped when the
lease controller reports a running (`active`) generation at its end: an ERROR
that the driver fixed by itself opens no window, it stays in the log.

### project-hs-native-eventtap-disable-recovery

Hammerspoon consumes CoreGraphics tap-disable notifications in native code and
re-enables the tap before Lua callbacks run. Lua handlers or disable counters are
unreachable false fixes. Keep the keymap, keystats, and script-control watchdogs
that poll native enabled state and restart persistent taps.

A restart can keep failing (a revoked Accessibility or Input Monitoring
permission): the keymap watchdog then records the tap in `_restart_failed`,
logs its outage once and its recovery once, and retries quietly
(`start_eventtap(name, tap, true)`). `taps_down()` feeds the Hotstrings
title's red dot and grayed reason row (`hotstrings/ui/menu/status.lua`,
`tap-outage-reported`, `hotstrings-taps-down-dot`). A new watchdog must keep
that state instead of logging an ERROR per tick with nothing in the menu.

### project-hs-webview-refusal-owes-a-visible-answer

`hs.webview.new` can return nil. A window opened from a click must answer
that refusal visibly: the diagnostics write the redacted report as an HTML
file opened in the browser, else, like the error window, show an alert that
names the log and offers « Report a bug »
(`diagnostics-without-window`, `error-window-unavailable`). Log the alert at
WARN from the error window: an ERROR there asks for the window that failed.

### project-hs-sentinel-key-misfire

F13/F14/F15 can be physical macOS keys. Karabiner sentinels must also require the
owned AltGr state; never trigger script control from the bare keycode.

### project-hs-control-sentinel-single-owner

A Karabiner signal key that only Hammerspoon should see is application input
unless a tap deletes it: the pass-through F20 layer sentinel replaced a selected
QSpace file name whenever the navigation layer was held. Quartz tap order
follows start order and taps restart, so "a swallow tap that runs last" cannot
be guaranteed. The keymap keyDown/keyUp taps (installed for the whole process,
PAUSE included) delete such keycodes through
`hotstrings/engine/expander/control_sentinels.lua`, before ignored-window pass-through;
every other tap passes them through untouched, and consumers subscribe with
`set_listener`. Do not claim in `EventProvenance.classify_with_fence`: an extra
keycode read there breaks the per-tap read budgets pinned by the tooltip and
ignored-window tests. The generator emits F20 only inside the ACTIVE lease
graph, so a paused or revoked driver never produces it. Its pair F19 marks the
layer's exit: inserted right before every `layer_active = 0` write, as F20
precedes the `= 1` one, never as the last `to` entry, which Karabiner holds
until the key is released and which then takes the place of the first key's
held modifiers after a chord. Watchers that ignore F20 by keycode (the tooltip
dismiss lists) must ignore F19 too.

A sentinel that must keep the hand's modifiers cannot be tagged: the tag is
read by exact Ctrl, Option, Cmd and Shift flags, so a hand-held Ctrl spoils it.
Fn and Caps Lock are never read: macOS sets the Fn flag on every function-key
event, F20 included, and reading it made every tag fail on a real Mac (the
one-shot Shift tap armed nothing). Model a sentinel's Quartz flags with Fn set
in tests, and never put Fn in a tag. Claiming the hand's modifiers to keep a
tag exact breaks the decision vector
`hold_key_tap_keeps_a_modifier_held_before_it`. F21 to F24 are no escape: the
macOS HID table (IOHIDFamily `Cosmo_USB2ADB.c`) maps them to DEADKEY, so no
event reaches Quartz. The tap-hold modifier-hold marker is therefore the
untagged context-menu key (`application`, keycode 110), which no Apple keyboard
has and macOS gives no action; its end is the hold's modifiers going up in the
flagsChanged tap, not a second key. Add any new keycode sentinel to the same
four sibling lists (tooltip dismiss lists, LLM activity-neutral keys, keystats
silent keys) as the claim table.

### project-karabiner-caps-lock-level-relay

An event tap never sees Caps Lock held (macOS toggles the lock and reports
only the alphaShift change on a press), so a layout's custom modifier there
(Neo 2's Mod3) is held only through Karabiner: while the emulation table
lists it under `requires` and the integration is on, the generator's
`caps_lock_level_rule` sends keypad = (keycode 81, held, last `to` entry) in
place of Caps Lock, and `layout_emulation.lua` takes its press and release
as Caps Lock and deletes both. Keypad = was chosen because F13 to F20 and
keycode 110 are taken, F21 to F24 reach no tap, and a held signal key cannot
carry a modifier tag; it is on no laptop or compact Apple keyboard, and the
emulation claims it only while the relay is registered and the layout holds
the level. CapsWord's rules and a user tap or hold on Caps Lock come first.
Action: keep the relay key out of the physical-key registry, and regenerate
through `layout_emulation.set_caps_lock_relay`'s `changed`, never by reading
the layout in the generator.

### project-hs-layer-wheel-is-a-derived-owner

Karabiner takes no wheel input, so the navigation layer's wheel bindings
(layers.toml `WheelUp`/`WheelDown`/…, volume by default) run in Hammerspoon:
`NavLayer.wheel_slots` turns them into strokes, and
`system.bind_layer_wheel` consumes a turn only between the F20 and F19
sentinels, in a bound direction. The owner (`layer_wheel` in
`shortcuts/engine/bindings.lua`) is derived from layers.toml like `tap_keys`
from its assignments: no `[shortcuts.keys]` preference, nothing bound for a
layer without a wheel binding, and every layers.toml writer calls
`reconcile_layer_wheel` (a hand edit applies at the next start). It replaced the
Layer + Scroll shortcut, whose held F19 no generated rule emitted any more.

### project-hs-screen-capture-needs-own-grant

`/usr/sbin/screencapture` launched by the packaged runtime is attributed to
`fr.ergopti.ergoptia.hammerspoon`, so a Screen Recording grant held by a stock
Hammerspoon never applies; macOS lists the runtime as "Hammerspoon" and applies
a new grant only after a restart. Without it the selector still appears, then
the capture fails or omits every window. Every capture entry point goes
through `shortcuts/engine/actions/screen_capture_flow.lua`: check
`platform/system/screen_capture.lua` before launch, capture into an owned file (never
`-c`, which leaves nothing to verify), then read the image back from the
pasteboard before announcing success. screencapture's own help says Control
held during an interactive capture sends it to the clipboard; Ctrl+H is still
held when the selector opens, so an advanced pasteboard change count with an
image also counts as a copy.

### project-macos-grants-follow-the-designated-requirement

TCC and Login Items store a grant against the signature's designated
requirement. An ad hoc signature's requirement is the cdhash, new on every
build, so no grant survives an update whatever `--identifier` says. A stable
self-signed certificate (`tools/build/create_macos_signing_identity.sh`, secrets
`MACOS_SIGNING_CERTIFICATE_BASE64` / `_PASSWORD`) makes it identifier +
certificate hash. Action: sign every object through `sign_code` in
`build_macos_app.sh`, never replace the certificate casually (each new one
costs every user one re-grant), and read the requirement the release log
prints before blaming the driver for a lost grant.

### project-macos-boot-without-accessibility

The boot never waits for the Accessibility permission (2026-12-23). macOS enables
no event tap of an untrusted process and says nothing, so one refused tap used to
roll back its owner's transaction and the whole boot. Every tap is now built by
`keyboard/adapters/event_tap_gate.lua`: closed, it records the starts, answers
`isEnabled()` with what the owner asked for (so no saved switch is demoted and no
watchdog complains), and starts them in order with the grant.
`onboarding/engine/accessibility_monitor.lua` reads the permission every second,
opens the gate with a grant and closes it with a removal: a live tap of an
untrusted process can hold the keys and the clicks. Action for new code: build a
tap through the gate (`{ waits = false }` when it serves one action), never with
`hs.eventtap.new`; re-read in `on_change` what was missed meanwhile. A hotkey
waits too, or it would swallow a key for an action macOS refuses, unless it passes
`without_accessibility`. While closed, the remap rules send no F19, F20 or menu
key signal (`state.control_signals_heard`): nothing would delete them before the
application in front. Windows asks no permission for its hook and the Linux
installer grants the input devices first, so neither has a gate.

### project-macos-accessibility-grant-names-the-app

The launcher opens the embedded runtime (`Contents/Frameworks/ErgoptiaEngine.app`)
through Launch Services from inside its own bundle. On a first install
(2026-11-23) macOS's prompt offered a "Hammerspoon" entry; turning it on did
not trust the driver, which started only once `Ergoptia.app` itself was
added with + and turned on, with "Hammerspoon" left on too. Whether the
runtime entry is also needed is unproven: read TCC's attribution on a Mac
(`tools/diagnostics/hs274_accessibility_diagnostics.py`) before narrowing it.
Action: the guided wait always shows `ui/permission_dialog` steps naming the
launcher bundle (`accessibility_permission.grant_app_path`), never the nested
runtime; the stale-entry reset still targets the runtime's identifier only.

### project-macos-engine-folder-is-not-checked-by-the-shipped-runtime

The embedded engine's folder and executable are `identifiers.json`
`app.engine_bundle` and `app.engine_executable` (`ErgoptiaEngine.app` and
`ErgoptiaEngine`; `Hammerspoon.app` in every app before 2.0.0), read by the launcher, the build scripts and the Lua runtime.
Two native copies cannot read them: `installed_physical_source.mm`, which ships
inside the app and moves with it, and `OwnedRuntimeMaintenanceLineage.hpp`,
which belongs to the runtime's SDK source profile
(`owned_installed_sdk_source_v1`). The published build (`--package-owned`)
compiles `owned_vhd_broker_source_v2`, without that check: the programs of .9
and .11 hold no engine folder and never import `proc_pidpath`, so neither can
refuse a renamed engine. Until 2026-12-25 this entry said the opposite, read in
the source and never in the programs, and the rename waited for .11 for nothing.
A new pin never replaces the installed runtime by itself: `owner.lua` compares
its bytes with the pinned payload.
Action: before saying what a released runtime accepts, read its programs
(`python3 tools/build/remap_runtime_engine_folders.py --pinned`; the artifact
build and the macOS update proof run it), never the source. Keep the bundle
identifier: TCC grants, preferences and the stale-entry reset key on it. The
`engine_bundle` kind of `identifier-literal-baseline.json` lists every other
typed copy.

### project-hs-input-source-single-owner

`hs.keycodes.inputSourceChanged` is a setter, so one broker owns it and
multiplexes subscribers.

### project-macos-script-control-tap-lifecycle

The keycode-based script-control event tap survives layout changes and pause.
Do not restart it through shortcut lifecycle or regenerate Karabiner state on a
pause-driven layout switch.

### project-macos-script-chords-are-karabiner-rules-per-slot

A sentinel cannot be given back: once Karabiner turned right Option + Return
into F13, the application never sees the chord. The generator therefore emits
a script chord's sentinel rule only for a slot that runs an action
(`keyboard/engine/layers/script_chord_rules.lua`, the paused rules only for the
paused actions), reading the plan from `script_control.karabiner_chords` at
every build (`set_script_chords_source`); `script_control` asks for one
coalesced regeneration when the plan changes. The three historical rules stay
in the graph until the legacy capture, which must keep describing what older
releases deployed, then the current rules replace them. The Delete slot's
sentinel is F18, shared with keep-awake's own keystroke, which carries
Ergopti's provenance and never passes a sentinel check; its rule also reads
fn + Backspace and comes first. Action: never emit a sentinel rule for a slot
that runs nothing, and re-pin the generator graph tests for an intended change.

### project-macos-script-chord-sequence-variable

Karabiner has no condition for "the key pressed just before", and a delayed
action cannot carry it: the right Command manipulator's one delayed action
already times the tap minimum, and its cancel ordering against a later
manipulator is not specified. The running chords therefore also require
`ke_held_right_command_sequence`, which the manipulator setting the holder
variable raises at its press and lowers at its release, every other deployed
key manipulator lowers at its key-down (fn excepted, for fn + Backspace), and a
last rule lowers for any registry key no earlier rule takes before typing it
unchanged; that rule matches only while the variable is up, so only the first
key after right Option goes through it. Action: a new rule pass that adds
manipulators runs before `apply_sequence`, which must see the final graph.

### project-hs-shortcut-preference-is-not-the-binding

Named shortcuts in `shortcuts/engine/bindings.lua` have two axes:
`is_enabled`/`list_shortcuts().enabled` is the user preference (not in
`_disabled_set`), `is_bound`/`.bound` the live native hotkey. Pause, Shortcuts
OFF, stop and the layout-rebind fence release every hotkey but never the
preference, and `Preferences.snapshot` persists only the preference to
`[shortcuts.keys]`. Reading the binding as the preference wrote every key false
on each save made behind the fence (Disable All saves exactly there). Behind the
fence `enable` records the preference and binds nothing; the next start/resume
binds it. The boot and Disable All syncs replay saved keys in that window. Test
doubles must keep both axes and the admission fence
(`tests/support/shortcut_bindings_fixture.lua`).

### project-hs-shortcut-refusals-fail-alone

Every static or configurable shortcut is its own `RegisterEventHotKey`; one
refusal (-9878, chord already held) must never abort its siblings. Bindings and
KeyboardShortcuts record a refused one with its cause, log a WARNING naming it,
and retry it through `shortcuts/engine/refusal_retry.lua`; only a lifecycle
change mid-start still rolls the whole child back. hs.hotkey resolves a key the
active keymap lacks through a silent US-ANSI fallback, so
`Registrar.layout_key_refusal` probes `rawget(hs.keycodes.map, key)` and the key
waits for the layout until the final retry. A layout rebind releases BOTH
children before binding either: on 2026-10-28 the Ergopti Ctrl+. (keycode 5)
still held the keycode Ctrl+G resolved to under a probe layout. Action: keep
break-before-make across children and never hand a transaction guard to a start
that takes a config candidate.

### project-hs-boot-sync-never-saves-runtime-refusals

`MenuState.sync_state_to_modules` never persists and isolates failures per
feature: a refused lifecycle whose posture can be read back demotes only that
state flag, in memory (`report.demotions`), and `menu/ui/transactions/session_demotions.lua`
makes every save keep the config.toml value until a committed save carries a
user change of that key (`settle` runs on commit, never while building the
view, because a refused write rolls the key back to its demoted posture) or
Enable/Disable All publishes explicit values. That transaction detaches the
demotions for its candidate save and re-adopts them in its inverse; a global
writer that saves without that pairing writes demoted values over config.toml
when it is reversed. The old all-or-nothing sync restored every
default after one refusal (Gestures, Metrics, AI OFF with config.toml ON) and
the next toggle wrote them over the file; a save from inside the sync also ran
before the boot transaction was seeded and failed. Only an unprovable posture
(`report.unsettled`) or a raised sync rolls the whole state back. Keep new
refusal paths in memory; never call `save_prefs` from the sync. The menu's sync
wrapper also records the demotions of every rollback sync (`restoring`), which
re-applies what config.toml holds; a candidate sync never records. A rolled-back
session over a present file, and one whose config.toml could not be decoded,
holds only defaults: its save transaction is read-only (refuse, roll back, ERROR).

### project-hs-shortcut-owners-are-parent-scoped

The shortcut layer's text, mouse, app-navigation and pixel owners keep one
admission scope per action parent: "shortcut_bindings" when no parent is named
(bindings.lua and keyboard slots), "gestures" for gesture dispatch. A gesture
action passes `current_action_parent()` and its owner must be listed in
`scoped_action_children()` of `gestures/engine/actions.lua`; a global owner
there would let one feature's PAUSE settle or fence the other's work.
Keep-awake is the deliberate exception: one machine session that stops at the
first physical input.

### project-hs-fork-admission-in-both-launch-modes

A Git checkout runs through the developer app (`tools/dev/run-app/run-macos-dev-app.sh`),
never through ordinary Hammerspoon: `core/lifecycle/engine/reload/instance_admission.lua` admits only
a runtime the launcher started with its logger authority, and tells a stock
Hammerspoon pointed at the checkout why the driver did not start. Users of a
checkout must still not need a published Ergoptia.app to obtain the native
remapping dependencies. Developer-app and installed-app onboarding must install
and select the same pinned owned runtime (`project-hs-owned-remap-runtime`),
from the same root-owned location, whichever way Ergoptia was started. An installed or running
official Karabiner-Elements is a coexistence case, not proof of runtime
readiness: verify the owned peers by designated requirement and the live stream
capability, leave the user's `~/.config/karabiner` untouched, and include a
preinstalled-official case in native acceptance. The current bundle-bound lease
helper does not yet satisfy this bootstrap requirement.

### project-hs-karabiner-exact-lease-isolation

In shared mode, the production path until the owned runtime ships, Ergoptia owns
only token-scoped Karabiner rules and variables and never owns, quits, unloads
or restarts Karabiner-Elements' UI, daemon, grabber, console user server or
VirtualHID processes. `tests/meta/architecture/test_karabiner_stock_process_isolation.lua`
enforces this; keep it strict until WP6 of the HS-274 plan (item 31 of
`TODO.md`, [ADR 011](../adr/011-owned-karabiner-runtime.md)) lands
the owned runtime together with the exact code it must allow. ADR 011 then
permits two things only: controlling the Ergopti-labeled runtime peers, and
quitting stock Karabiner through the default-on « close other Karabiner
instances » option while the owned runtime runs. Any other control of stock
`/Library/Application Support/org.pqrs/Karabiner-Elements` processes remains a
bug.

### project-hs-owned-remap-runtime

[ADR 011](../adr/011-owned-karabiner-runtime.md)
(maintainer, 2026-09-29) replaces the Karabiner-Elements application with an
Ergopti-owned background runtime: the unmodified pqrs VirtualHIDDevice plus a
self-signed headless 3-product fork of Karabiner-Elements 16.3.0 carrying the
HS-274 stream. It runs only while Tap-Hold is on; metrics-only users keep the
Quartz event tap, exact when nothing is remapped. Mechanisms future work must
keep: the console user server takes its configuration from `$XDG_CONFIG_HOME`,
so Ergoptia owns a complete `karabiner.json` without a source patch; the daemon
ungrabs when its console-user peer closes, and that peer is owned by the signed
launcher's `--installed-physical-source` role (ADR 011 decision 8), never by a
Lua-spawned process: the Lua owner spawns nothing and is READY only when the
capture admits its first stream, and a managed capture session is single-use
per Lua VM (a restart takes a reload); root binaries run only from a root-owned
`/Library/Application Support/Ergoptia/…` copy (its name is compiled
into the runtime, `[owned_runtime.macos]` of `app_dirs.toml`), never from the
user-writable app bundle; upstream `same_team_id` trusts every peer of an
unsigned daemon, so the fork must pin the Ergoptia certificate leaf before it is
distributed. A selected stream never falls back to Quartz or the ledger when it
is lost: it records a gap. Never ship the 10-product « complete candidate » or
keep the Updater, which can replace the fork with official binaries.
The consented « close other Karabiner instances » option runs Karabiner's own
quit steps through its `Non-Privileged Agents` helper (`unregister-core-agents`
and the optional agent steps) and counts the user-side console process, not the
product name: `pgrep -f Karabiner-Elements` also matches an installed but idle
root daemon and would block owned mode forever. A lease record names its
runtime (`shared` or `owned`), so a guardian never fences an owned token
through a stock tool that may not exist, which would retry forever.
The activation rule has one owner, `keyboard/adapters/runtime/activation.lua`
(maintainer, 2026-10-31): Ergoptia running and not paused starts ours, which
closes theirs under the default-on consent row (`close_other_instances`;
unchecked, the owner reports `other_karabiner_running`); a pause stops ours. Theirs is restored
(`register-core-agents`, the inverse of the quit step) only when the
`closed-other-karabiner` marker records that Ergoptia closed it, so a user who
quit their own Karabiner never sees Ergoptia start it; the marker is a file, so
a crash or forced quit is recovered at the next pause or quit. Teardown
restores on a quit and never on a reload (`M.revoke` reason
`hammerspoon_reload`). A resume after a pause reloads the driver, because one
Lua VM cannot start a second capture; the field run therefore defers the
resume with `FieldRun.after_run`. Action: never tie the owned runtime to a menu
switch, route pause and resume through `M._owned.reconcile`, and never call the
closer's `restore` without the marker. The pinned artifact is fetched
by `keyboard/adapters/runtime/artifact_fetch.lua` into
`~/Library/Application Support/Ergoptia/RemapRuntime/<version>/` (size, then
SHA-256, then a closed member list, receipt last); the privileged installer
still reads only the payload sealed in its own signed bundle, so a downloaded
`Runtime/` tree cannot be installed without changing the artifact to the
signed installer helper.
No helper recovers a ledger it leaves in that folder: the install journal is
opened with `O_CREAT | O_EXCL` and its rollback refuses a transaction past its
publication intent, so one interrupted install made every later helper refuse
at `OwnedRuntimeInstallJournal.swift:94` (field report 2026-11-24). The
install's administrator shell (`OwnedRuntimeUninstall.staleRuntimeProgram`)
retires the ledgers in `staleLedgers` and the `.runtime-install-<UUID>` stages
after `lsof` proves no live helper holds them, and stops at `install_busy`
otherwise. `retireUnpublished` retires a header-only journal (no vnode
recorded yet) by unlinking it, so the helper's own rollback no longer leaves
that ledger; the fix reaches the Mac only with the next owned runtime build,
because the helper is compiled into the signed runtime. Action: a new durable ledger the first install writes goes into
`staleLedgers` or gets its own recovery owner, in the launcher, which ships
without a runtime rebuild.
The first-install helper also refuses a VirtualHIDDevice job launchd already
runs, after it has published the files and started the Core, so the stale step
retires both owned jobs, not only the Core (field log 2026-12-16: every
reinstall over a complete install ended `install_cleanup_pending`).
`do shell script` returns only stdout for a shell that succeeded, and the
helper exits 0 with its half-finished result, so its stderr trail must be
printed on stdout to reach the log. `python3 -I` ignores every `PYTHON*`
variable, the launcher's PYTHONDONTWRITEBYTECODE included: a bundled script
that imports siblings must also pass `-B`, or its `__pycache__` breaks the app
seal that the capture's identity proof validates. Action: route new helper
notes through the trail, and run bundled Python with `-IB`.
launchd loads every LaunchDaemon again at each boot but starts only those with
`RunAtLoad`: up to runtime .11 the Core's plist had it false, so a Mac restart
left the Core loaded and stopped (issue 122). `launchctl print` succeeds for
such a job; only its own one-tab `state = running` line proves the process.
Action: never read "loaded" as "running".

### project-hs-karabiner-switch-precedes-lease-and-guardian

`[karabiner] integration_enabled` in `tap_hold.toml` is read before
any token, lease worker, or guardian registration, at boot and on toggle. Never
read the older `[karabiner] enabled`: builds before 2026-09-22 wrote `false`
there on first launch without asking. The launcher never registers the guardian
LaunchAgent; the Lua lease controller's first guardian observation of a
lifecycle does (`--register-remap-guardian`), so nothing is registered while
the switch is off. OFF and « Remove Ergoptia from Karabiner » share the exact
retirement owner and invoke `--unregister-remap-guardian` after aggregate
STOPPED. The preference remains on until the exact child settles with
`unregistered\n`; a refused or partially completed native removal recovers a
fresh READY lease before releasing the previous enabled state. Already-off
removal keeps the preference off on refusal. Cancellation of registration
retains its raw task until `onSettled`, so an accepted pending SIGTERM cannot
register after an acknowledged OFF. New activation, observations and registration
are fenced while the retained unregister child owns its transition.

The native unregister role validates the launcher vnode before effects, waits
for durable record retirement, removes only an exact own legacy plist, checks
SMAppService status after unregistering and confirms singleton exit plus the
exact launchctl missing-service status 113. It never holds activation.lock while
calling unregister or bootout: the guardian itself needs that lock to drain.
The existing hosted `helper_registration` scenario exercises the actual signed
helper, wrong-inode refusal with the live job retained, removal and idempotent
removal. Its receipt keeps primary and cleanup failures and refuses unknown
launchctl statuses. Lua fixtures and the Python receipt judge do not substitute
for that native qualification.
Turning it off removes only marked rules by byte-span surgery proven by decoded
equality; never re-serialize `karabiner.json`, which would rewrite personal
rules.

### project-hs-layout-name-forms

One macOS layout has two names: `hs.keycodes.currentLayout()` returns its
localized name (`Ergopti+`, `Français`), `defaults read com.apple.HIToolbox
AppleSelectedInputSources` its KeyboardLayout Name (`Ergopti_v2_2_2_plus`,
`French`), quoted only when not purely alphanumeric. The remap input-source
watcher seeded its baseline with the first and compared the poll's second
with it. Every boot of an Ergopti layout therefore reported a layout change at
the first poll, 2 s after the remap init. When that change landed during the
boot's lease activation, it fenced the RESUME in flight, and dev.155 opened
the error window with « prepared lease RESUME failed: lease-stopping ». Its
parser also missed the bare form, so the poll never resolved ABC or French.
Compare a layout name only with a name of its own form
(`keyboard/engine/runtime/watchers.lua`). The E2E world boots that user on the
`ergopti_layout_slow_worker` machine. Windows compares HKL values and Linux
reads the keymap only at start and on the menu's switch, so neither driver
has this class.

### project-hs-lease-stop-supersedes-activation

An accepted `LeaseController` Stop answers the READY wait and the pause or
resume command it supersedes with `LeaseContract.STOPPED_BEFORE_READY` and
`COMMAND_SUPERSEDED_BY_STOP`. The remap coordinator fences its own activation
in flight on a layout change, a reload or a disable, and the Stop's requester
logs why. The superseded activation, and the Enable or Resume transaction it
ends, log at INFO (`LeaseContract.is_superseded_by_stop`); the activation
requests no second fence. Every other activation failure stays an ERROR. The
retained layout regeneration waits for STOPPED, then starts a fresh token.
The boot E2E machines `layout_switch_during_resume` and `reload_during_resume`
pin both paths. The lease controller state is per Lua VM: a previous
process's worker fences its own tokens on stdin EOF and cannot answer
« lease-stopping » to a new boot.

### project-hs-karabiner-legacy-conflicts-are-offered-for-removal

Untagged rules carrying a historical ErgoptiPlus signature
(`legacy_ergopti_signature_reasons`) that no released block proves make the
merge refuse every deploy; it must keep refusing, since such a rule may be
personal. The refusal is data (`merge_and_deploy_config`'s fourth return, kind
`legacy_conflicts`). The remap bridge keeps that set with the build's legacy
context and offers `ui.legacy_rules_cleanup` once per launch per set from a
zero-delay timer, since the refusal happens inside the lease transaction. The
Tap-Hold menu row reopens it while pending. `ManagedRuleRemoval.remove_legacy_rules`
removes exactly what `Generator.find_legacy_signature_conflicts` (the merge's
own classifier) reports: never give it a criterion of its own. It writes a
verified `karabiner.json.ergoptiplus-legacy-<time>-<n>.bak` first, then
publishes by byte surgery over the exact bytes it read. A merge refusal writes
nothing yet still goes through `contain_ambiguous_deploy_failure`, which fences
an ACTIVE generation; tests of a refused deploy start from a PREPARED lease.

### project-hs-guardian-approval-has-one-native-poller

A guardian held for Background Items approval keeps every rule inert. Its first
`requires_approval` answer reaches `guardian_notice`, which offers the boot's
presenter (`platform.remap.set_approval_presenter`, wired in `init.lua`) before
its banner: `onboarding/ui/permission_dialog/login_items_guide.lua` opens the dialog's
`login_items` steps once per launch, focused and never floating. The guide polls
only the in-memory `guardian_state()`; the remap readiness wait stays the one
native poller and the one path that deploys the retained regeneration on
`ready`. Do not add a second status probe or deploy path for the dialog.

### project-macos-launcher-log-stays-in-the-default-folder

`launcher.log` and `hammerspoon-fatal.txt` are written by the native launcher
before any configuration is read, so they stay in `~/Library/Logs/Ergoptia`
whatever `LogsDirPath` says; only the daily logs and errors mirrors move. The macOS
field-report collector looked for them in the moved folder and skipped them
without a trace, so no 2026-10-30 report carried `launcher.log` and the reload
lost at 21:06 kept no record of how the launcher saw its runtime end. Read them
from `LOG_DEFAULT_DIR` (`tools/dev/field-report/field-report-paths.py`).

### project-macos-controlled-reload-has-a-deadline

A controlled reload arms `ui.reload_deadline_ms` when accepted. Still
unsettled then, it reloads natively without the local teardown, naming the
stage it waited on; the previous worker's stdin EOF lets the guardian fence the
exact lease. Without it, a fence that never answered left the app up with its
remaps revoked indefinitely. An unowned reload whose fence is refused reloads
natively the same way, since the revocation cannot be undone in that VM; an
owned reload (`request_reload_owned`) and an exit keep their exact abort.

### project-hs-adhoc-guardian-runs-legacy-only

An ad hoc build (no TeamIdentifier: every developer build, and the ad hoc ZIP
release) must never `register()` the guardian's Background Items job: launchd
spawns it under a launch constraint an ad hoc bundle cannot meet, and macOS
kills the spawn about 3 s later (CODESIGNING 4, Launch Constraint Violation,
parent launchd). Removing both earlier registrations and proving the previous
guardian gone first did not help (field run 2026-10-31, the `.ips` at the
second of the fresh `register()`); the per-user legacy agent was healthy in
every launch. `resolveAdhocRemapGuardianRegistration` therefore unregisters a
record an earlier build left (unless lease records are live), proves that job
gone (launchctl 113, singleton lock free), and runs the legacy agent only. A
pending approval stays the user's. The register role prints the note
(`developer_adhoc_*`) on a second line; the driver logs it and
`field_login_items` reports it as `guardian_registration`. A Developer ID build
keeps the Background Items registration. Its launchctl steps and waits are
counted by `test-hardening-d-native-timeout-contract.cjs`.

### project-macos-reload-breadcrumb

A controlled reload writes `reload_breadcrumb.txt` in the default logs folder
synchronously, one `<stage> <ms since the Mac's boot>` line per coordinator
stage and teardown step (`diagnostics/adapters/reload_breadcrumb.lua`), because a reload
that loses the app discards its queued log lines (2026-10-30 21:06: the day log
stopped at the lease revocation, no boot and no crash report followed). The
next boot appends `boot`; the macOS field-report collector copies the file.
The error window stays closed while `TerminationCoordinator.terminal_in_progress()`
holds: one opened mid-reload in that run. A step that refuses appends
`failed_step_<name>` after its `step_<name>` line. Every lost reload of
2026-10-30/31 was `teardown_failed`: an owner whose stop settles
asynchronously (the owned Ollama daemon after stdin EOF) refused the one
synchronous pass. Such an owner goes through `await_teardown_owner` in
`init.lua`, never a plain step, and a failed reload teardown reloads natively
because Hammerspoon's exit status 0 makes the launcher quit with a fatal exit.

### project-hs-kc-ledger-process-lifecycle

The Karabiner physical-key ledger keeps draining when metrics are disabled.
Only process shutdown tears it down. It starts at keystats load, before
LogManager creates `<config_dir>/metrics/`, so the bridge creates that folder
and the log before its EOF proof; Karabiner's `echo >>` cannot create a folder.

### project-macos-ax-reads-unanswered-and-self

Each Accessibility read an application leaves unanswered holds the main
thread for the whole 0.5 s messaging timeout, so a reader that asks several
in a row multiplies it (2026-10-31: 2515 ms for the tooltip caret, 1512 ms for
the post-wake capture of loginwindow). Stop a cascade at the first unanswered
read and go through `adapters/accessibility_permission` (`is_askable`,
`is_unanswering`, `note_read`, `mark_unanswered`): one cooldown
(`unresponsive_ax_backoff_ms`) shared by every reader. A reader that does not
consult the cooldown must still feed it: the secure-field classification and
the AXValueChanged watch call `mark_unanswered` on a "Messaging failed"
answer, as the tooltip anchor does (timing it would add clock reads that the
context-tracker observation tests count), else the next checked reader waits again
(2026-11-03: 1045 ms, 500 ms, then a 1005 ms post-wake hold). Reads of this process's
own windows can wait out the timeout too, as its AX server answers on the
waiting thread: use a native signal (a webview's `windowCallback`
`focusChange`) once a first read proved the window.

### project-hs-tray-menu-is-measured-not-estimated

An hs.menubar static menu (setMenu with a table) tells Lua nothing when it
opens; only the callback form runs, from NSMenu's menuNeedsUpdate, as AppKit
opens it. hs.timer timers are added in the run loop's common modes, so one
armed there fires while the menu tracks, and hs.window.list (CGWindowList, no
permission, no message to this process) then shows the open menu as a window
of this pid at layer 101. The header pill is centered that way
(`menu/ui/builder/badge_measure.lua`): four photo calibrations of an estimated
menu width each drifted (2026-11-24 to 2026-12-19, up to 13 points). Action:
never recalibrate the column constants from a photo; read the field check's
`menu_pill_offset`, and keep a content measured in the callback form only until
its width is confirmed, since that form re-parses the whole tree per opening.

### project-macos-keylayout-numeric-references

A generated `.keylayout` writes every XML-special and control character as a
numeric reference (`&#x0026;`), as the shipped layouts do: the number-row build
that wrote `&amp;` read back as typing nothing on that key on macOS
(2026-10-31, key 26). `layouts/keylayout_rows.lua` `escape_attribute` owns it.

### project-macos-reload-during-git-pull

Auto-reload watchers must debounce and hold reload while any bulk writer is
rewriting the tree, including Git, cloud sync, and rsync. The Windows developer
source watcher (`core/lifecycle/engine/dev_source.ahk`) applies the same
policy as `common/core/lifecycle/engine/reload/gate.lua`, pinned by
`tools/test/test-reload-gate-single-source.cjs`: change a marker or a settle
window in both.

### project-macos-startup-winfilter-cost

Never construct `hs.window.filter` anywhere in the driver. Its first instantiation
enumerates every window of every app on the main thread: lazily built on the
first browser activation it still froze Hammerspoon for 4.8 s and 3.3 s and cost
the Karabiner lease (#95). Bind `app:newWatcher` and `win:newWatcher` to the one
application and window that matter, as the keystats browser watchers and the
keymap ignored-window watchers do.

### project-hs-application-get-scans-every-window

`hs.application.get(name)` is `find(name, false, true)`: when no running
application matches, it calls `hs.window.find(name)`, i.e.
`hs.window.allWindows()`, an Accessibility read of every window of every
application on the main thread with six seconds allowed per application.
The tell in a log is the console line "Some applications have alternate
names…", which `find()` prints (once per Lua state) just before that
fallback. The keystats's per-flush category lookup of a quit application
froze Hammerspoon 13.4 s and cost the Karabiner lease (#99). Resolve
applications through `platform/focus/running_application.lua` (exact name, bundle
identifier, PID); `tests/meta/runloop/test_app_lookup_never_scans_windows.lua`
admits no new direct `get`/`find` call. A timer callback that holds the main
thread over a second is now named by the runtime capture ("held the main
thread for N ms"): read that line first when taps restart or a lease fences.

### project-hs-hswindow-scans-every-window

`webview:hswindow()` and `hs.console.hswindow()` push the native window number
and call `hs.window.windowForID`, an alias of `hs.window.get`, i.e. `find()`
over `hs.window.allWindows()`: every window of every application, on the main
thread. Each webview open paid 2.8 s to 3.2 s on macOS 26 (#100), and the focus
retry repeated it. Resolve webview and console windows through
`core/ui/adapters/own_window.lua`, which records that number with `windowForID`
swapped for the synchronous call and then matches it among this process's own
windows (by PID). `tests/meta/runloop/test_app_lookup_never_scans_windows.lua`
admits no other `hswindow()` caller and ratchets every global enumeration.

### project-touchdevice-dormancy-is-kernel

macOS touch-device readiness is gated by the kernel until first physical touch.
Do not add repeated user-space probes that cannot change readiness. "No frame
yet" is therefore the normal idle state, not a lost stream: the gesture health
loop must never re-arm the startup probe for it (it warned and recycled every
minute of idleness until 2026-10-27).

### project-karabiner-a-key-set-apart-on-one-keyboard

Karabiner alone knows the keyboard of a key on macOS: its core posts everything from one virtual keyboard, so no event
tap can tell. A key that `[keyboards]` of tap_hold.toml sets apart gets the generator's own rule limited by `device_if`,
and the general rule of that key carries `device_unless` (`keyboard/engine/runtime/keyboard_rules.lua`). Both are needed:
every tap dance is ruled before the other tap-hold keys, because a key-down settles the pending taps in rule order, so a
general dance stands in front of the keyboard's own plain key. Each keyboard's dance has variables of its own (`_k<n>`).
A key combination consumes what its first key holds, so it is copied for a keyboard that holds something else there. With
no keyboard set apart the graph is byte for byte the older one. Serial numbers need Karabiner 16.99.20, later than the
runtime Ergopti ships: identify by vendor, product and `is_built_in_keyboard`. A key outside the tap-hold catalogue accepts Caps Lock alone, so Command+A
stays itself when only A is set; a chord lists its modifiers as mandatory, which takes them from what its action types.
A chord on a tap-hold key is ruled before every dance, or the key's dance would take the press. Karabiner keeps the last
key of an action down and macOS repeats it: `once` marks it `repeat = false`. Action: whatever asks which actions a key
can run reads `all_bindings` (`tap_hold/engine/keyboards_apart.lua`), never `tap_hold_config` alone.

### project-karabiner-unlisted-held-modifier-blocks-the-rule

Karabiner matches a rule only when every held modifier is mandatory or optional
in its `from.modifiers`; `to_if_alone` then goes out with the modifiers held at
key-down. Action: the modifier-type tap-hold keys and CapsLock accept
`optional: ["any"]`, so their taps combine with held modifiers; Escape, Tab,
Space, Return and Backspace accept only `caps_lock`, so a held modifier leaves
them native (Cmd+Tab, Shift+Tab) as on Windows and Linux.

### project-hs-synthetic-cmd-tab-never-switches

A posted Cmd+Tab (`hs.eventtap.keyStroke`, a Tab event carrying only the
Command flag) does not switch applications: on the maintainer's Mac (2026-09)
one gesture did nothing and a quick second one left the switcher open. The
switcher follows the Command key's own press and release, which the posted
keystroke never sends; Karabiner's `cmd_tab` works because its virtual keyboard
presses and releases Command. Action: switch applications from Lua
(`gestures/engine/app_switch.lua`, window reads in
`platform/focus/window_manager.lua`), never by posting Cmd+Tab or Cmd+Shift+Tab.

### project-hs-f17-actions-are-told-apart-by-modifiers

`alt_tab_windows`, `alt_tab_apps`, `alt_tab_monitor` and `cycle_windows_in_app`
share F17 and differ only by modifiers, bound as exact-match Hammerspoon
hotkeys. A modifier held while one is tapped is added to its trigger, which
then runs another action or none. Action: mark any new action of that kind
`exact_modifiers` in `keyboard/data/actions.json`; the generator's
`exact_modifier_manipulators` then splits every rule sending it into one
manipulator per held hand flag plus a last `mandatory: ["any"]`, so Caps Lock
is claimed only under two held flags, and `test_generator_typed_output.lua`
replays the whole class.

### project-karabiner-v16-rule-semantics

Read from the pinned v16.0.0 source (`src/share/manipulator`) and modeled in
`tests/support/karabiner_model.lua`. A mandatory `any` claims every pressed
flag, Caps Lock too while the lock is on, and lifts it around `to`,
`to_if_alone` and `to_after_key_up`, one press per flag, so a flag two keys
hold stays down and a claimed Caps Lock is toggled for macOS. The lifted flags
come back right after `to` only when its unfiltered last entry is not a
modifier key, yet only the last posted entry stays held: end a modifier hold
with a never-posted entry (`vk_none` under `expression_if "0"`), never an
ordinary event. A physical key reaches the output only after every
manipulator passed it, so a chord's own keys are never among the flags it
tests: never list them as mandatory. A chord takes both key_downs, so it must
restore the held state of the key pressed first itself (`held_key_state`: its
held variable and layer), with one manipulator per press order (`strict`,
`strict_inverse`) when either key may go first. That state is cleared by
`simultaneous_options.to_after_key_up` only once both keys are up, so
releasing the first key early leaves it on until the other is up. Only one
`to` entry stays down: a modifier action keeps it; after one of the eight
modifier keys a plain-key action goes out once and the key's held key keeps
it (`key_up_when: "all"`); after any other key the action keeps it and
repeats, the key's held modifier returns with its next press, and its
hold-then-tap rules carry a manipulator without their mandatory modifiers.
`from.modifiers` accepts and consumes `fn` like any other flag. A modifier
held before a key never cancels its `to_if_alone`, but any later key_down
does, so a key or combo with a tap and no hold sends its tap as `to`. Action:
prove a generator rule change through the model, extending the model from the
source.

### project-karabiner-tap-minimum-gates-each-tap-event

`to_if_alone` has a maximum and no minimum, and Karabiner never feeds its own
output back to the rules, but v16.3.0 evaluates each to-event's own
`conditions` against the live variables when it posts it
(`event_sender.hpp` `filter_and_replace_events`, also on `to_if_alone` at
key-up). The tap minimum uses it: the key-down clears a `ke_held_<key>_tap_min`
variable, a `to_delayed_action` timed by `tap_hold.tap_min_duration_ms` raises
it, and every tap event requires it (`generator.lua` `apply_tap_minimum`). The
delayed action is canceled by any later key-down, never by its own key-up
(`basic.hpp` calls `cancel` for key-downs only), so a late raise after a
bounce is harmless: the next press clears it first. Keep the name a `ke_held_`
logical name inside a `name` field, which the deploy scopes to the lease;
an `expression_if` string would carry a bare, unscoped name. Rollover keys,
which already own the delayed action, keep no minimum, as the Linux roll keys.

### project-karabiner-tap-dance-is-ordered-rules

A tap dance runs in Karabiner alone (`tap_dance_rules.lua`): Hammerspoon as its
owner would hold keys back behind an event tap, and lose the dance in a password
field. Three facts of v16.0.0 and of the owned runtime's `9312593e` make it
possible (`src/share`, read on 2026-12-22):

- A key-down passes the manipulators in rule order and `basic.hpp` cancels each
  one's `to_delayed_action` as it reaches it; an event's conditions read the
  variables when it is posted, and `set_variable` applies when it is queued. The
  rule of press N+1 therefore stands before the rule of press N: it has counted
  the press when press N's `to_if_canceled` asks whether to run the pending tap,
  so the same key never runs it and any other key does, before typing.
- `to_delayed_action` outlives its key's release, `to_if_held_down` does not.
  The press has one timer, from its key-down: a lone tap runs two terms after
  it. The rollover rule had ignored this and typed its tap twice.
- `system.now.milliseconds` in an expression gives the gap from the release
  and the shortest press. A variable named in an `expression` is scoped to the
  lease like a `name` (`visit_expression_names`).

Limit: a key whose rule stands before the dance (CapsWord, a running layer or
key combination, a script chord) types before the pending tap. A click is no
key-down for Karabiner: it does not run the pending tap early.

Action: keep `tap_dances_first` last among the reorderings, and extend
`karabiner_model.lua` from the pinned source, never from what a test expects.

### project-karabiner-tap-decisions-are-only-visible-as-events

Karabiner decides every macOS tap-hold inside its core and logs nothing about
it, so a missing tap output (Left Shift tapped for Cmd+C) left no trace in the
driver logs. Hammerspoon sees the decision only as the events Karabiner posts:
a key whose hold is its own modifier reaches the flagsChanged tap as its press
and release, and a tap's output follows the release within milliseconds; the
window-server stamps give the press duration a held main thread cannot skew.
Action: diagnose or verify a tap output from that stream
(`hotstrings/engine/expander/tap_copy.lua` does it for the copy tap, one log line per
watched tap with the press time against the threshold), and read the
clipboard counter in the keyDown tap, before the application has the
keystroke.

### project-sparkle-consent-is-plist-owned

Sparkle 2.9 reads `SUAllowsAutomaticUpdates` from Info.plist only, and
`automaticallyDownloadsUpdates` is that flag and `SUAutomaticallyUpdate`: one
tick of the standard window's checkbox made every later check download
silently. Action: keep the flag false in the bundle, prove
`UpdateConsentPolicy` on the live updater before `start()`, and present updates
through `CatalogUpdateUserDriver`; the standard driver is English-only.

### project-sparkle-install-command-needs-the-consent-token

Any process may open the `ergoptiplus://` scheme, so
`/install/<channel>/<tag>/<token>` skips Sparkle's prompt only when the token
equals the one the launcher drew for its own process
(`UpdateConsentToken`, child variable `ERGOPTI_UPDATE_CONSENT_TOKEN`); a
well-formed but wrong token becomes a plain check that asks. Action: never add
a URL verb that consents without it, keep the variable in
`launcher_environment.lua`'s managed keys so no helper inherits it, and log
command paths through `UpdaterCommandRouter.loggedPath`.

### project-sparkle-installer-progress-is-outside-the-user-driver

One Sparkle 2.9.2 window escapes `CatalogUpdateUserDriver`: after "Install
and restart" quits the launcher, the Autoupdate installer asks its progress
agent (`Updater.app`, id `org.sparkle-project.Sparkle.Updater`, shared by every
Sparkle app) to show "Updating ErgoptiPlus", "Installing update…" and "Cancel
Update" once the final swap takes over 0.7 s (`SUDisplayProgressTimeDelay` in
`Autoupdate/AppInstaller.m`). `SPUUIBasedUpdateDriver.m` passes
`displayingUserInterface:YES` for every user choice; only the automatic driver,
which the consent policy forbids, passes NO, and no Info.plist key or delegate
method changes it. `ShowInstallerProgress.m` loads the strings from the host's
embedded Sparkle.framework inside the agent process, so they follow the macOS
system languages among Sparkle's localizations (no `hi`, Norwegian only as
`nb`/`nn`), never the driver's choice; a per-app `AppleLanguages` on that
shared id would change every Sparkle app. "Install when ErgoptiPlus quits"
sends no resume message, so no window appears, but nothing relaunches either.
Action: do not re-investigate a configuration fix; only a patched Sparkle
build or an owned relaunch helper can remove the window.

### project-hs-gestures-runtime-follows-feature

The gestures native runtime (touch watchers, primer eventtap, discovery and
30 s health-check timer, wake watcher) exists only while Gestures is ON:
`gestures/engine/init.lua` `enable_all()` acquires it through `start()` and
`disable_all()` releases it. Boot never calls `gestures.start()`; the menu's
preference sync does it. Before 2026-09, boot started it unconditionally and OFF
only cleared a flag, so the taps and "Health-check tick" lines kept running with
Gestures off; such a line now proves Gestures was ON. Test doubles:
`tests/support/gestures/runtime_fixture.lua`.

### project-hs-two-fingers-are-a-scroll

A pair of contacts is the native scroll. Until 2026-10 the engine promoted a
third contact joining a pair on ONE frame, and a count drop shifted startPos
without endPos, so a palm touching below two scrolling fingers committed a
vertical three-finger swipe (tab switching). `gestures/engine/engine.lua` now
lets a third finger join a pair only before the pair has scrolled (direction
locked, `Geometry.SWIPE_MIN_2` traveled, a macOS scroll phase) and within
`multi_finger_landing_ms`, once it held `pair_join_confirm_ms`; checks that every
contact covered `Geometry.COHESION_MIN_SHARE` of the travel since the promotion;
aborts a three-finger gesture that continues as a moving pair; and holds
three-or-more finger actions back for `scroll_momentum_guard_ms` after a native
momentum phase or a locked pair lifting. A first stricter tuning (4 frames plus
50 ms, a 150 ms landing, half the lock distance, share 0.5, a guard after any
scroll phase) missed deliberate swipes on the maintainer's Mac. Every refusal
logs `Three-finger candidate rejected by <gate>: <value>` once per touch. The
Linux `mt_decoder.lua` applies the same rules. Gesture time is the frame's
capture time (`gestures/engine/frame_clock.lua`, from the touchdevice callback's
stamp; Linux uses the SYN_REPORT kernel stamp): a stalled main thread delivers
queued frames in one burst, which timed at delivery read 35 held frames as 2 ms.
Comparisons with scroll events stay on delivery time. Momentum arms the guard
only after a scroll phase the blocker let through: macOS emits momentum after a
swipe's last two fingers lift, and counting it made each swipe refuse the next.
Action: never give a pair a fast path, read a missed swipe from its
`rejected by` line before retuning, never time a frame by when Lua reads it, and
move endPos and dropPos with startPos on every centroid compensation.

### project-hs-click-drag-is-not-a-gesture

A click-drag text selection (one finger pressing the trackpad, another
sliding, or a drag after tap to click) reaches the touch frames as two or more
moving contacts. Until 2026-09 the engine fired the two-finger swipe action
(`arrow_up` in the recommended preset) or a three-finger tap mid-drag, and the
selection was lost. `gestures/engine/engine.lua` `process_frame` now hands
every frame from the first one with a button held
(`shortcuts/adapters/mouse_control.lua` `any_button_down`) to the last lift to the
pointer. Action: keep that guard ahead of any gesture state change, and never
subscribe a gesture tap to button or drag events.

## Clipboard, files, and privacy

### project-hs-clipboard-transaction-ownership

Clipboard borrowers snapshot all types before mutation and keep ownership until
exact restoration commits. Failed restoration remains cleanup debt.

### project-hs-template-slow-providers-keep-the-trigger-on-screen

A `template = true` hotstring on macOS that needs `url`, `selection`, `title` or
`file` cannot wait inside the event tap (an AppleScript child, a Cmd+C round
trip, an Accessibility read). `fire_template` (expander.lua) first types the held
key back with the action-entry plan (`erase_trigger = false`), fetches from a
timer turn under `[hotstrings] template_prefetch_deadline_ms`, and only then
erases the whole trigger with `event_on_screen = true`, so a refusal, a
deadline, a physical key (`last_key_time`), a pause, a reload
(`lifecycle_generation`) or a focus change simply leaves the typed trigger.
Values that live in memory (clipboard, date, user, battery...) resolve inside
the callback, in one replacement transaction. The operation head is one
`emit_tokens` call (chord and forced-paste tokens exist for it), the rest runs
on `TimerScheduler`; counters are written on a timer turn after success. Any
template that reads the desktop is private for keystats and the AI context. A
template that presses keys or moves the caret consumes its end character, a
text-only one lets it follow. Action: a new provider goes in
`providers.lua` with its deferred or immediate class, its `hs.*` call in
`hotstrings/adapters/template_desktop.lua`, and a refusal case in
`test_executor.lua`. Field-only unknowns: the Automation prompt text per
browser and Firefox's address bar (it hides the scheme).

### project-hs-wrap-selection-clipboard-ownership

A wrap-selection key is consumed only after paste and full clipboard restoration
are both owned; partial success must not lose the user's clipboard.

### project-hs-keystats-append-commit

A non-throwing file-write refusal retains the exact detached snapshot and FIFO
head for retry. Do not acknowledge data before append commits.

### project-hs-keystats-recovery-paces-and-resumes

A full aggregate rebuild (a new `AGGREGATE_CACHE_REVISION`, a fresh cache) costs
minutes of main-thread Lua on a months-old ledger. At 8 ms slices with a 10 ms
pause it took 45 % of a core on battery, and every reload threw the work away:
the field run of 2026-11-01 interrupted it after 10315 slices and started over
(ledger read, 60 s scan, clear). Midnight waits with the ingest: `day_rollover`
returns `false, ROLLOVER_WAITS_FOR_RECOVERY` without draining, the watcher says
so once at INFO and completes the rotation on the first tick after the recovery;
a real stall stays a WARNING. `_recovery_pause_sec` now scales the pause to
0.5 % of a core on battery (`platform/system/power_source.lua`) and keeps full speed on
the mains. Reconstruction now uses a backup of the exact admitted writer handle
and builds derived tables privately. A rebuilt partition replaces its old rows
one day per transaction (every derived table is keyed by `device_id, date`),
pacing between days with no transaction open; its publication metadata commits
after the last day, and the global cache certificate returns only with the
final compatible partition. A reload starts the private reconstruction again: a
durable cursor cannot acknowledge progress whose temporary tables disappeared.
Keep a day's old aggregates until that day publishes and reject unreadable
typing ciphertext instead of certifying an empty result. Never reopen a
pathname to infer the source connection's identity. The native backup lease
prevents close while snapshot backup steps yield. Never bound publication by a
time budget that refuses after the work: the former 250 ms copy budget refused
every partition of millions of n-gram rows (389 MB staged copied in 315 ms on a
fast host), so the 2026-11-23 field cache rebuilt for minutes at every start
and failed at its last step, forever. Every refusal of
`_publish_rebuilt_partitions` returns its step and cause for the ERROR line. A
lock-free reader takes `hold_recovery`: commits raced both scans of
`field_storage` into 101 false issues on a sound cache.

### project-macos-absence-needs-lstat-proof

`io.open` returning ENOENT does not prove a path is absent: dangling symlinks and
missing parents require the filesystem transaction adapter and `lstat` semantics.

### project-hs-ignored-window-pass-through

Ignored/private applications bypass all Ergoptia text features, including repeat,
preview, logging, and expansion.

### project-hs-require-wrapper-walks-package-loaded

Hammerspoon 1.1.1 replaces the global `require` (`_coresetup.lua`): every call,
for a loaded module too, lists, sorts and joins `package.loaded` for its crash
reporter, about 300 us and 4 KB on the main thread. The unit runner's plain
`require` cannot show it: one lazy `require` per script-chord row cost 47 ms ->
1 s in the field only. `core/lifecycle/engine/direct_require.lua` restores the original
(`rawrequire`) first thing in init.lua. Action: compare a field number before
blaming row counts, and keep that install ahead of every module load.

### project-macos-collector-runs-inside-the-tap

Lua 5.4 collects while it allocates, so the event tap pays for the garbage it
makes. The default pacing (step multiplier 100, 8 KB steps) handles about 51 000
objects per 8 KB allocated: with this driver's 35 to 70 MB heap, four keys in a
row held 16 to 42 ms per cycle (measured 2026-12-22 on the booted driver).
`core/lifecycle/engine/collector_pacing.lua` selects the smallest
multiplier Lua applies (any value under 4: Lua divides by four, then applies at
least 1). What a key pays follows what it allocates, so an expansion (107 KB)
pays seven times a plain key (15 KB): cut allocations before pacing. A pause of
150 % keeps the peak and the rate of cycles of Lua's own 200 % with step 4.
Restarting the collector after each callback is worse: `restart` opens a new
cycle every time. The boot runs with the collector stopped (`boot_guard.lua`).
Never call `collectgarbage("collect")` on a running driver, and judge a hot-path
change by the bytes it allocates per key: `tests/bench/bench_booted_driver.lua
--probe=keystrokes` prints them, and they do not depend on the machine.

### project-macos-registry-mappings-change-in-two-places

A registry transaction restores a mapping's fields from a journal, filled by
`Groups.note_mapping_change(mapping)` just before the first in-place edit. Only
`registry.lua` edits a registered mapping (the entry refresh of `add_raw` and
`update_trigger_char`); a new edit must call it first, or a refused transaction
keeps the edit. The tail buckets are the opposite: they are replaced, never
edited, because each suffix index is keyed by its bucket table.
`test_transaction_journal.lua` and `test_suffix_candidates.lua` pin both.

### project-macos-eventtap-no-blocking

Event-tap callbacks perform only bounded in-memory work. `doAfter(0)` leaves the
callback but is not a thread hop; shell, filesystem, and log sinks need an owned
asynchronous worker and completion protocol.

### project-hs-config-folder-may-be-a-network-share

Users put the configuration folder on SMB/NFS shares (field report 2026-12:
typing lag over Wi-Fi). Every file call there is a network round trip (1 ms
loopback SMB, 5-30 ms Wi-Fi) on the thread that serves the taps, so nothing
on a keystroke or a short timer may touch the folder. Mechanisms in place:
`ConfigPaths.get` answers from memory after the first resolution; the
physical-shortcut admission reads `Preferences.capture_disk_agreement_guard`,
a disk proof revised by the config.toml watcher (`file_watchers`
`config_source`), never the file; the keystats journal coalesces rows for
`keystats.journal_coalesce_ms` and writes one batch per drain
(`Rotation.append_batch`). A fixture that fires only `delay == 0` timers does
not drain the journal: fire the coalescing window too. Startup warns when the
folder is on a non-local volume (`settings/engine/folder_locality.lua`). The
`karabiner_kc.log` ledger drains only on its FSEvents path watcher (each drain reads to
EOF, so a coalesced or dropped-event callback loses nothing) and a capped drain
continues by a one-shot timer; do not bring back a periodic reread. Still on a timer:
the 5 s foreign-device sync.

### project-hs-quit-never-blocks

Controlled quit/reload teardown runs on the Hammerspoon main thread, so a
synchronous shell-out there (`hs.execute(cmd, true)` is a login and interactive
shell with no timeout) freezes the app as "not responding", and no timer can
fire to rescue it. Teardown steps dispatch absolute-binary `ShellRunner.spawn`
tasks and never wait. The keystats process-exit stop skips the final ingest,
and the MLX shutdown skips the listener proof when this Lua generation owns no
server. User quits go through `TerminationCoordinator.request_user_exit`. It
arms `user_quit_deadline_ms` before the lease fence, so a stuck async stage or a
failed fence force-exits with status 70 and logs the pending stage.
`tests/meta/shutdown/test_quit_teardown_never_blocks.lua` scans every teardown step's
callee. Map each new step receiver there.

### project-swift-test-needs-full-xcode

`swift test` on `apps/ergoptia/src/macos/launcher/` fails with "no such
module 'XCTest'" on a Mac that only has the Xcode Command Line Tools
(`xcode-select -p` pointing at `/Library/Developer/CommandLineTools`): the
XCTest framework ships only with Xcode.app. Install Xcode.app and point
`xcode-select` at it (or run `xcodebuild test`) before attempting the launcher
XCTest suite on a real Mac; do not retry `swift test` under CLT-only setups.

### project-swift-sdk-posix-imports

Swift SDK imports can shadow libc functions with same-named structures and can
remove private Foundation accessors. Keep BSD `flock` behind the explicit C shim
and build owned `posix_spawn` environments from `ProcessInfo.environment`.
Cross-process descriptor tests use a debug-only role of the real launcher,
started through `Process`/`posix_spawn`; Swift 6.3 marks imported `fork`
unavailable, and binding that symbol in XCTest can interpose the test runner.
Keep every XCTest-visible shared constant out of executable `main.swift`: its
globals are not initialized when Swift 6.3 loads the executable module into
XCTest. Put them in a normal source file even when bootstrap is their main user.

### project-macos-llm-runtime-enable-gate

Restored profile/model state never authorizes model loading. Only the live LLM
enable gate may trigger warmup side effects, the Ollama daemon included:
`ai/engine/init.lua` starts it from `set_backend` or auto-detection only
through `ollama_start_admitted()`, the gate on and `ollama_binary.resolve()`
finding an executable. `manifest_reader` resolves the default of
`llm.models.selected` through `backend_detector.auto_default()`, Ollama on
x86_64, so an Intel Mac restores Ollama from any config.toml without a selected
backend. Since Ollama stopped shipping, `set_backend` starting it with the AI
off logged "Ollama server executable resolution did not commit" at every Intel
boot (the error window); arm64 boots restore MLX and never showed it. A missing
Ollama with the AI on is the boot notice's and the unreachable offer's, never a
start. `tests/e2e/boot` boots every scenario on arm64 and x86_64 at once
(`world.ARCHITECTURES`); keep both, and extend
`test_backend_ollama_start_gate.lua` for a new daemon-start caller.

### project-hs-canonical-lua-module-identity

Require stateful facades under their canonical names: `modules.llm`,
`ui.tooltip`, and `ui.metrics_typing`, without `.init`. Lua caches by module
name, so aliases execute the same file with independent runtime state even
when low-level modules are shared. Parser/profile consumers require the LLM
core lazily to avoid import cycles; endpoint defaults inspect its canonical
loaded key. Generic test helpers must not conceal duplication with alternate
keys, and fixture scopes must own the canonical key actually used by consumers.

### project-hs-download-presentation-epochs

A native WebView owner and its current operation are distinct identities.
Retiring a native window fences its callbacks, but reusing it also requires an
operation epoch on frontend actions and producer progress/completion updates.
The shared frontend opts into tagged actions through the fourth `setKind`
argument; three-argument Windows/Linux callers retain their string protocol.

### project-hs-terminator-stop-settlement

The paste settle interval starts at observed replacement dispatch, not at its
nominal schedule. Teardown cannot force that fence open. Logical replay
activation also precedes native settlement: keep exact reservation ownership
and context revocation until completion, and refuse an early engine stop before
mutating listeners, taps, or lifecycle state.

### project-hs-diagnostic-sink-reentrancy

Logging is an external callback boundary, not a memory-only operation. Retire
the exact diagnostic owner before emitting its terminal message, and recheck
request authority after a sink can reset or dispatch a successor. A diagnostic
watermark must never replace the engine's actual callback authority.

### project-hs-physical-accounting-needs-producer-ownership

A managed output keycode is not proof of a synthetic physical credit: a real
none/none Space can share code 49 with remapped Escape while producing no
physical ledger entry. Global suppression loses real input. Require exact
output ownership or complete physical coverage during normal remapping before
deduplicating. EventViewer raw capture disables remapping, a first
`from.any`/`to.from_event` rule blocks later rules, and datagram delivery alone
provides neither coverage nor provenance. Consult the
HS-274 evidence and rejected paths (`docs/audits/hammerspoon/2026_09_09/discoveries.md` at 49c62d77a1)
before repeating acquisition experiments or using historical TODOs.
`metrics/engine/capture/physical_accounting_mode.lua` is the one owner of the
answer: the event tap (keyDown `kc`, flagsChanged modifier events) and the
ledger credit only under the legacy source; a selected stream makes both
silent, and a stream without an admitted complete capture is a gap, not a
fallback. Gate any new physical writer on it, and keep
`test_hs274_duplicate_count_*.lua` and `test_hs274_physical_collision.lua` green:
they pin the legacy double count and fail for either the `and nil or` idiom or
global suppression.

### project-hs-metrics-paced-projection

The typing dashboard never reads `db.sqlite` from a WebView or poller
callback. Its projections run as `infra.paced_job` coroutines through the
optional pacer of `sqlite_reader`, which drains each statement before handing
out rows: the cache uses `journal_mode = DELETE`, so a reader statement held
across a pause would make the ingest COMMIT fail with `SQLITE_BUSY`. An
all-time `GROUP BY` sorts every row in its first step, so paced n-gram reads go
one day per statement. Past days are reused only while
`sqlite_reader.fingerprint` of their watermark is unchanged; `ngram_chars`
witnesses the bigram to heptagram tables, so any new writer of those tables
must also credit `ngram_chars` on the same day or join the fingerprint.

### project-hs-webview-nil-error-sentinel

Hammerspoon 1.1.1 calls `NSError_toLua` unconditionally after JavaScript
evaluation; the helper builds a table even for a nil NSError. Objective-C nil
messaging yields code zero and no other fields, so successful execution supplies
exactly `{code = 0}` despite the documented nil-error contract. A non-nil guard
therefore reports successful UI delivery as failure. Use
`core/ui/adapters/webview_result.lua`; retain errors with any additional field or a
metatable, including real code-zero errors with a domain. Model both nil and
the native sentinel in callback fixtures. The pinned implementation is in
[libwebview.m](https://github.com/Hammerspoon/hammerspoon/blob/1.1.1/extensions/webview/libwebview.m),
`webview_evaluateJavaScript` and `NSError_toLua`.

### project-hs-webview-close-rewraps-native-userdata

In packaged Hammerspoon 1.1.1, `deleteOnClose(true)` can recurse from
`windowWillClose` into `userdata_gc`: GC clears `udRef` before closing, and
`HSWebViewWindow_toLua` wraps the same native window again. A guard against GC
on the same consumed userdata does not prevent `C stack overflow`. Keep native
automatic GC disabled and use the factory's `core/ui/ui/webview_close_owner.lua` to
retire user-closed windows outside their Cocoa notification. Check native
consumption separately from business close callbacks. These failures can appear
only in process `stderr` while `hs.console.getConsole()` is empty; qualify both
native output streams as well as the console and exact process retirement.
Disarming the parent does not disarm WebKit children: `allowNewWindows`
defaults to true, while `createWebViewWithConfiguration` allocates a child
with `deleteOnClose` true and copies the parent's `windowCallback`. An unowned
child can therefore notify its parent's owner and enter recursive GC. Factory
windows must commit `allowNewWindows(false)` before owner hooks or HTML;
rejecting a child in `policyCallback` happens after its native allocation.

The public `webview:delete()` wrapper normalizes an omitted delay to zero;
for a visible window it still schedules a fade. Its close notification precedes
native userdata consumption. Latch the exact request before calling delete and
never repeat an uncertain request while its metatable remains. Observe retirement
outside the notification, and release bridge callbacks only after userdata
consumption and the exact observation timer's stop acknowledgment. A callback
delivery alone does not prove that its timer retired.
Do not require another closing notification after an accepted delete: the
window may already be closed when native destruction runs. Start the owned
observation from the accepted request and retain it if delivery precedes
consumption, without issuing another delete. A failed native diagnostic must
preserve the individual measured retirement facts instead of reporting only a
timeout. Match exception classes as complete tokens so a startup source name
such as `SentryCrashMonitor_NSException` is not mistaken for a thrown exception.

WebView GC does not remove the shared user-content controller's script handlers
or release its Lua callback reference. A successful `setCallback(nil)` detaches
that callback; it does not prove controller userdata GC. Reusing a controller
requires an exact session lease: revoke its receiver before detaching, retain
failed detach as debt that blocks a successor, and check native `message.name`
and `message.webView` before reading the body. A body field cannot establish
which native window sent a message.

### project-hs-development-runtime-registers-stock-peers

Launching custom Karabiner core/console paths does not isolate their IPC peers:
both startup paths invoke installed service-manager apps, and registration can
undo a launchctl disable. Use the owned disposable registration scope and native
executable inventories in `tools/diagnostics/hs274-remap.py`; do not remove IPC
authentication or infer cleanup from sudo leader PIDs alone. Native macOS reports
launchd state as `disabled`, while sudo may report a non-executable file as
`command not found`; retain raw replies and use the verified exec-refusal probe.
The producer contract (`docs/audits/hammerspoon/2026_09_09/producer-contract.md` at 49c62d77a1)
records the isolated runtime evidence and the pre-normalization capture boundary.

The upstream agent also launches the installed Core-Service bundle directly with
`permission-check`, independently of those registration helpers. Run 34868282852
retained that exact command after successful overlap input; its isolation verdict
correctly failed. The disposable suspension scope must therefore block execution
of the installed Core-Service as well and restore its exact identity/mode afterward.
Keep development binaries and the signed virtual HID provider executable; never
allow an unexpected PID merely because a later arguments snapshot looks harmless.

### project-hs-native-quartz-proof-boundary

For reusable Hammerspoon admission fixtures, retained screenshots, artifact
identity and the distinction between Windows doubles and native virtual-HID
proof, consult the native continuation record (`docs/audits/hammerspoon/2026_09_09/native-hammerspoon.md` at 49c62d77a1).

When a correctly selected, validly signed Hammerspoon copy remains absent from
Accessibility, inspect TCC bundle resolution before repeating UI automation.
The native error `failed to find an Application URL for bundle ID` was observed
even though Launch Services had launched the copied application. Successful
launch and signature verification alone therefore do not prove resolution for
TCC enumeration. Preserve scoped native messages and distinguish this symptom
from a proven registration fix; the continuation record retains the receipt.

Native context fixtures must use an external target process. Observing the
consumer's own WebView returned AX `Messaging failed` despite true Accessibility
trust and a matching foreground PID. The separate Cocoa target passed exact AX
field/window checks and all four privacy transitions through the same consumer
modules. Reuse `tools/diagnostics/hs274-context-target.swift` and its owned
controller; target command acknowledgments are not substitutes for independent
AX observations. Native acceptance and its remaining coverage limits are in the
external target receipt (`docs/audits/hammerspoon/2026_09_09/native-hammerspoon.md, section "external-target-acceptance-on-native-macos"` at 49c62d77a1).

A hosted macOS runner can execute real Quartz taps without proving physical
keyboard or Karabiner provenance. Native original/copy marker preservation
does not imply binary serialization preservation; decoded user data was zero
across four source variants in the recorded experiment. Root also does not
grant the entitlement needed by an ordinary IOHIDUserDevice acquisition probe.
Installing the signed Karabiner provider is a separate boundary: its Manager
can wait indefinitely for approval or exit zero pending reboot. Check actual
system-extension state. Normal authentication with an owned temporary CI
administrator reached `[activated enabled]`, which persisted after account
removal. Keep capability failures distinct from production regressions and consult the
native receipts (`docs/audits/hammerspoon/2026_09_09/discoveries.md, section "real-macos-github-actions-evidence"` at 49c62d77a1)
before repeating an installation or acquisition attempt.

### project-hs-native-approval-ui-observations

The hosted image's existing osascript permissions can navigate the verified
Karabiner notification and Driver Extensions sheet. System Events terminology
can shadow report variable names (`rows` caused AppleEvent error -10000), and
unrelated sidebar nodes can fail coercion during whole-window enumeration.
Scope the read to the verified provider group. A successful AXPress on the
provider checkbox still left native state waiting for approval in the recorded
experiment; independently verify state after UI actions. Consult the
approval UI evidence (`docs/audits/hammerspoon/2026_09_09/discoveries.md, section "normal-approval-interface-observation"` at 49c62d77a1)
before treating a scripting error as a permission denial or a click as approval.

### project-hs-sampled-element-state-boundary

`hs274-key-state.hpp` is a per-device/cookie state primitive, not a physical-credit
counter. The experimental source initializes it from the typed native inventory
and updates it before global readiness and lease-storage checks. Otherwise a
press during preparation would leave the eventual initial state stale. The
source still publishes unchanged raw observations rather than treating an
element-state result as an instruction to delete them. Its ordered-clock contract
rejects backwards or equal-time conflicting events and events newer than the
reported sampled state but no later than the query start. A transition during
the query interval can follow the actual read; do not suppress it merely because
it precedes query completion. An opening timestamp does not prove an atomic
native queue cutover; that boundary still needs native validation. Reuse
`hs274-key-state-test.cpp` and the two native cookie fixtures for that work;
do not infer aliases or merge distinct cookies solely from a shared usage.

Selected native monitors include consumer-only interfaces. Carry the explicit
keyboard property through attachment; require a qualified nonempty inventory for
keyboards and successful empty keyboard enumeration for consumer-only interfaces.
Unexpected keyboard input on the latter invalidates capture instead of inventing
unobserved initial state. Monitor readiness and `key_down` do not constitute an
atomic kernel snapshot or an initial-state handoff to the consumer.

### project-hs-paged-initial-state-handoff

The experimental source now freezes per-element observation frontiers at a
dispatcher-owned `mach_absolute_time` boundary and starts raw lease storage
before transferring the baseline. Preserve explicit device markers, including
empty consumer-only interfaces. Pages are bounded because the native IPC limit
is 32 KiB; do not serialize all 64 interfaces into the opening frame.

`baseline_ack` names the exact pending row cursor independently of raw sequence
acknowledgments. Every page and the final completion check use the controller's
shared session identity and sticky loss verdict. Overflow or topology loss must
invalidate even an already frozen snapshot. The last page is acknowledged once;
`baseline_ready` has no second downstream receipt. Raw pulling starts only after
the final page acknowledgment. Keep these rules aligned across source, CLI,
Python fixture reader and Lua transport.

Lua delivery requires the descriptor and completed baseline before any credit.
It updates delayed pre-opening observations for state only, preserves inherited
releases, and credits fresh rising edges after opening. Contradictory clocks,
unknown identities and a changed observation exactly at opening retire delivery.
Privacy-excluded observations still advance key state. Same-usage cookies remain
distinct; this does not prove how hardware aliases should map to physical credits.
Python can replay historical receipts without a baseline, but that offline
decoder does not authorize their admission by the live Lua consumer.

Portable tests cover this handoff; the earlier native build and acceptance runs
predate it. Build a matching producer before testing the changed consumer. A held
native probe without Hammerspoon cannot validate held-state consumer handoff.
Normal production startup and exclusive physical accounting remain unintegrated.

Since 2026-09-30 the Lua consumer admits only baseline version 2: each device row
declares `keyboard_type` (`ansi`, `iso` or `jis` for a device with keyboard-page
elements, `none` otherwise) and each key row its usage `page`, so fn/globe (Apple
vendor pages 0x00FF and 0xFF01) and Consumer-page keys are tracked like keyboard
keys (`physical_wire.lua` `KEY_PAGES`). The C++ pages writer, the native attach
path and the Python fixture reader still speak version 1, which the consumer
refuses: align all three in WP4 before any native run can admit a capture. A
press the key-identity policy cannot attribute is tallied in the receiver's
`uncounted()` coverage, never a reason to retire the capture.

### project-hs-physical-key-identity

The stream credits the macOS virtual keycode Quartz would have reported for the
same physical key, so history and the heatmap keep one identity:
`metrics/engine/capture/physical_key_identity.lua` resolves through
`_generated/hid_key_identity.lua`, generated from the registry's `hs` and
`macos_iso.hs` and from `packages/layout/layouts/src/common/data/keycodes/hid_usages.json`
(`npm run codegen:hid-key-identity:hs`). Keep HID data out of
`physical_keys.json`: Windows parses the registry at boot whenever a
layers.toml exists, and only macOS needs it. A usage names a position by the
USB HID usage tables, so only 0x35 (left of 1) and 0x64 (left of Z) depend on
the device's keyboard type (the ISO swap). Further usages real keyboards send
for a known key are `aliases` there (Non-US # 0x32 is Backslash, kVK 42, as on
Linux), and keys no layer can bind (F13 to F20, PrintScreen/ScrollLock/Pause as
F13 to F15, keypad =, the JIS Yen, Ro, Eisu, Kana and keypad comma) are its
`unregistered` keys with the macOS keycode; add a usage there before it can
reach `uncounted()`. On a JIS device every JIS key resolves, but 0x35 and 0x64
stay uncounted with `unsupported_keyboard_type`: the registry has no JIS form
and what macOS reports for those two positions on JIS is unverified. That raw
usages follow
the standard positions on Apple ISO hardware, while Karabiner rules name the key
left of 1 `non_us_backslash` there, is an assumption: check it on the
maintainer's internal keyboard in WP9 by comparing the stream's usage with the
Quartz keycode. fn/globe resolves to `keycodes.FUNCTION` (63). Media keys the
registry lacks (play/pause, track skips, brightness) have no macOS virtual
keycode and are tallied uncounted; counting them, as the maintainer decided,
needs an identity chosen together with the event-tap path, which sees them as
system-defined events rather than keycodes.

### project-hs-physical-heatmap-source

`ngram_keycodes` mixes sources: the legacy event tap credits the keycode it
sees after Karabiner remapped a key (left Command sent as Backspace counts as
Backspace), the admitted stream credits the physical key. Only the stream's raw
`events_system` rows with action `physical_press` (keycode and app in
`metadata_json`) are physical, so `sqlite_reader` returns them apart as
`kc_physical`, and the dashboard's physical-usage heatmap reads that slot alone
on macOS (`kc`, translated from scan codes, on Windows and Linux) and shows an
unavailable state when it is empty. Never feed that heatmap from `kc` on macOS;
pinned by `test_reader_physical_heatmap_source.lua` and
`tools/test/test-metrics-heatmap-translation.cjs`.

### project-hs-native-remapping-fixture-boundary

Native HID inventories identify elements by cookie within a device, not by
usage alone. The pinned upstream `iokit_hid_value` wrapper drops that cookie;
read it from the corresponding `IOHIDValueRef` before losing native identity.
Do not infer a cookie from usage when replaying historical receipts that lack
it. Cookie retention alone does not reconcile queued events with sampled state.
Replay `tools/diagnostics/fixtures/hs274-native-cookie-capture.json` through
`hs274_stream_test.py` to check actual native wire/raw equality and the Escape
and Space identities against their retained inventory elements.
The companion `hs274-native-cookie-held.json` retains an initially held Space
and its later release/press/release with the same cookie. Its baseline replay
does not exercise a lease or Hammerspoon consumer; use it as state input evidence.
The signed provider exposes the same modifier usages as scalar
bits and array leaves with distinct cookies; both observations must remain
available. A usage-range bound also truncated this descriptor. Keep diagnostic
capacity explicit and distinguish per-element readability from atomic held state
or physical-press ownership. Exact samples are retained in the
inventory refusal (`docs/audits/hammerspoon/2026_09_09/hs274-inventory-refusal.json` at 49c62d77a1).

For native inventory regressions, reuse the four snapshots in
`tools/diagnostics/fixtures/hs274-native-inventories.json` through
`hs274-stream-inventory-test.cpp` and `hs274_inventory_test.py`. They cover a
released fixture and a fixture with Space initially held, preserving all scalar
and array leaves. Run the replays or query individual cookies instead of loading
the complete corpus into context. Enumeration/readability is distinct from
synchronizing queued events at lease opening; the
native acceptance (`docs/audits/hammerspoon/2026_09_09/native-hammerspoon.md, section "complete-fixture-inventory-acceptance"` at 49c62d77a1)
records that boundary.

For initial held-key acquisition, replay
`tools/diagnostics/fixtures/hs274-native-held-baseline.json` through
`BaselineTests.test_retained_native_kernel_baseline_preserves_inherited_and_fresh_space`
in `hs274_stream_test.py` before scheduling another native experiment. The
controlled held Space was acquired using the explicit kernel source; forced
reads returned failure statuses despite non-null cached pointers. Preserve those
refusals. This receipt covers two usages and a later fresh Space pair, not a
complete keyboard inventory or an atomic snapshot across all elements.

The signed provider's keyboard can be renamed through ordinary IOKit product
metadata after verifying an empty identifier baseline and a unique owned
device. Karabiner then recognizes it as an input; restore and read back the
metadata after the scoped observation. Numeric vendor/product IDs alone do
not bypass Karabiner's manufacturer/product-name classification.

On the recorded hosted image, direct Core-Service execution had IOHID-listen
and accessibility permissions, while Launch Services invocation did not.
Use its own permission-check receipt for the actual invocation context.
Real remapping of fixture Escape to Space and passthrough Space produced the
same observed Quartz source fields; only Escape appeared in the physical
ledger. Virtual-output sender identity therefore cannot resolve that collision.
The reusable native fixture and exact receipts are routed through the
investigation report (`docs/audits/hammerspoon/2026_09_09/discoveries.md` at 49c62d77a1).
This validates a virtual fixture, not physical keyboard hardware.

### project-karabiner-saved-timer-authority

Karabiner's `to_if_held_down` runs from a saved manipulation and does not re-check
its original `from` conditions at the threshold. Put current generation-mode
and revocation conditions on the timed output events themselves, so a queued
hold cannot press a modifier after pause or shutdown. The v16.0.0 callback also
checks the unfiltered output's final key to decide whether to restore previously
held modifiers; retain the existing never-posted trailer for timed modifier
holds as well as immediate ones. Keep historical recognition graphs on their
original immediate-hold recipe rather than deriving them from modern timer rules.

## Packaging, AppleEvents, and native builds

### project-appleevent-status-codes

For AppleEvents to the embedded Hammerspoon, only -1744 (consent required) and
-1743 (consent denied) in `NSOSStatusErrorDomain` speak about consent; -10004 is
a privilege error, -600 a port discovery failure, and a signal 11 is a crash,
not a refusal. A hosted runner can never answer the Automation consent dialog,
so Brew, Shortcuts and launch AppleEvent acceptance needs a real Mac or an
explicit opt-in lane. In JXA, integer getters on `NSError` and `NSNumber` are
bridged as strings: compare them as strings.

### project-macos-native-build-grammar-traps

The Seatbelt sandbox network grammar accepts the host `localhost` or `*` only,
not `127.0.0.1:*`. Carbon `RunApplicationEventLoop` is 32-bit only: use
`ReceiveNextEvent` with `AEProcessEvent`. `codesign --display` prints the
designated requirement as a commented `# designated => ` record, so a parser
must accept the bare and the commented prefix. In Swift, an unparenthesized cast
in a `case` pattern parses as an as-pattern, `lipo -verify_arch` is greedy (put
the file first), and an Apple SSL server-policy leaf certificate needs the
serverAuth EKU. A native Ollama build needs an explicit macOS SDK and a writable
Go cache, and compiles to a fresh file before replacing the extracted CLI.

### project-macos-release-archive-preference

The macOS updater prefers the `.app.tar.xz` asset, accepts the ZIP only when the
preferred asset is absent, and refuses a malformed or ambiguous preferred
archive; appcast dates come from the explicit source revision, never the clock.
The Homebrew cask process matcher must treat the bundle's dot literally (it once
matched foreign names such as `ErgoptiPlusXapp`). Stable `ergoptiplus` and
`ergoptiplus@dev` are separate casks: switching is uninstall then install, and
the configuration is kept.

### project-macos-release-swap-keeps-a-build-that-reports-ready

The chosen-release swap (`updater/engine/release_installer.lua` `SWAP_SCRIPT`)
keeps a new app only once its boot reports ready, as the Windows swap waits
for its boot-ready event: it opens the app with `open --env
ERGOPTI_UPDATER_BOOT_READY=<tmp>/ergopti-boot-ready.<x>/ready`, waits up to 60
s for `updater/engine/boot_ready.lua` to write the launcher pid there (boot
complete, with or without the Accessibility permission, or onboarding), then checks that pid after a
0.75 s probation. A build that never reports, reports garbage or quits is
stopped (its pid, else every `$app/Contents/` process except the rename-lock
role), moved to `$app.failed-<pid>` and the previous app is put back and opened
(exit 9); only that latest `$app.failed-*` is kept, earlier ones are deleted
(decision 2026-12-08). A build that reports a healthy start makes `$app.previous` a
superseded download: the swap deletes it, as the Windows swap deletes its
`.bak`, or every later install refused with « Move the existing backup ».
Deliberately lower than Windows: the rollback relaunch is not checked
(the previous build can predate the token), and a chosen release without the
reporter file is only opened, so changing that file's path breaks the
capability probe. Five rename boundaries now exist; the concurrent probe pins
the count.

### project-macos-missing-acl-is-an-empty-acl

Apple's Libc returns NULL with ENOENT from `acl_get_fd_np` for a file that has
no extended ACL. Reading that as a refusal made every owned-runtime check fail
in milliseconds with "protection"; treat it as the empty ACL, and refuse only
other errors.

### project-macos-home-folder-acl-is-deny-only

Every macOS home folder (and ~/Desktop, ~/Documents, ~/Library…) carries
`group:everyone deny delete`. The launcher's publisher identity anchors its
bundle with an unprotected `OwnedRuntimeInstallTree`, whose `verifyAnchor`
checked every ancestor for the empty ACL: a CI-signed app in ~/Applications,
where `UserOwnedLocationRelocation` moves an app the account cannot update,
was refused by the install, the lease and the capture (field report
2026-12-20, read as `launcher_unsigned`). An unprotected tree's ancestors now
admit an ACL whose every entry is a deny entry; an allow entry, an ACL on a
tree node, and any ACL in a protected tree stay refused. Action: never require
the empty ACL above a user-owned location, and name the check
(`OwnedRuntimeInstallTrail.lastRefusal`) in any refusal of the launcher
identity (`OwnedRuntimePublisherRefusal`). The maintainer runs no Terminal
diagnostics: a launcher refusal, a capture refused with the `runtime` proof and
every field check run `launcher_identity_diagnostic.lua`, which logs the
location, strict seal, identifier and leaf, quarantine, bundle custody and the
ACLs above it, and gives the field report its `launcher_probe` value.

### project-macos-lua-tests-run-on-lua54

The Hammerspoon test harness needs Lua 5.4 (`table.pack`, native bitwise
operators); running the macOS tests under LuaJIT fails for reasons unrelated to
the code under test. The Mac version shown to users comes from the outer
launcher plist; the shared build stamp names the commit.

### project-karabiner-lease-exit-73-names-its-cause

Exit 73 is any supervision loss of the lease worker (inner silence fence,
private command deadline, guardian loss, socket error). Since 8d66fca660 the
worker writes its cause to stderr, which the lease controller logs as
`lease worker: lease lost …`, and reports every private round trip of 1 s or
more. The worker, guardian and Lua deadlines are pinned against each other by
`tests/meta/architecture/test_native_lease_budget_parity.lua`: change one only
with the others. Lua's READY deadline also covers two launches of the
launcher executable (outer, then inner), about 2 s each on a loaded Mac
(#99). When the driver fails a lease on an ACK deadline it logs the wait and
the timer's lateness (late means its own run loop was held), the outer
reports "Hammerspoon closed its input without STOP" with the last private
command, and the worker's exit is logged afterwards: an on-time deadline with
an unanswered command names a slow worker, an answered one a PING that never
left Hammerspoon. Configuration > Ergoptia uses Karabiner > Off stays the
workaround that preserves personal Karabiner rules. Do not infer guardian
retirement from a signal, a missing handle or a hidden dialog.

### project-macos-writer-lease-is-advisory

The macOS configuration writer rechecks bytes under its canonical writer lease
before a conditional unlink, but the lease is advisory: an editor that does not
cooperate can still replace the path between compare and unlink. Its
capabilities are process-local, not a journal that survives a crash or VM exit.

### project-macos-embedded-runtime-starts-without-launcher

macOS can start the embedded `fr.ergopti.ergoptia.hammerspoon` by itself,
without the launcher's environment, beside the launcher's own child: issue
#99 (09:40:03, 1.0.4 update relaunch) and #100 (10:28:12, launcher PID 1051,
right after a reboot) both show two "session opened" banners in the same
millisecond, one with no `ERGOPTI_*` key and a config dir from the default
configuration folder. No Ergoptia code launches that bundle without the
environment, so treat session restore (loginwindow reopening every running
app, the nested one included) as the trigger until a launcher.log proves
otherwise. `core/lifecycle/engine/reload/instance_admission.lua` therefore runs before any settings
write, timer or path resolution and quits such a stray runtime silently; a
stock Hammerspoon pointed at Ergoptia is refused without `os.exit`, which would
quit the user's application. The launcher holds a per-user flock
(`LauncherInstanceOwnership.swift`): `LSMultipleInstancesProhibited` only
covers other user sessions, not `open -n`, a direct exec or a racing update
relaunch. The same key makes `NSWorkspace.openApplication` answer a request
for another copy of the app with the process that asks, without an error and
even with `createsNewApplicationInstance`: an app that must continue as another
bundle ends first and lets `CopyHandover.swift` open it (measured on macOS 15;
the 1.2.0 to 1.3 update left nothing running). A modal
`hs.dialog.blockAlert` keeps the run loop turning, so any
producer armed at require time (the KC ledger bridge) must be stopped before a
fatal dialog.

### project-macos-field-run-drives-the-developer-app

`tools/dev/field-report/collect-macos-field-report.sh` asks a developer Ergoptia.app to
run every Debug field check, the diagnostics snapshot and the Ollama and MLX
flows through `diagnostics/engine/field_run/field_run.lua`: a request file in the clone folder that
`apps/ergoptia/src/macos/diagnostics/data/field_run.json` names, one JSON result per
step, then a done marker. It starts only behind `core/lifecycle/engine/dev_source.lua`; a
packaged runtime never loads it. Runtime installs go through
`runtime_install_offer` (the only grantor), never the checkers' install
entries directly, or `ai-runtime-triggers` fails. Add a new Debug field check to the
declaration too: `test_field_run.lua` and `test-macos-field-run-contract.cjs`
refuse a check with no step. A step that needs a person is declared with
`person`/`reason` and reported, never driven with synthetic input. A step that
needs the owned runtime installed is marked `signed_app`: the collector leaves
it out on the ad hoc developer app and runs it only with `--installed`.

### project-karabiner-strict-signature-finder-detritus

A `com.apple.FinderInfo` xattr on the Karabiner-Elements bundle root makes
`codesign --verify --strict` refuse a bundle that Gatekeeper accepts (Notarized
Developer ID, team G43BCU2T37; maintainer's Mac 2026-10-27, ledger L43).
`diagnostics/engine/field_check/checks.lua` (`only_finder_detritus`) therefore reports a
trusted bundle whose only strict failure is that detritus as
`info strict_only:finder_detritus`, not a failure. Action: treat any other
strict cause as a real signature failure; do not widen the benign list.
The owned runtime's administrator shell copies the downloaded installer helper
with `ditto --noqtn --noacl --noextattr --norsrc` before its strict
`codesign --verify`: the plain copy kept such detritus and the install failed
with a bare "administrator shell status 1" in two field runs (2026-11-05,
2026-11-06). Each step of that shell names itself on stderr
(`ergopti-step=<step> status=<n>`), and the launcher logs the shell's stderr
and relays the step in its answer line. Action: keep both when changing the
staged program; a status without a step is a regression.

### project-macos-vhid-extension-version-is-not-the-package-version

pqrs' VirtualHIDDevice package and its driver extension carry different
versions: package 8.5.0 installs extension `1.8.0`, and
`systemextensionsctl list` reports only the extension's
(`org.pqrs.Karabiner-DriverKit-VirtualHIDDevice (1.8.0/1.8.0)`). Judging the
listing by the package version called the pinned driver itself
`virtual_hid_incompatible` (field report 2026-11-06). The manifest pins both:
`virtual_hid_device.version` names the download and the update dialog,
`virtual_hid_device.extension_version` is the only value
`runtime_vhid.assess` compares. Action: when bumping the driver pin, read the
new extension version from the package's
`.dext/Info.plist` (`CFBundleShortVersionString`) and pin it too.

### project-macos-privacy-grants-read-through-the-launcher

Hammerspoon has no Input Monitoring query that cannot prompt, so the grant
read `unknown` in issue #104 (ledger L32). The field check asks the launcher
role `--input-monitoring status` (`InputMonitoringAccessWorker.swift`), which
calls `IOHIDCheckAccess` (reads TCC only) and never `IOHIDRequestAccess` (the
call that asks). Action: add any further privacy read the same way, through a
non-prompting native query in a launcher role.

The permissions assistant (`onboarding/ui/permission_dialog/assistant.lua`)
polls Input Monitoring and Screen Recording through `--privacy-access status`
(`PrivacyAccessWorker.swift`): a fresh process each poll, because
`CGPreflightScreenCaptureAccess` stays cached for a process's life, so the
runtime reads a grant only after a restart (the assistant then offers one).
Only `--privacy-access request`, reached from the Allow button, may prompt.
Its drag icon is the launcher role `--permission-drag-panel`: Hammerspoon has
no drag source and a web page drags a URL string, not the bundle's file URL the
privacy lists accept. The page reports its row slot and the runtime places the
icon there, moving it through the role's standard input (« at x,y »). Allow
opens the pane only after the request answered (or a grace): System Settings
does not redraw a list that gained the app after it opened. The page posts
`ready` before the runtime draws: an `evaluateJavaScript` sent while the page
loads is lost, and the poll redraws only on a change, so the rows once stayed
« Checking… » for good (field report 2026-12-18). Action: add a new guided grant
to the catalogue in `onboarding/engine/permissions.lua`, never a second flow;
any webview fed by a poll keeps its latest view until the page says ready.

### project-macos-field-run-step-details

Each step's `proves` line in `field_run.json` says what a pass shows; this
entry keeps only what a reader of a red report needs beyond it. A failing
step's codes are `fail_<check step>`: read the step's report and log window
before the day log. The Debug menu's own checks (`field_lease`,
`field_owned_runtime`, `field_network`, `field_toolchain`, `field_login_items`,
`field_composer`) are described in their window. Set Debug > Log level > DEBUG
before the run. The developer app's managed Ollama is built from the repository
pins and needs Go, the Xcode Command Line Tools and python3 3.11.4 or newer.

- `field_permissions`: only Accessibility fails; Automation is skipped (it
  cannot be queried without a prompt); the signing identity (team or ad hoc)
  says whether a rebuild keeps the grants.
- `field_event_taps`: the taps are keyDown, loopbackKeyUp, flagsChanged and
  mouse, named; the probe is the worst of five 100 ms timers (late over
  250 ms); holds over 250 ms and 1 s are counted.
- `field_input_sources`: the enabled list is the text-input system's, not the
  preference; `.keylayout` files go through `xmllint` as XML 1.0 with their C0
  control references blanked, `Info.plist` files through `plutil -lint`; a
  failure names the count.
- `field_storage`: the keystats quick check opens the database `-readonly` and
  `immutable=1` so the ingest never meets a lock; an issue counts only when a
  second scan sees it, and damage names the issue line count only; a running
  cache rebuild is held for the scans (`keystats_writes=rebuild_held`). The parsed
  files are `config.toml`, `tap_hold.toml`, personal hotstrings and
  personal info, with the driver's TOML reader. The logs probe file is removed
  at once. `keystats_cache_place` is `caches`, `legacy_left` or
  `outside_caches` (cache under `~/Library/Caches/Ergoptia/metrics`, no
  `<TMPDIR>/ergopti_metrics/<device>/db.sqlite` left).
- `field_launcher_roles`: any exit other than 64 to malformed
  `--managed-http-worker` arguments, or a timeout, means the role did not
  dispatch; the GET is the one `native_http.py` sends. An exit 64 on the GET
  (the 2026-10-30 `native_child_status=64`), a refusal stage or `not_reached`
  names where it broke.
- `field_network_hosts`: the hosts are the keys of
  `common/core/text/data/identifiers.json` (`github`, `github_api` for the update feed,
  `huggingface`, `ollama`, `ollama_registry`), one HEAD after the other; the
  registry is probed at `/v2/` because its root answers 503; any answer below
  500 passes, a failure names the native reason by host key. Nothing is
  downloaded.
- `field_ollama_blob_host`: the blob host is the Ollama registry's redirect
  target; Windows ports the route plan in `vendor/ergopti_route_plan.ps1`.
  `blob_range` asks two bytes of that blob: `honoured`, `ignored` (information:
  a relay answers 200, and the managed daemon's `AlignRange` skips to each
  part's offset, reloading the skipped bytes) or `wrong_range`. The registry
  answers a blob HEAD itself (`registry_served`) but a GET with a 307 to its
  storage, so the ranged GET follows up to ten HTTPS hops to planned hosts,
  as the daemon does, before it judges the answer.
- `field_app_health` runs after the AI steps. "Since the app start" is the
  launcher's `ps` elapsed time (`app_uptime_s`); it reads the driver's
  `crash_reports` folder and `~/Library/Logs/DiagnosticReports` for
  ErgoptiPlus and its launcher roles, Hammerspoon, Ollama, Python and
  Karabiner, failing as `<process>:<count>` with the three newest listed by
  closed tokens (hang or crash, exception, signal, termination namespace).
  Earlier starts' reports and other apps' are counted only. The footprint
  fields are `memory_footprint_mb`, `memory_region_1..5` and `lua_heap_mb`.
- `field_ai_local` runs after the AI steps and only reads: the owned Ollama
  binary passes `codesign --verify --strict`; a stopped server skips (never
  started here); the token is predicted with the smallest catalogue model
  already installed (none: skip, never a download).
- `key_accounting` (check `typing_selftest`) types `wkjx` into the app's own
  scratch field after bringing it to the front, checking focus before each key
  (a lost focus stops with its code, no key reaches another app). The keys are
  selftest keys (`SyntheticInput.emit_selftest_key_stroke`): the keymap decodes
  them as typing only while the developer runtime's published scratch window
  has the focus and consumes them anywhere else (one `keymap.selftest_gate`
  warning per run), keystats never counts them, and typing stops before a key
  while the keymap taps are off (`keymap_tap_off`). They are posted after
  Karabiner, so the virtual keyboard path and the ledger's double count stay
  `physical_keys_only`. `presses_seen` stays the strict total; the counter
  also sorts each press by provenance, read with `EventProvenance.classify(e,
nil)` so it never takes a consumer's dedupe slot (`key_down_classes`
  `self_<deliveries>_<distinct>:owned_:foreign_:unread_`), and a mismatched
  field is located by `field_text_shape` (`len_:prefix_:suffix_` and
  `extra_typed|extra_other`), never by its characters.
- `hotstring_roundtrip` runs after `key_accounting`: the first shipped, enabled
  terminator hotstring with a plain lowercase trigger no other file registers,
  typed after a Space and followed by Space; the field holds the Space and the
  expansion (plus the Space unless Space is a consumed terminator);
  `terminator_to_text_ms` is named. Codes: `keymap_absent`,
  `no_enabled_trigger`, `space_not_terminator`, `not_expanded`,
  `mismatch_<n>_bytes` (with `hotstring_text_shape`: `prefix_1` and a long
  suffix is a leftover trigger byte, a zero suffix a doubled terminator),
  `typing_incomplete`.
- `prediction_tooltip`: the active model must already be on the Mac (listed
  by a running Ollama, or an MLX model in the cache; nothing is started or
  downloaded); it types `le chat dort sur le ` and waits 45 s;
  `keystroke_to_tooltip_ms` is last key to tooltip. Predictions turned off
  skip as `llm_disabled` (never turned on). Codes: `no_installed_model` (a
  remote backend included), `tooltip_not_shown`, `typing_incomplete`.
- `field_capslock_chord` reports `delivered:N` or `never_delivered`; on
  `never_delivered`, drop the slot's macOS recommendation with a reason.
- `field_gesture_frames` proves the capture stamps that L46's three-finger
  timing uses.
- `field_owned_install` (before `field_owned_runtime`): on a Mac without the owned
  runtime it calls the facade's install directly (no dialog); the macOS
  administrator prompt is the one human step. `installed` fails with the
  install port's reason (`install_cancelled`, `install_refused`,
  `install_driver_failed`); `driver_active` waits up to 840 s for pqrs' driver,
  opening Login Items & Extensions once, and fails `not_approved`. The next
  step, `owned_install_reload`, reloads so the owner admits the runtime. An
  installed signed app runs the field run only when the collector opened it
  with `ERGOPTI_FIELD_RUN_ROOT` (`--installed`); the automatic install offer
  and the approval watch stay off while a field run drives.
- `field_owned_start` and `field_owned_pause`: the pause's resume follows the
  run and reloads, so the next run's `field_owned_start` proves close on
  resume.
- `driver_reload` is the last step: the configuration is put back, the run's
  state goes to `resume.json`, the reload goes through the termination
  coordinator, and the resumed run takes a fresh configuration snapshot for the
  guard; `reload_ms` is request to ready field run. A reload refused, or
  accepted and never started, fails by name.
- `field_menu_build` rebuilds the tree as a state change does and AppKit must
  accept it; the slowest rows are `id:ms`, three of them.
- `field_boot_cost` runs after `field_composer`; the three slowest stages are in
  its log window.
- `field_idle_cost`: 30 quiet seconds started from a collected heap
  (`idle_pre_collect_ms`), bound 3 % (`idle_cpu_percent`); the timer callbacks
  that ran (`idle_timer_1..3` as `file:line:count:ms`, `idle_timer_ms`,
  `idle_other_cpu_ms` for the rest) and holds over 250 ms are named.
- `field_slow_lines`: one `awk` pass over today's log (only a summary reaches
  the task's pipe) tallies HotPath `Slow <segment>: X ms own` lines and the
  `Slow ingest tick`, `Slow preferences save`, `Slow ignored-window probe` and
  over-budget diagnostics lines. `slow_dominant` names the segment with the
  most own time (the five largest in the log window); the others are
  `count:worst_ms` with the worst line's largest stage (`slow_*_stage`,
  `slow_diagnostics_collector`) and metadata forks (`slow_*_forks`,
  `count:ms`); `slow_hold_phase` and `slow_layout_menu_phase` are `name:ms`.
  `log_lease_bound_failures` and `log_layout_change_before_baseline` fail on a
  `Lease-bound input startup failed` or `Layout … detected change before its
baseline` line (item 38).
- `field_log_signals` runs after `field_slow_lines`, one `awk` pass over
  today's log that prints counts and enumerated names only.
  `log_capture_stamp_errors` (the gestures « has no capture timestamp »
  ERROR, L46), `log_window_toggle_errors` (any `window_toggle` ERROR) and
  `log_start_rollbacks` (a dynamic or personal hotstring start or publication
  rolled back) fail on any line. `log_three_finger_rejections` (count and most
  frequent gate), `log_held_key_moves` (« Synthetic text moved off a held
  key ») and `log_prediction_activity_cancels` (count and most frequent
  activity) are information; the last two kinds are DEBUG lines, so a 0 at a
  higher log level says nothing. `log_keystats_rotation_warnings` (« Midnight
  rotation stalled » or a day rollover that kept `today.log`) and
  `log_digest_mismatches` (an Ollama pull that failed its digest check, even
  retried) fail on any WARNING or ERROR line. `log_prediction_switch_cancels` (the
  « application or window switch » reason, whose spaces the generic count
  refuses), `log_window_toggle_opens` and `log_window_toggle_raises` (the DEBUG
  toggle lines), `log_hotstring_expansions` (auto and terminator expansions)
  `log_boot_completions`, `log_api_key_absent` (« Keychain holds no key for
  entry … ») and `log_api_key_reentered` (« API entry key change staged ») are
  counts, as are the event lines added for the guided steps on 2026-11-11 (one
  per event): `log_gesture_swipe_dispatches` (« Gesture dispatched:
  slot=swipe_3… », DEBUG), `log_scope_commits` (« Scope <scope> <mode>
  committed »), `log_tap_hold_word_resets` (« Tap-hold command marker received
  (word reset: yes) », logged after the eventtap returns), `log_layout_emulations_on`,
  `log_number_row_applies` and `log_pages_dark` / `log_pages_light` (« Webview
  '…' rendered in the <appearance> appearance », DEBUG, from
  `hs.host.interfaceStyle()` at the first load). The guided steps watch them rise and the
  TODO summary bounds (`min` 4 boots for the production profile).
- `field_raw_telemetry` runs after `field_ai_local`: one read-only, lock-free
  `sqlite3` query names the `events_window_topo`, `events_av` and
  `events_network` rows per kind of the shared reducers (`topo_<kind>`,
  `av_<kind>`, `network_<kind>`, 0 when absent); `telemetry_db` skips as
  `metrics_not_started` with Metrics off. The guided steps read it before and
  after their gesture.
- `field_physical_shortcuts` reads the counts `shortcuts/adapters/physical_shortcut_hook.lua`
  keeps (`M.counts`): `physical_suppressed` and `physical_delivered` (the editor
  window and its guided steps are removed; a slot is saved in `config.toml` by hand), and
  `physical_delivery_balance`, which fails as `unacknowledged:<n>+dropped:<n>`
  (each suppressed key has exactly one outcome; a stop inside the running action
  leaves its outcome to the action). Delivery unavailable, no slot bound or no
  press skip by name.
- `field_engine_icon` reads the running engine's `Info.plist`
  (`hs.processInfo.bundlePath`): `engine_icon_file` must be `ErgoptiPlus`,
  `engine_icon_name` absent (a `CFBundleIconName` sends macOS to Hammerspoon's
  asset catalogue) and `engine_icns` present. Hammerspoon sets no icon at run
  time and `hs.dialog.blockAlert` gives its `NSAlert` none, so with all three
  passing a hammer still drawn in an engine dialog is a stale Launch Services
  entry (`lsregister -f` on the embedded app). An engine outside Ergoptia.app
  skips as `not_embedded`.
- The guided steps (`kind = "guided"`, `diagnostics/engine/field_run/guided.lua`) run as
  one block before `field_owned_pause`: each publishes its gesture in
  `prompt.json`, the collector prints it (👉 GUIDED) and, on a terminal, writes
  `answer.json` from y, n or s. `observe` steps read their check before the
  prompt and every `poll_seconds` until each `until` report step rose (or
  turned to a failure; a `steady` count that rose fails them as
  `rose_<step>`); `attest` steps take the person's answer and still run their
  check, whose failure overrides a pass. No gesture or answer in
  `gesture_seconds` is `needs_person` (`gesture_not_observed_<n>s`,
  `no_answer_<n>s`); a skip is `skipped_by_person`. A menu attest can change
  the configuration: the guard puts it back and names it. No mode leaves
  the block out: one report does everything. `tools/dev/field-report/field-todo-summary.py` then gives every
  TODO « To confirm on the Mac » point its verdict in `todo_summary.md`
  (`diagnostics/data/field_todo_coverage.json`; docs/tooling/macos-field-report-coverage.md).
- `field_fifo_safety` works in its own folder under `TMPDIR`, attaches a reader
  first so a regressed guard cannot freeze the app, checks `followed_mode`
  gives `named_pipe` and `exists` sees it, and removes the folder.
- `field_local_servers` runs after `field_ai_local`: a missing descriptor is
  `undescribed_<n>` (else `servers_catalogue`); the sweep is the AI menu's own
  (process, settings file, listening port, then `GET /models`) and names each
  `server_<id>` as `up:<port source>:<models>`, `not_running:<port source>`,
  `needs_key:...` or `no_answer:...`. A server added to the shared list is
  reported with no driver change.
- `field_apple_shortcuts` runs before `field_owned_pause` and lists the
  Shortcuts library through the run_apple_shortcut owner and
  `shortcuts list --show-identifiers` (`shortcuts_listed`, the count). It then
  runs the shortcut named `<app display name> Field Test` (`{@app} Field Test`, derived from manifest/products.json) end to end (`field_test_run`,
  the owner's closed category, or `not_started`). Without that shortcut
  `field_test_shortcut` is skipped as `absent` (`no_listing` when the list
  failed): create it once in Shortcuts as a shortcut that does nothing.
- `field_tap_copy` reads what the user's own copy taps did since the driver
  started (`hotstrings/engine/expander/tap_copy.lua` statistics) and never types or writes
  the clipboard. `copy_watch` fails as `keymap_not_started`; `copy_window` is
  `w<window>:<key>:<deployed ms>+...` and fails as `short:` when Karabiner got
  a key a timeout below the lone tap window (`no_copy_tap` skips it);
  `copy_counter` fails as `unreadable`. `copies_sent` (`<n>:held_<ms>+...`),
  `copies_verified`, `copies_on_retry`, `copies_unchecked` and
  `taps_without_copy` (`past_<n>:within_<n>:held_...`) are information;
  `copies_lost` fails on any copy that never landed, even sent again.
- `field_pac_fallback` runs after the AI downloads: one `awk` pass counts the
  PAC-then-direct lines of every writer (shell admission, Swift spool, Python
  receiver, Ollama pull). `pac_fallback_counts` is `warnings:worked:failed`,
  `pac_fallback_stages` the stages; `pac_fallback_outcome` is
  `no_pac_failure` (information), passes as `direct_worked`, and fails on
  `no_outcome`, `direct_failed` or `unlisted_stage:<stage>` (outside
  `proxy_policy.json` `pac_unavailable_fallback`).
- `field_layout_rows` runs after `field_idle_cost`. From the shipped Ergo-L
  file it writes `~/Library/Keyboard Layouts/ErgoptiFieldRows-<n>.keylayout`
  under a new name and id, enables it through the enabled-sources preference,
  selects it and reads it back from a fresh process (`rows_build:keys_13` when
  the launcher's keyboard probe types its thirteen base cells); a second build
  that also moves the edge keys replaces it live (`rows_replace`, design note
  M4); every check build is then disabled and deleted (`rows_retire`) and the
  selected id and `AppleEnabledInputSources` must equal the ones read before
  (`rows_restore`). `rows_ghosts` counts builds listed until logout (M5a).
  Codes: `requires_logout`, `select_refused`, `readback_mismatch`; the log
  window names each build and the source id the probe read.
- `field_tap_hold_thresholds` reads the deployed `karabiner.json` of the
  selected runtime and checks every managed manipulator with `to_if_alone` on a
  tap-hold key (`thresholds_checked`, the count): its tap timeout and held-down
  threshold equal the key's own delay, else the global one (PAR-15).
  `thresholds_match` fails as `mismatch_<n>:<key id>:<actual>_not_<expected>`;
  a mismatch with green unit tests means a stale or rewritten deploy.
- No compiled AppleScript is committed: the macOS build compiles each droplet's
  `main.applescript` and proves the result comes from it
  (`tools/build/compile-macos-applescripts.py`), and `run-macos-dev-app.sh`
  compiles it in the clone. The committed Encryptor `main.scpt` predated the fix
  of its source and still passed the password as an `openssl` argument.
  `test-macos-applescripts.cjs` refuses a tracked `.scpt`.

## Keyboard input sources: read the state from a fresh process

Writing `AppleEnabledInputSources` (com.apple.HIToolbox) turns a layout on at
once on macOS 26, with no logout and no agent restart, but a process that
already used TIS keeps its stale list: it reads enabled=false and its
`TISSelectInputSource` answers -50, while a process started after the write
sees the layout on and selects it (probe v5, P5). Hammerspoon is such a stale
process, so `hs.keycodes` cannot confirm a fresh install: use
`InputSources.confirm_source_async` (a child calling Carbon through ctypes). A
rewritten enabled loose layout applies after `TISRegisterInputSource` on its
file (P8 a). SystemUIServer is `com.apple.SystemUIServer.agent` in `gui/<uid>`;
a kickstart of `user/<uid>/com.apple.SystemUIServer` answers 113. The same
Ergopti bundle in ~/Library and /Library makes macOS renumber one copy's ids.

### project-keylayout-rows-keep-shortcut-keymaps

A `.keylayout` without a Command or Control `keyMapSelect` (Ergo-L) sends Cmd+1
and Ctrl+1 to `defaultIndex`, usually the plain keyMap 0. Rewriting that keyMap
for the number-row options would therefore change the shortcuts too, while the
XKB converter reads each level before its swap and keeps them.
`layouts/keylayout_rows.lua` first routes every press with Cmd, Ctrl or Option
that selected a rewritten keyMap to a verbatim copy of it (exact
`keyMapSelect` entries inserted first, since the first match wins).
`test-keylayout-row-options.cjs` proves the edited file against the converter
on the registry layouts. Action: any other `.keylayout` rewrite (per-key edits)
goes through the same copy, and tag positions come from `layouts.keylayout`
(`positions`, `key_positions`): the single-reader gate refuses a second
scanner. A macOS build of a changed layout always gets a new name and id
(probe M3); `field_layout_rows` proves the live replace on the Mac.

### project-macos-physical-capture-is-the-owned-runtime

The macOS consumers of physical key positions and media events exist
(`keystats/media_store` replays through `aggregator/core.media_policy`; the
shortcut editor, removed on 2026-12-01, read `physical_capture.position_available`), but their only
producer is `metrics/engine/capture/physical_capture.lua`, which only the owned
Karabiner runtime starts (`diagnostics/adapters/runtime_capture_port.lua`, dormant behind
`[karabiner] runtime = "owned"`; checked 2026-10-31). Action: native position
capture on macOS is item 31's production capture owner; do not plan it as
separate work.

### project-hs-installed-source-owner-outlives-the-lua-vm

The signed module `installed_physical_source.so` keeps its acquired owner in a
process-global (`active_owner`), which a reload does not reset: a new Lua VM
gets `acquire() == nil`, with no reason, until the previous owner reports
`closed()`, i.e. its final request was made (the userdata's `__gc` at
`lua_close` makes it) and its capture child exited with 0, 74 or 77. A reload
that boots before that child retires saw « the native owner refused to be
acquired », the clock step failed (`clock_start_refused`) and Karabiner stayed
unadmitted (2026-12-08). The capture port therefore acquires the owner before
preparing its single-use session and retries a refusal (`ACQUIRE_ATTEMPTS` ×
`ACQUIRE_RETRY_SEC`, inside the runtime owner's 30 s readiness budget); the
installed-source port never latches a refusal. That retry was not enough
(2026-12-09, v1.1.3: every reload of a session refused): a child that ended
any other way (exit 70, a signal) or blocked on its unread stdout kept the owner
unclosed for the whole process. The module now stamps each Lua VM with a
generation in its registry, orphans an owner whose userdata is collected
(SIGTERM, pipes closed), and `acquire` reclaims an earlier VM's owner once its
exact child (pid + birth time) is gone, SIGKILLing that exact child after 5 s;
every refusal is `nil, reason` (`held`, `retiring`, `reclaim_refused`,
`identity`, `allocation`) and only `retiring` is retried. hs.shutdownCallback
calls `M.shutdown_all()`. The module is compiled by every app build
(`build_macos_app.sh`), not by the runtime build. Action: keep a strict
retirement for an owner of the live VM; relax it only for a proven-gone child
of an earlier generation.

### project-macos-boot-stages-measure-off-mac

The installed-application boot scenarios (`tests/e2e/boot`) run the real
`init.lua` headlessly; `tests/bench/bench_boot_stages.lua` reads each
BootProfile stage's `cpu` figure from them (the world's clock is virtual, so
wall times read 0 ms). In a container set `USER`: the logger's privacy identity
refuses an account-less boot ("Privacy initialization refused"). A sampling hook
through `LUA_INIT_5_4` attributes a stage; the JSON there is pure Lua, so
`hs.json`-heavy stages look slower than on a Mac. Measured 2026-11-11: module
compile, the hotstring registry and the config migration dominate the boot's Lua
CPU. Action: measure the Lua side here before asking for a Mac run, and confirm
native costs with the report's field plan.

### project-macos-runtime-control-is-the-runtime-entry-point

To start one local (runtime, model) pair, wait until it answers and stop it,
call `require("ai.engine.runtimes.control")`:
`start({ runtime = "mtplx"|"mlx"|"ollama", model = <catalogue name, HF repo or
Ollama tag> }, function(ok, reason, session) … end)`, then
`stop(session, callback)`. The session is `{ runtime, model, model_id, base_url,
openai_base_url, stop }`: every runtime answers
`POST <openai_base_url>/chat/completions` with `model = model_id`.
`runtimes_of(name)` lists the runtimes a catalogue model has a build for, and
`available_runtimes()` says which run on this Mac. MLX and MTPLX servers bind a
free port of `mtplx_runtime.json`'s `port_range` (3470-3479) beside the user's
own MLX server; Ollama loads the pulled tag in the owned daemon and `stop`
unloads it (`keep_alive` 0). Nothing downloads: a missing runtime or model
fails with `runtime_missing` or `model_missing`. The state machine is the
shared, port-injected `packages/services/ai/src/common/engine/runtimes/server_lifecycle.lua`;
`tests/unit/ai/engine/runtimes/test_mtplx_runtime.lua` drives it with a fake
host. Action: the benchmark and any later runtime use this API instead of
spawning servers themselves; a Linux vLLM-MTP runtime (vLLM serves Qwen MTP
heads through `--speculative-config`) would add an adapter here and a row to
`mtplx_runtime.json`'s sibling, not a second lifecycle.

### project-macos-mtplx-is-an-owned-mlx-runtime

MTPLX (`mtplx==2.13.3`, Apache-2.0) lives in its own venv
(`packages/services/ai/src/macos/engine/runtimes/mtplx_python`, built by `ensure-mtplx-deps.sh`)
because it pins `mlx==0.32.2` while the MLX backend runs mlx 0.31.2. It reuses
the pinned uv the MLX install placed, so the page offers "Install MTPLX" only
once MLX is installed (`model_browser.reason_mtplx_needs_mlx`; the script exits
3 with `UV_MISSING` otherwise). Packs are pulled into
`Application Support/Ergoptia/mtplx-models` (`--cache-dir`), never the MTPLX
app's `~/.mtplx/models`. Selecting an MTPLX row starts Ergoptia's server and
hands it to the local-server discovery (`local_servers.json` row `mtplx`:
command line `mtplx.server.openai`, `--port`, fingerprint `owned_by` "mtplx"),
so predictions go through the API backend's OpenAI path; the MTPLX server
stops when another model is selected and in `terminate_helper_processes`, and
`MTPLX_APP_PARENT_PID` stops it if Hammerspoon dies. Action: keep MTPLX's
flags in `mtplx_runtime.json` and re-read `mtplx/cli.py` before a version bump.
