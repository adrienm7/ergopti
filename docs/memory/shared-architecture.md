<!-- docs/memory/shared-architecture.md -->

# Shared architecture memory

## Ownership and vocabulary

### project-shared-tree-layout

`common/` is a source of truth per layer, not a dumping ground. Drivers may own
adapters and runtime orchestration while consuming shared schemas, constants,
and generated data. Bypassing the shared source creates silent drift.

### project-the-app-folder-is-a-manifest-id-and-the-bundles-mirror-it

The app lives at the `ergoptia` id of `manifest/paths.json` (`apps/ergoptia`
since 2026-12-20, `static/ergopti_plus` before). No code spells its folder:
Windows reads `_AppDir` (the manifest path under the extracted bundle when
compiled, the script folder's parent in a source run) and `_StaticDir` is the
folder that holds it; the Windows bundle (`windows_bundle_manifest.json`) and
the macOS app (`Contents/Resources/apps/ergoptia`, static root
`Contents/Resources/apps`) keep the repository layout below their roots, so a
`../..` walk resolves the same in a clone and an installed app. The site keeps
the app's public URLs (`/ergopti_plus/…`) through a public map entry, not
through the folder. History files keep the paths of their day: read them
through `repoPaths.currentPath(file, 'ergoptia')`, never by spelling the
former root. A pin that names a past place (the old side of an inverse
table, a whole-source hash pin) carries a `move-folder: history` comment or
block, which the mover and any path sweep must leave as written: a sweep
that rewrote both sides of one once broke the HTTP oracle. The Go module path of the native relay stays
`…/static/ergopti_plus/…`: the committed binaries embed it. Action: when the
app moves again, change the manifest and run the mover; when its inner
layout splits (plan section 9.8), move the bundles' targets with it.

### project-the-linux-layout-has-three-folders-and-install-sh-reads-them-from-paths-env

`static/ergopti/linux` left on 2026-12-21 in three: the version folders
(`ergopti.linux`, `packages/layout/layouts/catalog/platforms/linux`), the XKB
generator (`ergopti.linux.xkb_generation`, in the generator package) and the
installer (`ergopti.linux.xkb_installation`, the app's Linux layouts adapters).
Every reader takes the folder it reads from the manifest: `install.sh` from the
generated `paths.env` (a checkout walks up to it, a packaged copy finds the
version folders beside it in `xkb_system/`, a pasted `curl` fetches it first),
`install/xkb_helpers.sh` and `build-linux-driver.sh` from the checkout root.
The packaged layout below `linux/` did not change. Action: never compose one of
these folders from another (`{ergopti.linux}/xkb_installation` is gone); the
site's command and both fetched folders are remote contracts.

### project-structure-plan-owns-the-tree-shape

The target tree of every driver and of `common` is feature-first, decided by
the maintainer on 2026-11-11, and computed, not typed:
`tools/audit/structure/rules.cjs` maps each tracked file to
`<feature>/{engine,adapters,ui,data,native}/` or to `core/<domain>/` and
`platform/<domain>/`, strips the file-name prefixes the folder repeats, and
names the layers-and-chords feature `keyboard`; tests mirror the tree under
`tests/<kind>/`. Until phase 2 runs (on the maintainer's go), a new driver file
takes the place those rules give it, and `test-structure-folder-bounds.cjs`
and `test-shared-literal-inventory.cjs` may only go down. A Lua module name
built at runtime (`"prefix." .. name`) must be listed in `RUNTIME_PREFIXES`, or
`apply-step.cjs --check-all` refuses. Move files with `apply-step.cjs`, never by
hand: it rewrites Lua names, `#Include` lines, paths and folder references, and
refuses a step that would let a driver module and a `common` module answer
the same Lua name.

### project-the-tap-hold-file-is-one-layout-translated-at-the-boundary

`tap_hold.toml` has one layout on every OS (`packages/features/tap-hold/catalog/common/SCHEMA.md`):
catalogue key ids, seconds, `+`-joined modifiers. It holds the keys and the
global delay only; every manifest row (`[tap_holds]` switch and timings,
`[mod_combos]` with its `<first>_then_<second>` pairs) lives in `config.toml`
on every driver since config schema v22 (maintainer decision of 2026-11-11).
A reader warns once about such a row left in `tap_hold.toml` and never reads
it; step `v21_to_v22` (op `import_companion`, M.run `companions`) moved them.
macOS keeps merging its old Karabiner model in
`platform/remap/config.lua` and translates only at the file boundary
(`platform/remap/tap_hold_file.lua`, `packages/features/tap-hold/src/common/engine/shared_file.lua`):
a save compares the model it started from with the one it ends with and
writes only the leaves that differ, so another driver's keys, fields and
spellings survive. Every writer stamps `[_meta] schema_version`: an unstamped
file is version 0 and the v0_to_v1 step drops delays equal to the retired
ones, so a macOS file without the stamp would lose a user's 350 ms on Linux.
Change the layout in SCHEMA.md, `shared_file.toml` and the corpus
`packages/features/tap-hold/tests/common/unit/tap_hold_shared_file/` together; each suite (Linux,
macOS, Windows) pins its own writers' pair byte for byte (`tap_hold.toml`) and
by value (`.config.toml` rows) and reads all three pairs.

### project-registry-flows-and-healthcheck-bridges-stay-per-driver

The layout registry store, the shortcuts catalogue, the healthcheck report runner
and the agent learning store are shared (PAR-72), but the layout install and
select flows and the healthcheck bridge stay in each driver: each converts the
layout for its own OS and reaches its own native collectors. Do not move them
into `common`; share only their rules and vectors.

### project-a-second-vocabulary-fails-silently

Use the same field names at every boundary. Translating a concept into a second
vocabulary often yields `nil` plus a plausible default rather than an exception.

### project-config-keys-are-generated-constants

Config keys, their leaf names and dispatchable menu command ids are generated by
`tools/codegen/settings/codegen-config-keys.cjs` from `config.schema.json` and
`menu_manifest.json` into `common/settings/_generated/keys.lua` (`KEY`, `LEAF`,
`COMMAND`), `common/ui/_generated/config_keys.js` and
`windows/_generated/config_keys.ahk` (`ConfigKey`, `ConfigLeaf`, `MenuCommand`).
Every table raises on an unknown name, because a misspelled string key reads as
nil and lets the default apply silently. `test-config-key-literals.cjs` ratchets
the hand-typed literals per file against
`tools/lint/baselines/config-key-literal-baseline.json`: a rise fails, and a migration must
lower the baseline (`--shrink`). Read the constant in new code; build a storage
key from the full `KEY` value, never from a section prefix plus a leaf.

### project-log-reasons-phases-and-tags-are-closed-enums

`reason`, `phase`, `[TAG]` and evidence-record field literals must belong to the
closed enums in `common/core/logger/data/vocabulary.json`, projected into
`common/core/ports/_generated/contracts.json` by `codegen-contracts-json.cjs`.
`test-logger-scalars-single-source.cjs` scans every driver with
`tools/lib/drivers/log-vocabulary-scan.cjs` and fails on an unknown value; prose or
runtime-built reasons and phases are held to a shrinking per-file baseline in
`tools/lint/baselines/log-vocabulary-free-form-baseline.json`. Reuse an existing value
and put detail in the message; adding a value is a deliberate vocabulary edit.

### project-no-lua-function-is-written-twice

`macos+linux.lua_function` in `tools/test/shared-literal-inventory-ledger.json`
is empty since 2026-12-07 (maintainer decision): a function the macOS and Linux
drivers both need lives once under `common/<feature>/engine/` and both
require it. The shape that worked for the 100 pairs removed: the shared
function takes what differs as parameters (the driver's logger and tag, its
file and environment functions, its log words, a `publish` or `persist`
callback), the driver keeps a one-line wrapper, and a module whose methods
both drivers carry installs them on the driver's class
(`SessionCore.install`, `RegistryEntries.install`, `InApp.install`). Direct
cases go in `common/tests/lua/driver_shared_logic_contract.lua`, which both
suites register. Mind the 200-local limit of a big driver file (macOS
`platform/remap/init.lua`): require inline there rather than add a local, and
re-pin `common/settings/data/features/behaviors.json` when an owner file
changes.

### project-lua-slow-segments-are-one-inventory

The macOS and Linux slow-segment logging (`[HotPath] Slow <segment>`) declares
what it measures once, in `common/metrics/engine/perf/hotpath_segments.lua`: name, drivers,
reason, and a `slow_ms` only together with the measurement that justifies it.
The shared contract `common/tests/lua/core/hotpath_segments_contract.lua` (run by
each driver's `test_hotpath_segments_declared.lua`) fails when a driver emits an
undeclared segment or drops a declared one; the Windows list stays in
`test-hotpath-segments-declared.cjs`. Linux spans in `infra/perf_counters.lua`
are always timed (two `luv.hrtime` reads, no string unless slow); a span that is
not an inventory segment (idle wait, tray, keystats flush) is timed but never
warns. `PhaseStats` bookkeeping is `common/metrics/engine/perf/phase_stats_core.lua` on both
Lua drivers and its port `packages/services/metrics/src/windows/engine/perf/phase_stats.ahk`, with the same phases
and evidence line. A new typing-path span joins the inventory, never a private list.

### project-fixed-field-lists-drop-flags

When a record schema grows, fixed allowlists silently discard new fields. Prefer
schema-owned projection or update every serializer, bridge, and test together.

### feedback-loader-target-explicit

AHK loaders and writers that populate a shared `Map` take that map explicitly.
They must not reach through a global with the same conceptual name.

### project-a-path-resolver-must-know-every-layout-that-ships

Path resolution is a product contract. Test packaged, source-tree, installed,
and test-harness layouts rather than assuming one directory depth. The layout
registry is found at the manifest's `layouts.registry` path below a root that
mirrors the repository: the checkout, the Windows bundle directory,
`Contents/Resources` of the macOS app (a `"root": "resources"` external of
`macos-bundle-manifest.json`) and the Linux driver root (`linux/<path>` in the
packages). Action: when it moves, move every one of those copies with it.

### project-the-app-reads-site-images-through-one-owner-per-driver

The logos, flags and app icons live in the site's image folder (`site_img` in
`manifest/paths.json`), outside the app tree. Windows reads them through
`_ImgDir` (`RepoPaths.Ids["site_img"]` under the bundle, `RepoPaths.Abs` from a
checkout), so its bundle keeps the folder's repository-relative path. macOS and
Linux read only the generated byte copies in `common/tray/data` and
`common/menu/_generated/row_icons`, pinned by `test-linux-tray-icon-assets.cjs` and
`codegen-linux-menu-icons.cjs`. Action: a new runtime image goes through one
of these owners, never a `../img` hop.

### project-a-depth-cap-is-right-for-a-provider-and-wrong-for-a-filesystem

Depth limits belong to bounded provider APIs, not generic filesystem discovery.
Use explicit roots or cycle-safe traversal for real directory trees.

## Cross-driver UI and data

### feedback-complex-settings-use-a-shared-webview

Reserve native prompts for very simple decisions. Configuration reviews and
long settings lists use one shared WebView on Windows, macOS and Linux, with
bounded window geometry, a scrollable list and a permanently visible action
footer. The obsolete-settings cleanup is the reference: preview every entry,
keep confirmation explicit, and preserve the backup-first transaction.

### project-a-caption-label-is-brandless

The window composer (`WindowTitle`, `window_titles.compose`) is the only place
that adds the product name, and the factories name a manifest window from its
`title_key`: Windows `WebViewHost._CaptionLabel`, macOS `show_webview` with an
`app_id`, Linux `webview_manager.app_caption`. A caller that brands a label, or
a locale caption that already starts with the brand, shows it twice (the
cleanup window and the API-entry dialog both did). The static audit could not
see either: it resolves call arguments, not an option read back later or a
parameter passed through a helper. `(window-title-brand-once)` builds every
manifest window in all 21 locales on each driver; open a new window by its app
identity rather than a translated title.

### project-bundled-apps-are-separate-processes-on-one-container

App Cloner and Encryptor exist on the three drivers and always run as a process
of their own: macOS bundles, Linux `linux/apps/*.lua` under the daemon's
interpreter, Windows `--bundled-app` (`apps/bundled_app_entry.ahk` from source,
the main executable when compiled, dispatched in `ErgoptiPlus.ahk` before the
driver boots, so `BundledApp_Main` must never return). A 600000-iteration key
derivation or a modal dialog inside a driver stalls its keyboard hook. The
Encryptor file is OpenSSL's `enc` envelope wrapped in a header and an
HMAC-SHA256 tag, declared in `packages/features/apps/catalog/common/encryptor/format.json` and
`apps/ergoptia/docs/security/encryptor_format.md`; change it only
together with `packages/features/apps/tests/common/unit/encryptor/vectors.json`, which every
driver decrypts (the former bare envelopes included) and Windows and Node
re-create byte for byte. Never trust CBC padding as a password check: it
passes about one wrong password in 256 (`padding_wrong_password` is one).
`openssl enc -S` omits the `Salted__` header on OpenSSL 3, so a fixture sealed
with a fixed salt is headerless; seal a former-container fixture with a random
salt. App Cloner isolation is
`packages/features/apps/catalog/common/app_cloner/families.json`; macOS's hand-written detection is held
to it by `test-app-cloner-families.cjs`. A Windows program of no family cannot
get its own profile (a shortcut cannot redirect `%APPDATA%`), so its clone is
labeled a second shortcut, never presented as isolated.

### project-a-cloud-provider-is-catalogue-data

A cloud provider is a row of `packages/services/ai/catalog/common/api_providers.json`; the three
drivers read it generically, so adding one needs no driver code. Two shapes
carry what a plain key and address cannot: a `base_url` holding `{name}`
placeholders is an address the add-entry form fills (`api_url_template.lua`,
AHK port), and an `auth` block makes the requests carry an access token
exchanged from the key (`api_token_exchange.lua`); its optional `assertion`
block signs an RS256 JWT for a key of the named JSON type (a Google service
account) with the pure-Lua `common/core/crypto/engine/` signer, which a driver must
step through `api_token_exchange.drive` over timer ticks: a whole signature
takes about 0.25 s of Lua 5.4 and would stall the event taps. Every row needs a
thinking-off vector and a recorded listing or its reason
(`test_api_provider_catalogue.lua`); read the provider's own documentation for
each field and name it in the row's `_source`.

### feedback-ui-must-be-i18n

All user-facing text uses the locale system in every supported language. English
is the canonical key set; developer logs remain English.

### project-a-page-that-builds-labels-from-data-waits-for-i18n

`packages/services/i18n/src/web/i18n.js` fills `data-i18n` attributes and stores the active locale
in `window._i18n_strings`, but a page that builds its text from data (the layer
editor's keys, actions and picker) has nothing to read until the locale fetch
lands. Draw again on the `i18n:applied` DOM event i18n.js fires after every
apply; a page drawn once at `init()` keeps raw keys on screen.

### project-nav-layer-key-is-one-table

Ergopti Lab's « Navigation layer » entries import the user's layers.toml
as the source's `nav` layer, held by the key whose hold enters the layer
today. Each driver finds it in its own vocabulary in its window-free
nav_layer_save owner: Windows maps a tap-hold id to a registry code
(`NAV_LAYER_SAVE_TAP_HOLD_KEY_CODES`), macOS matches the Karabiner key code
in the ISO form of `platform/remap/nav_layer.lua`, Linux the tap-hold
engine's evdev code. Action: change the contract with
`common/tests/corpus/layer_editor/layer_keys.json` and
`test-nav-layer-keys.cjs`. The navigation layer editor window and its
per-key legends were retired on 2026-11-15.

### project-a-network-failure-picks-its-surface-from-its-kind

Each cause of `common/core/network/data/managed_network.json` carries a
`kind`: `offline` (the network or route is missing: a calm notice, INFO,
no Report), `unavailable` (the server is late or failing: try later) or
`error` (the app's error path). A host decides its window, log level and
Report button from the kind (`contract.kind`, `ManagedNetworkFailureContract.Kind`),
never from the cause name or an HTTP code. A DNS failure or a refused direct
connection is the `unreachable` cause, not `offline`: the vectors
`curl_*_is_not_offline_proof` keep that line. The update check maps kinds to
its page phases in `check_result.classify_failure` and
`UpdateCheck_ClassifyFailure`, pinned by `check_session_vectors.json`
failure_reasons. Action: add a cause with its kind and a vector, and route a
new network feature's failure through the kind.

### project-inline-webviews-cannot-fetch-their-locale

macOS loads every shared page inline (`wv:html`, about:blank origin) and
WKWebView refuses its `file://` locale fetch; WebKitGTK refuses it too unless
`allow-file-access-from-file-urls`, which the Linux driver never sets. Only
Windows' virtual host serves the fetch. The page's strings therefore come from
the host: the macOS and Linux builders seed `window._i18n_strings` (the
`catalogue()` of the locale core: active over en over fr) in the boot script.
The store in i18n.js only merges; a replacing `apply()` let the always-failing
fetch wipe the host's strings and the diagnostics page showed raw keys.

### project-a-host-sends-the-whole-catalogue

A page reads keys of families its own folder does not name: the Studio
draws the layer model's `layer_editor.key.*` key names and the action
labels beside its `layout_editor.*` keys. The Windows host once sent the
Studio a prefix-filtered subset and the board read
`layer_editor.key.shift` for Shift. Action: a host that sends a page its
strings sends the whole catalogue (`LayoutManager_EditorStrings`), as
macOS and Linux seed it; only a window's own markup list (strings.json)
is a declared subset. A key built at run time (`'prefix.' + id`) needs a
family module in `tools/test/lib/i18n-dynamic-keys/` that enumerates its
ids from the code's data (`test-i18n-referenced-keys-resolve.cjs`).

### project-shared-ui-logic-is-a-classic-script

`package.json` declares `"type": "module"`, so Node loads any `.js` under
`common/ui/` as an ES module and a `module.exports` branch never runs. Page
logic that Node tests need (the layer editor's `layer_model.js`) is a classic
script defining one top-level `var`; the tests run the page's scripts in one
`vm` context, as the browser does, and read that global from it.

### project-app-window-css-needs-an-unsized-root-and-build-time-colours

The shared app windows (`common/ui/*/style.css`, `theme.css`) are written in
rem against the browser's 16 px root, and the WebView floors (WebView2 87,
macOS 11 WebKit, WebKitGTK 2.32) lack `@layer`, `oklch()`, `color-mix()` and
`:where()` on WebView2 87 (theme.css already uses it there). On 2026-12-22 five dialog sheets' `html, body {
font-size: 13px }` made the root 13 px on every page linking them and drew
44 px targets at 36 px; only the browser accessibility suite saw it.
Action: size text on `body`, never on `html` or `:root`
(`test-css-px-to-rem.cjs` refuses it); derive colors from the base hues of
`common/core/ui/data/web_theme_scale.toml` through
`codegen-web-theme-scale.cjs`, which writes plain hex; do not ship a modern
color function or `@layer` to the app windows until the floors move, which the
maintainer set for the release after v2.0 (`maintainer-decisions.md`).

On 2026-12-22 the hotstring editor, the palette and parts of three other windows
were written inside `@layer`, because the CSS ratchet asked for it everywhere:
an older engine drops the block with every rule in it, so those windows lose
their look, not one declaration. Action: `test-app-windows-engine-floor.cjs` now
refuses `@layer` in an app window's sheet and reads the pages' inline scripts,
and the ratchet asks for layers on the website only.

The Lab, trainer, analyzer and optimizer pages follow the same rule, and the
website shows them in frames, so their root stays 16 px there too. `keyviz.css`
does not: the website loads it into its own pages, whose root is 14 to 18 px, so
it keeps px until that root is the browser's. In a container query, `em` is the
container's font size: write its breakpoints in `rem`, a media query's in `em`
(`css-px-to-rem.cjs` does both).

The app windows are styled by class; an ID in their markup serves the scripts
and ARIA only. A script sets a state with `classList`, never by assigning
`className` on an element fetched by its ID, which would erase the class it is
styled by (`test-shared-ui-classes-survive-scripts.cjs`). Two pages load the
error window's sheet beside their own: a class both name (`status`) collides,
where the ID did not. Tints are `rgba(var(--scale-<role>-rgb), a)`: the
generator writes the channels because no floor engine derives them. A new
measure's hue is one line under `categories` in `web_theme_scale.toml`.

Every color that flips lives in that file: `theme.css` has no dark block, and
`test-shared-ui-theme.cjs` refuses one. A palette validated as a set (the
charts') goes under `[fixed]` as a light and dark pair. Every window follows the
system except the onboarding (`maintainer-decisions.md`), which pins its look with `<html data-theme="dark">` (or `light`), which also gives its
bare fields, scrollbars and focus ring the right appearance; without it a light
system hands a dark window light values. A script reads a `theme.css` token as
`ThemeTokens.color('name')`, without the `--theme-` prefix: search for both
spellings before calling a token dead.

### project-each-release-states-its-minimum-system

The updater runs in the installed version, so a floor raised later only holds if
that version already checks it. Each release's notes carry one line,
« Minimum system: macOS 11.0, WebView2 87.0.664.8, WebKitGTK 2.32 », written by
`tools/build/release/release-minimum-system.cjs` from
`packages/services/updater/catalog/common/minimum_system.json`; the GitHub API
and the Atom feed both give it back. Before it offers or installs a release, a
driver compares the entry of its own system (`minimum_system.lua`, its page and
AHK ports, one vector file): the check offers the newest release this computer
can run and names the one it withheld. A release without the line, and a system
whose version cannot be read, are treated as before. Sparkle reads the same floor
in the appcast, which keeps the newest earlier item of each lower minimum: with
the newest item alone, an older Mac would get no update at all.
Action: raise a floor in that file only; `test-minimum-system.cjs` names each
native declaration that must follow. Never rename the label or a system's name:
every version already installed reads them.

### project-app-window-scripts-run-on-the-declared-floors

`Object.hasOwn`, `Array.at`, `structuredClone` and a regular expression
lookbehind are absent from WebView2 87 or macOS 11's WebKit. The function
throws where it is called; the lookbehind refuses the whole file. Both
dashboards shipped that way until 2026-12-22, and no suite saw it, since every
browser test runs a current engine. macOS gives an app the system's WebKit, not
the newer one a Safari update brings. Action: use the older form;
`test-app-windows-engine-floor.cjs` parses every app window script, and
`tools/lib/quality/engine-floor.cjs` lists the first engines of each entry.

### project-shared-pages-read-host-capabilities

A shared page never compares a platform or driver name
(`tools/test/test-shared-ui-no-platform-branches.cjs` keeps the count at
zero). The host states what differs: a capability in the page's init payload
(`capabilities.diagnostic_collection`, `capabilities.gesture_registration`,
the action picker's `executableSyntax` and `commandIsPrimary`), a value
(`shortcut_menu_path`), catalogue data (`sub_switch.independent`), or a
document-level declaration read through `hostHasCapability(name)` in
`host_bridge.js` (`window.__ergopti_host_capabilities`, which the Linux host
injects with `document_bridge`). A page refuses an init payload that omits a
capability it needs instead of guessing it. Page harnesses that stub
`host_bridge.js` install the real probe with
`tools/test/support/host-capabilities.cjs`.

### project-locale-placeholder-parity-is-not-a-defect

Locale values may reorder placeholders. Validate placeholder sets and types, not
byte-identical order, unless the formatter itself requires order.

### project-one-menu-two-shared-descriptions

Shared menu metadata has one canonical description per action. Drivers own
rendering but must not fork labels or help text.

### project-the-tray-menu-is-defined-in-menu-toml

The tray menu is declared only in `common/menu/data/menu.toml`;
`npm run build:menu` compiles it into `menu_manifest.json`, which the three
drivers read. A driver supplies the DATA of a named `list` provider and the
handlers of declared commands, never a row of its own: the `dynamic` type,
which handed a row back to platform code, is refused by the compiler. Action:
add, remove or rename a row in `menu.toml`; read paths through
`tools/lib/paths.cjs` (`MENU_SOURCE_REL`) or `tools/lib/menu/menu-source.cjs`.
`test-menu-manifest.cjs` refuses a `[menu]` table in the feature manifest.

### project-feature-requirements-are-derived-from-generator-inputs

Each manifest feature's `requires = { macos, linux, windows }` is checked
against a derivation, never against prose. A source scan of macOS modules only
sees shortcuts and bindings: gestures, CapsWord, script chords and the metrics
ledger reach Karabiner through the injected remap facade (`_karabiner`),
`platform.remap.ke_variables` and `karabiner_kc.log`, so the `karabiner` use is
the generator's own `M.REQUIREMENT_STATE_FEATURES` (each `state.<field>` it
reads) plus `M.REQUIREMENT_FACADE_FEATURES`. Linux and Windows uses come from
the source signatures of `common/settings/data/features/requirements.toml`, with
comments stripped (a replaced `xdotool key` still named in a comment is no
use). Action: when the generator reads a new state field or a module starts
calling the facade or spawning a vocabulary program, map it to its features
(or give the plumbing reason), update the `requires` lists the gate names, and
run `npm run codegen:feature-requirements`; a driver-wide need (Hammerspoon,
AutoHotkey, LuaJIT, GTK) or an OS tool (PowerShell 5.1, osascript) is not a
vocabulary id.

### project-a-caller-owned-menu-is-still-the-renderers-to-fill

Owning a native menu object does not transfer content ownership. The shared
manifest remains authoritative for ordering and entries.

### project-action-catalogue-is-generated

No driver parses `common/shortcuts/data/actions/actions.toml`: run
`npm run codegen:action-catalogue` after editing it, and each driver loads its
platform-filtered `_generated/action_catalogue.*`. The macOS and Linux files
only call `packages/features/actions/src/common/engine/actions/catalogue.lua`, which filters the one shared
`catalogue_data.lua` (every entry lists the Lua drivers that keep it, heading
pruning already decided by the generator) and adds the driver's own extras;
`tools/test/test-action-catalogue-shared-projection.cjs` loads both in Lua and
compares them with the generator's per-driver model. Each driver suite compares
that catalogue with its runnable registry in both directions
(`(action-catalogue-parity)`). On Linux the runnable set is exactly the
executor's tables, so a new Linux action is a row in one of them, never an
`elseif` the parity test cannot see. Actions another module owns (script
control, the shortcuts manager's text actions) are injected at init through
`modules/shortcuts/action_handlers.lua`; the parity test builds the same table.

### project-action-confirm-is-a-dispatcher-gate

A catalogue action with `confirm = true` is asked for by each driver's single
dispatch choke point, never by the action: macOS `execute_single` (non-blocking
`modules/gestures/action_confirm.lua`), Windows `GestureInvokeAction` (deferred
MsgBox), Linux a question of the owned dialog host chained in front of the command of
`modules/gestures/system_actions.lua`. Linux therefore refuses to load a confirm
action that is not one of those commands. Action: declare `confirm` in the
catalogue and add the confirm-gate test case; do not add a second prompt inside
the handler. The question's own window takes the focus, so an action that
acts on the active window must not read it after the answer: macOS reads the
frontmost application before its alert (from NSWorkspace: the accessibility API
cannot read a hung or windowless application) and hands it to the action,
Windows gives the window it was asked from its focus back and, when it cannot,
refuses only an action that reads the active window
(`GESTURE_ACTIONS_ON_ACTIVE_WINDOW`), Linux reads it (`TARGETS`) before the
question. Windows
native calls of system actions go through
`platform/system/control.ahk`: the modules/infra/platform OS-call ratchet has
almost no headroom left.

### project-text-case-is-one-rule

Selection case conversion follows one rule, pinned by
`common/tests/corpus/text_case/vectors.json`, which the three suites replay.
macOS and Linux call `common/core/text/engine/unicode_case` over a generated Unicode table
(`npm run codegen:unicode-case` refuses any Node but the `.node-version` pin);
Windows calls `hotstrings/engine/text_case.ahk` over StrUpper/StrLower, so ß, the final
sigma and title digraphs are Lua-only vectors. Never case user text with Lua
`string.upper`/`string.lower` (bytes only) or AHK `Format("{:T}")` (a capital
after a digit, none after a hyphen).

### project-api-entry-names-are-computed

Maintainer rule (2026-09-30): the user never names a remote API entry. Every
tray names it `<provider>/<model>`, with the model and base URL its requests
use, adding the host and then the order when two entries share that name:
`packages/services/ai/src/common/engine/api/entry_names.lua` (macOS `api_panel`, Linux
`llm_backend_rows`) and its Windows port `_LLM_ApiEntryNames` in
`menu_api_entries.ahk`, all replaying
`packages/services/ai/tests/common/unit/api_entry_names_vectors.json`. The stored name field
(Windows `Name` and Linux `label`, which older builds still require, and the
optional macOS `label`) is written with the automatic name or left as stored,
and never read. Action: a new place that shows an entry names it through the
driver's naming function over the whole entry list, never from a stored field.

### project-a-toggle-is-opt-in-per-driver

A shared setting is not automatically supported by every driver. Add explicit
capability wiring and parity tests rather than inferring support from schema
presence.

### project-a-row-that-opens-a-submenu-is-never-clicked

No tray fires the action of a row that opens a submenu: AppKit never sends it,
appindicator binds `fn` only on leaves, and Win32 sends no command. A category
switch is therefore the manifest `toggle` row, the first row of its submenu,
and every driver that shows it registers its command. Both renderers report a
missing toggle command and a provider row carrying `action` plus a subtree as
errors; `test-menu-toggle-registered.cjs` pins the registrations.

### project-a-setting-with-values-is-one-choice-row

An enum feature shown in the tray is ONE manifest `choice` row (`path` = the
feature, `i18n` = the row label), not one row per value. `build-menu-manifest.js`
projects the feature's `enum_values` into the row's `choices` with label keys
`<i18n>.<value>` and refuses a path that is not an enum feature or a platform
the feature lacks. Both renderers draw it; the driver registers
`commands[<row id>]`, called with the chosen value, and a state getter under
the feature path. The macOS menubar icon (`ui.menubar_icon`) is the first one;
the update channel and frequency rows have the same shape.

### project-a-window-has-no-shortcut-row-of-its-own

Maintainer rule (2026-10-01, « on ne mélange pas les deux »): a menu never
offers its own row to set the shortcut of a window it opens. A shortcut is
assigned in the Gestures or the Shortcuts menu, to the catalogue action that
opens the window (`open_metrics_typing`, `open_metrics_apps`, ...). The
Metrics menu lost its two shortcut rows that way, and its two opening rows
form one group. Action: give a new window a catalogue action for every driver,
never a shortcut row or a dedicated shortcut setting;
`metrics-no-shortcut-rows` holds the Metrics menu.

### project-script-chords-are-active-by-default

An empty configuration alters no input: every `family = "feature"` manifest row
defaults to off (`tools/lib/features/feature-family-rule.cjs`). The one exception is the
script-management chords. The maintainer decided on 2026-09-30 that they are no
typing feature, since they pause, reload, quit and edit the driver. Such an
entry carries `active_by_default = true`, its `rule_exception` and a default
equal to its recommended value. The builder refuses any other shape, and
`test-defaults-single-source.cjs` pins the approved list. A config.toml that names "none" keeps a chord off, and a
missing key takes the preset. The wizard lists only entries whose preset
differs from their default, so the chords left its Shortcuts page. Action:
never extend the list without a maintainer decision. A clear that must give
the system's behavior writes the off value explicitly, because deleting the
key restores the preset: such an entry declares it as `cleared`, and the scope
builders (`config_defaults.scope_operations`, `ManifestScopeOperations`) write
it in every clear, the Shortcuts and global ones included. The submenu's switch
(`shortcuts.script_control.chords_enabled`) only narrows what the slots
enable, so it is a parameter that starts on, like the key-combinations switch.

### project-script-chords-are-one-model-on-three-drivers

Maintainer decision (2026-09-30, « On met tout en commun sur les 3 OS »): the
script chords are the same four `shortcuts.script_control.script_altgr_*`
entries on every driver (Enter pause, Backspace reload, Delete personal
shortcuts, Escape quit), with AltGr on Windows and Linux and the right Option
key on macOS. `common/shortcuts/data/actions/script_chords.json` names each slot's
key per driver and the actions a paused driver still runs; Linux and macOS
apply `packages/features/keyboard/src/common/engine/layers/script_chords.lua`, Windows `ScriptShortcutSlotRunsAction`,
and `test-script-chords-three-os.cjs` pins the three, the submenu
(`script_control_group`) and the defaults. A chord belongs to the driver only
while its slot runs an action: an unassigned slot or the switch off leaves it
native. The submenu's restore and clear are the Shortcuts scope narrowed to
the chords (`config_scope_transaction` `select`), at once and without a
question. The macOS keys `enabled`, `return_key`, `backspace` and `escape`
became `chords_enabled` and the slots in config schema v7. Action: change a
slot, a preset or the paused actions on the three drivers and in the JSON at
once, never on one driver.

### project-script-chords-are-a-sequence

Maintainer decision (2026-11-17): a script chord is AltGr (right Option on a
Mac) pressed, then the slot's key, with no other key pressed between. On
Ergopti+ AltGr types symbols, so a fast « (# » then Enter while AltGr was still
held paused the driver. Windows reads AutoHotkey's key history
(`ScriptAltGrPressedJustBefore`, A_PriorKey), Linux the hook's `prior_role` (the
modifier role of the key pressed before, modifiers included), macOS a Karabiner
sequence variable (`script_chord_rules.lua` `apply_sequence`). Paused on macOS
the chords keep the real Option key without a sequence rule: once Karabiner is
bundled with Ergoptia, pausing pauses Karabiner and the chord key moves to the
physical Alt (Option) position. Action: a new chord or chord path checks the
key pressed just before, and `test-script-chords-three-os.cjs` pins all three.

### project-tray-shortcut-hints-name-the-script-chord-slot

Maintainer request (2026-11-24): « Suspendre », « Recharger » and « Quitter »
name the chord bound to `script_pause_toggle`, `script_reload` and
`script_quit`: the first script-chord slot, in `script_chords.json` order,
whose live chord runs it, named as « Raccourcis de gestion du script » names
the slot; none while the chords' switch is off. One rule decides it,
`hint_slot` in `packages/features/keyboard/src/common/engine/layers/script_chords.lua`, mirrored by
`script_chord_hint.ahk`; both replay `script_chord_hint_vectors.json`. Windows
writes it after a tab (the accelerator column), macOS in a styled title
(`secondaryLabelColor`: no NSMenu key equivalent names the right Option key
or a sequence), Linux in the label through `menu.global.shortcut_hint` (the
appindicator tray exports no dbusmenu `shortcut`). The keyboard-slot, tap-key
and gesture bindings of the same actions are out of scope. Action: a new
binding kind shown there goes through `hint_slot` and its vectors, never a
per-driver rule.

### project-a-pause-survives-a-reload-and-nothing-else

A driver reloaded while paused starts paused; a quit, a crash or a restart of
the computer starts awake. The record is written when the reload commits,
withdrawn when it is refused, and removed before it is applied: one that
stays would pause every later start. A record that cannot be used is logged and
costs the pause, never the start. Owners: `reload/suspend_handoff.ahk`,
`reload/pause_handoff.lua` (macOS), `reload/restart_pause.lua` (Linux). A new
case goes in `tests/corpus/control/reload_pause_vectors.json`, which the three
replay.

- macOS reads the state when the reload is requested. A resume may itself
  reload (the app's Karabiner runtime starts once per Lua state), and that
  reload refuses the resume: read later, the next driver would stay paused.
- Linux pauses before it captures a key. Windows and macOS pause just after the
  boot, so they are awake for a moment.
- The script chords of pause time travel with the pause: a chord changed while
  paused answers only from the resume, also when the driver reloads in between
  (cases in `tests/corpus/control/paused_chord_vectors.json`). Unusable ones cost
  neither the pause nor the start: the configured chords answer. macOS must hold
  them before the boot reads the menu state and builds Karabiner's rules, which
  cannot be rebuilt while paused; Linux keeps them in their own file, because an
  older build refuses a pause record it does not know.

### project-restore-and-clear-read-two-shared-keys

Every row that puts a section back to Ergopti's preset reads
`common.restore_recommended`, and every row that removes a section's settings
so the OS behaves as without Ergopti reads `common.clear_to_system`, whatever
the menu. A new reset or clear row takes one of the two keys, never a per-menu
label; `test-menu-reset-terminology.cjs` holds the manifest rows, the rows
drivers build by hand and the retired keys. Neither asks: each owner backs up
first, and the maintainer retired the restore question, then the clear one
(2026-09-30, per menu and global). The macOS scoped owners and global scope
refuse a `confirm` port; `test-restore-recommended-no-confirm.cjs` rejects a
question in a function given a scope mode or naming either label.

### project-a-clear-can-keep-the-switch

A scope's `clear_exclude` lists the paths its clear leaves as they are, as
`restore_exclude` does for a restore: the planners
(`config_defaults.scope_operations`, `ManifestScopeOperations`) emit no row for
them, in that scope and in the global one that includes it, so each owner keeps
the stored value. The Tap-Holds scope keeps its switch
(`category_enabled.tap_holds` on Windows, `tap_holds.enabled` on macOS and
Linux): the maintainer's rule of 2026-10-01 is that « Tout effacer » empties
every key's tap and hold and the user adds keys from there, and a switch
turned off with them made the next key do nothing. The Gestures scope keeps
`gestures.enabled` for the same reason; its macOS owner then reads the live
switch (no row names it) and leaves the session demotion of that switch, which
only a scope publishing the switch ends. Action: a menu whose clear must keep
its switch declares it there, never in an owner; the
`tap-hold-clear-keeps-switch` and `gestures-clear-keeps-switch` tests hold the
plan and each driver's owner. The Shortcuts, Hotstrings and layout clears
still turn their switches off: ask the maintainer before changing them.

### project-a-settings-menu-opens-with-switch-restore-clear

Every manifest menu that shows a scope row opens with its `toggle` (when it
has one), `scope_restore`, `scope_clear`, then `---`, and shows no scope row
after that separator (the maintainer's rule of 2026-09-30); Configuration
opens with the global pair. The ids are the same in every menu, so each
driver registers `scope_restore`/`scope_clear` on that menu's scope owner.
`test-menu-first-group.cjs` checks each platform's projection; its declared
exceptions are restore-only menus (AI, Metrics: the maintainer said clearing
them means nothing, while the global clear still composes their owners).
Action: add a scope row to the first group of the manifest menu, never below
it and never natively. Every other row belongs in the manifest too (the
maintainer's rule): `test-native-menu-rows.cjs` ratchets the rows drivers still
build themselves against `native-menu-rows-baseline.json`, which lists each
site as file:line; lower it with `--update-baseline` as rows move.

### project-pause-layout-ids-are-per-driver

`layout.on_pause` and `layout.on_resume` hold a layout id in each driver's own
vocabulary: a macOS KeyboardLayout Name, a Linux GNOME source
(`xkb:fr+ergopti`) or X11 group (`fr(ergopti)`), a Windows KLID (`0000040C`,
never the per-session HKL). A config copied between OS therefore names a
layout the other driver does not list; the switch then logs a refusal and the
picker shows the raw id. `""` is « no change ». Which event selects which
target (a quit uses the pause one, only an exact `true` enables) is
`packages/layout/layouts/src/common/engine/layout/pause_switch_policy.lua` and its AHK twin, both pinned by
`common/tests/corpus/layouts/pause_switch_vectors.json`; change the corpus
first. A reload, a signal or a logoff is not a quit and never switches. A start
applies `startup_event(paused)` once on every driver, unless a pause transition
already switched since init (Linux `pause_layout_switch.on_start`, Windows
`PauseLayoutSwitch_ApplyStartup`, macOS the startup timer in `ui/menu/init.lua`).

### project-quit-refusals-are-one-shared-decision

The tray's Quit follows `common/core/lifecycle/engine/shutdown/quit_admission.lua` on macOS and Linux
(maintainer, 2026-10-26: the user wants out, so Quit wins). Five facts feed
`decide()`: owner available, an exit owns the process, a reload is in flight, a
global writer is active, a hotstring publication is pending. A missing owner or
an exit already under way is refused with the one `notify.quit_refused` notice;
a running writer or publication is waited for (`await` polls up to the
user-quit deadline, then refuses); a reload in flight is abandoned (macOS: the
coordinator upgrades the reload to the exit and the click gate never holds the
Quit row; Linux: `daemon_restart.cancel` replaces the systemd restart with a
stop job or drops a marker the relay checks). The contract test
`common/tests/lua/core_lifecycle/quit_admission_contract.lua` is replayed by both drivers; a new
cause is a new fact there, never a driver-local `if`. Linux reads "a writer is
active" from `infra/scope_registry.lua`, where every scope module registers a
probe over the owner it keeps. Windows ports the decision in
`core/lifecycle/engine/shutdown/quit_admission.ahk` and adds one refusal: an OnExit gate can still veto the
admitted exit, which returns from `ExitApp`, so a veto with no retry owner gets the
same notice.

### project-an-accepted-windows-exit-ends-its-own-process

The last `OnExit` callback, `Driver_EndProcess`, removes the tray icon and calls
TerminateProcess. AutoHotkey would otherwise free every script object, then destroy
its main window; a release that waits for another program kept the process for good
after its last log line, and the next driver asked the user whether to wait
(hosted Windows, 2026-12-30). A new exit callback is therefore registered before it.
Hammerspoon and the Linux daemon (`os.exit`) have no successor that waits for a window.

### project-a-row-a-platform-lacks-is-hidden-or-greyed

A manifest row restricted by `platforms` declares how the other platforms lack
it (the maintainer's two cases, 2026-09-30): `unavailable = "hide"` when it is
not applicable there (never drawn, no `reason_key`), `unavailable = "grey"`
when it is not yet ported there (drawn disabled as its label plus the head of
its translated reason, the text before the first colon, so the tray stays
narrow). An undeclared restriction stays hidden, its reason read by the health
check only. A `command` row its `disabled_when` grays where it is drawn says
why the same way through `disabled_reason_key` (the Uninstall row of a local
version run from source), drawn by the same stand-in with nothing to run;
`reason_key` cannot carry that reason, since a restricted row keeps it for the
platforms it leaves out. Provider rows take `disabled_reason_key` too. The
generator, both renderers and `test-menu-unavailable-rows.cjs` hold the rule; a
grayed reason's head must stay short in all 21 locales.
Action: classify a restriction you add or touch, never with a long reason head.

### project-section-headers-are-one-format

Maintainer rule (2026-11-03): every disabled section header of every tray is a
`section_header` row framed by the one format of
`common/menu/data/section_header.json` (« — Section truc — »), which
`codegen-menu-section-header.cjs` projects into `menu.engine._generated.section_header_data`
(read by `menu.labels.decorate_section`, so macOS and Linux `i18n.section`) and
the constants `MenuSectionTitle` reads on Windows. A locale value holds the
title only, in sentence case as its language writes it, never capitals or
dashes; a provider that draws a heading of its own calls the kernel. A header
is never followed by a separator, another header or the end of its menu, except
in a fragment a driver splices into its rows. Action: restyle headers in the
JSON alone; `test-section-decoration-parity.cjs` and the built-menu tests
(`test.menu_section_headers`, `test_manifest_menu_section_headers.ahk`) hold
the rule.

### project-a-category-off-greys-its-submenu

Maintainer rule (2026-11-02): the row of a top-level category in the main menu
is never grayed for being off, and inside an off category only the row that
turns it on stays clickable. The enable row (a `toggle`, or the `agent_mode`
choice with `submenu_off_value`) declares `submenu_off_reason_key`; both
renderers gray every other row at the end of their build, with that reason, so
provider rows and native groups follow without a driver knowing. A row declaring
`readable_when_off` stays live: it must only read data (Metrics' two windows, so
the user can consult the past), and its window must open with the category off.
The layout has an enable row on Windows only, since macOS and Linux have no off
state for it. Action: a new top-level category declares its enable row, a new
reader is a maintainer decision; `test-menu-category-off-rule.cjs` and the
built-menu test of each driver hold the rule. A pause grays no parent on any
driver (EDD-1): the rows that wait for the resume are grayed inside their submenu.

### project-a-missing-capability-greys-its-feature

Maintainer rule (2026-12-20): every feature that needs an engine the OS can
lack is grayed while it is missing, with nobody listing its rows. A feature
declares the capability once, `requires = [name]` on its enable `toggle`;
`[menu.capabilities.<name>]` gives its `reason_key` and the drivers that probe
it. Each probing driver registers one probe at boot, under the owner of the
engine (`common/menu/engine/capabilities.lua`,
`MenuCapability_Register` in `windows/menu/engine/manifest_menu.ahk`): the same owner may register again,
since tests run a boot or `main()` several times in one Lua state, another is
refused. It is read at every build; while it answers false both renderers gray the whole
submenu with « label — head of the reason », the switch unchecked, instead of
the category-off rule, and keep live only the command rows declaring `fixes`
for it. nil or no probe leaves the menu live. `remap_runtime` covers Tap-Holds
and the key combinations: macOS answers from the owned runtime's red blocks
(`tap_holds_status.remap_runtime_available`), Linux from the grabbed capture
(`tap_hold/ui/remap_capability.lua`, polled by the idle loop to rebuild the
tray), Windows not at all (its hooks are in-process). Action: a menu module
that drives an engine builds menus that require its capability, or joins the
justified `EXEMPT` of `test-menu-capability-gating.cjs`, which fails otherwise.

### project-a-local-version-greys-its-update-rows

Maintainer decision (2026-10-01): a feature a build cannot use is drawn
grayed with its reason, never left out, « or we will keep wondering whether
the feature exists ». A local version run from source has no installation to
update: on the three drivers its About submenu draws the check row and the
frequency row grayed with `menu.about.source_run_reason`, with no action and
no submenu, and no driver starts an automatic check for it (Windows and macOS
never did; the Linux updater `init` now returns before
`start_background_checks`). The frequency row still names the stored preset
(macOS `AutoCheck.stored_interval_code`, since a local version has no check
owner). Action: a new row an installed build needs follows the same shape;
`update-rows-greyed-on-local-2026-10-01` holds the three trays.

### project-an-inert-choice-stays-ticked-and-greyed

Maintainer rule (2026-10-20, number-row ordering and edge keys): a stored
choice that the current layout makes meaningless is never rewritten. The menu
keeps its tick, grays it with the reason and suffixes the label with
`menu.layout.number_row_not_applied` (« — non appliqué »); the choice applies
again with no user action on a layout where it can, and each switch between
applied and inert is logged once (`packages/layout/layouts/src/windows/ui/menu/layout.ahk`, pinned by
`test_number_row_symbols.ahk`). Action: a layout-dependent setting you add
follows the same shape instead of resetting or hiding the user's choice.

### project-a-composite-scope-composes-revertible-owners

The global restore/clear never writes category keys itself. On the Lua
drivers `config_scope_composition` runs each category's own scope owner in
the manifest's `[scopes.global]` order and reverts the committed ones, newest
first, when a later one refuses; a category with no registered owner is
skipped and reported. An owner joins by exposing apply/revert/release/pending/
retry_restore: build it on `config_scope_transaction` (its `revert()` puts
the runtime snapshot back, then each published file while it still holds our
bytes) and wrap it with `config_scope_participant.synchronous`, then register
it in `linux/settings/engine/scope/global_scope.lua` or the macOS `apply_global_scope` owners.
A macOS `scoped_preferences` owner with its own `transaction_factory` must
return `revert` and `release` too, holding any fence its runtime restore needs
(the Hotstrings override fence), or the composition raises on rollback.
A scope whose manifest declares a `preset` owns that file through the
transaction's `presets` port; rows under its prefixes never reach config.toml.

### project-tray-root-is-the-manifest-top-level

Each of the three drivers builds its tray root with one loop over the manifest
`top_level` and an id → builder table: macOS `Builder.generate`, Windows
`_MI_TopLevelBuilders`/`_MI_StageTopLevel`, Linux `M.build`. To reorder the root,
edit `manifest.toml`, not a driver. `test-menu-top-level-parity.cjs` pins the
approved order and checks both directions of each table. The macOS and AHK drift
gates also render a shuffled top level. No tray grays a top-level row under a
pause any more (EDD-1, Windows since 2026-11-15). `boot_deferred` (named
`greyed_when_paused` until 2026-11-15) is read by the Windows boot shell alone,
which leaves the marked feature rows out of its first, global-only root; a new
feature row still needs the mark there.

### project-tap-hold-key-catalogue

`[tap_hold.catalog] keys` in `packages/features/tap-hold/catalog/common/defaults.toml` owns which keys
each Tap-Hold tray lists, in which order, under which hand and with which
label key. Each driver column (`ahk`, `hs`, `linux`) must equal the keys its
engine can remap — the Windows `platform/remap/*.ahk` hotkeys, macOS
`tap_hold_keys.json` in the same order, Linux `KEY_CODES` — which
`test-tap-hold-key-catalog-single-source.cjs` pins and the Linux manager
refuses at load. Keep it one multi-line inline-table array under a
single-bracket header: the Windows narrow tap-hold parser recognizes only
`[x]` headers, so the lines after a `[[x]]` header would land in the previous
`[tap_hold.keys.*]` section. The first-run wizard's Tap-Holds page lists each
engine's recommended keys from this table; their answers
(`tap_holds.keys.<id>`, marked `tap_hold_key`) are no configuration paths, and
each host hands the checked keys to its own tap-hold writer, never to
config.toml. On a re-run each host reads the keys the folder's tap-hold owner
already configures (the preset reads as `true`, any other setting as the
item's `customised_value`); the page locks those rows and the writers refuse
to import over a customized key, backing up the file they replace. Action:
add a key to the catalogue and to its engine in the same change, and keep
every manifest path out of `tap_holds.keys`.

### project-the-nav-layer-comes-with-its-key

An absent or empty layers.toml binds no key on every driver, and no loader
falls back to `packages/layout/layouts/src/common/data/layers.recommended.toml` (the W1 neutral
install). Importing Ergopti's recommended key whose hold enters that layer
(Windows/Linux `hold_layer = "nav"`, macOS hold `layer`) must therefore bring
the layer along, or the key enters an empty layer: the first-run wizard's
Tap-Holds import and the Tap-Holds « Restore recommended values » (so the
global restore too) create layers.toml with the preset's exact bytes, only
while it is absent (`packages/layout/layouts/src/common/engine/layers/preset.lua`; Windows
`TapHoldLayerImportImage`, in the same transition cohort). An existing file,
even empty or unreadable, is the user's and is never replaced; a refused
import or restore removes only the file it created. Windows threads the
folder as the `layers_config_dir` option, set only by the tray's own command
factories, so tests that inject options never write the real folder. The
hold picker is such a flow too (2026-10-01): picking the layer as a hold
wrote the hold alone, and on Windows a layer that binds no key only lights
CapsLock while held, so the key typed capitals and « stayed on Shift ».
The pick now creates the absent file first and removes it again when the
hold is not saved: Windows `TapHoldSetHold` (the tray hands `_ConfigDir`),
Linux `tap_hold_writer.set_hold` (the daemon binds `layers` at `init`; a
writer bound to none touches no file), macOS `NavLayer.commit_hold` for keys
and combinations (it lives in nav_layer.lua because the remap facade's main
chunk is at Lua's limit of 200 locals). Action: a new flow that imports a
layer-holding key calls the same owner; never make a loader substitute the
preset for an absent file.

### project-a-typing-key-is-decided-by-the-order-of-the-releases

A tap-hold key takes its hold at key-down, so a chord or a click under it
never waits. For a key struck in the flow of text that rule types the next
letter under the hold: with Shift on the hold of Space, « word, Space, a »
gave « wordA » (Windows, then the space; Linux, no space at all, the other
key canceling the tap). The keys of `[tap_hold.rollover]` in
`packages/features/tap-hold/catalog/common/defaults.toml` (Escape, Tab, Enter, Space, Backspace,
Delete) that keep their own key on a tap and have a hold therefore stay
undecided: a tap when the key comes up first or a second key is struck
before either came up, the hold when the key struck under it comes up first
or the threshold passes. The keys struck meanwhile wait and are replayed in
order, after the tap or under the hold. Such a tap has no minimum duration
and is not canceled by the keys around it, only by a click or the wheel. A
key whose tap is an action, and every modifier key, keeps the immediate
hold. Linux: `tap_hold_engine.lua` (`roll`, `resolve_roll`), which buffers
events; Windows: `tap_hold_roll.ahk`. macOS is not covered: Karabiner
decides a dual-role key at the next key's press (`to` + `to_if_alone`) and
has no rule on the order of the releases. Action: a new typing key joins the
shared list, and on Windows the block of `tap_hold_roll_keys.ahk`;
`tap-hold-roll-is-a-tap-2026-10-01` holds both engines.

### project-a-tap-dance-is-decided-by-one-machine

`packages/features/tap-hold/src/common/engine/tap_dance.lua` decides a key that counts its taps;
`TapDanceMachine` (`packages/features/tap-hold/src/windows/engine/tap_dance.ahk`) ports it and both
replay `packages/features/tap-hold/tests/common/unit/tap_dance/vectors.json`. Five traps of the hosts
around it, each a bug found once:

- An action the dance counted before a key must leave before that key. The Linux
  hook ran it after the rows, so a copy found the selection already replaced;
  the engine now puts it in the rows (`{ tap, binding }`) at its place.
- A hold equal to the key's ordinary one after a tap is no gesture: without
  `hold_after_taps_1` the last count of Left Shift fires at its key-down, and a
  capital typed right after a copy would cut.
- On Windows an exact hotkey beats a wildcard: the roll block's `SC039::` took
  the second Space of a dance as another key. A typing key needs an exact
  hotkey of its own in `keyboard/adapters/tap_dance_keys.ahk`.
- A press under way belongs to its dance until its key-up, whatever the
  configuration says meanwhile, or the modifier it holds stays down.
- A key combination takes its second key before the dance sees it. Both hosts
  tell the dance (`combination_interrupt`, `_KeyCombinationTakeFirstKey`), or the
  first key's tap follows the pair's action.

macOS runs no machine: Karabiner's rules decide
(`project-karabiner-tap-dance-is-ordered-rules`), and its generator test plays the
same corpus against the Lua machine.

Action: a new rule goes into the corpus first, then both machines and the rules.

### project-key-combinations-have-their-own-gate

The modifier combinations are the Shortcuts group `key_combinations_group`
with a switch of their own, the only one they follow on every OS. macOS
persists it as `[mod_combos] enabled` in the shared `tap_hold.toml`, read only by
`Generator.key_combinations_enabled`; Windows as `KeyCombinations`, read by
the pair hotkeys themselves (`KeyCombinationsAreOn`), which no master gate
rewrites. Absent is on on both, because the sparse writer drops a value equal
to the default and an absent key must keep the pairs. With
Tap-Holds off, the generator gives each key 1 of a hold slot a passthrough
rule that only tracks its held variable, since the hold slots read it. The
Windows wizard's Shortcuts answer writes the switch through its page's
`sub_switch`, which names the feature sections it governs (the pair tap
slots), and only where the answer changes what is in force: off when it turns
Shortcuts from Yes to No, on when it newly imports a pair. Action: never mark
combo rules as Tap-Holds feature rules again, and never make that default off.

### project-key-combinations-are-ordered-pairs

A key combination is an ordered pair of keys of `[tap_hold.catalog]`, the key
held first then the key struck under it, on macOS (Karabiner, `mod_combos`)
on Windows (`keyboard/engine/keys/combinations.ahk`, since 2026-10-02) and on Linux
(`modules/shortcuts/key_combinations.lua`, sharing the Windows config sections).
Windows keys a pair `first_then_second` and stores its two slots in
`config.toml`: `[shortcuts.key_combination_taps]` (a catalogue action) and
`[shortcuts.key_combination_holds]` (a hold-picker value). Only the pairs that
ship a recommendation are manifest features; every other pair is an owned key
of those sections (`TomlConfigForeignOwner`). The chord slot is
`[mod_combos.config.<pair>] combo` on all three: a key some chord begins waits
for the second key, so on Windows its hotkey swallows the press and sends it
again when no chord comes (`keyboard/engine/keys/combinations.ahk` section 6). AltGr is no
chord member on Windows, nor LCtrl where AltGr adds a fake one: suppressing
either kills AltGr. Only a key with a chord assigned ever waits. The group's two lists, one
per hand of the first key, and the separator between them are declared in the
manifest for both drivers; a provider returns the pairs only. Each pair also
reads `key_combination_pair_menu`: the shared declaration owns its clear row,
separator and slot list. Native providers supply their supported picker slots;
`key_combination_pair_assigned` disables Clear on an unassigned pair. macOS
attaches the already-rendered child as `submenu`, preserving its command and
disabled state without a second translation/render pass. Action: a new
slot or row of this group goes in the manifest first, and a Windows pair id
never uses a double underscore, which is the separator of a binding id.

The group also declares its bulk commands in this shared menu. Its
`key_combinations` scope owns pair assignments and combination action parameters;
its clear keeps the group switch. Windows inventories valid pair identities
from fresh disk inside the admitted configuration lifecycle, preserving unknown
slots and other shortcuts. macOS uses the same remap transaction as Shortcuts,
restricted to its combination section. Presets still come from the shared
manifest, never from a menu-local copy of the three historical recommendations.

### project-two-keys-for-one-row-is-two-menus

Two manifest keys that describe one visible row create two sources of truth.
Normalize aliases before rendering or remove the duplicate schema key.

### project-an-enumeration-is-not-a-feature

Discovering or listing a value is not proof that selecting, persisting, and
applying it works. Test the complete user transaction.

### project-debug-menu-sync

The debug submenu order lives in
`common/menu/_generated/menu_manifest.json`; both desktop drivers consume it.

Native debug consoles use each driver's `ui/console_window` owner for menu and
gesture actions. Minimum geometry lives in `native_windows.console` in the
shared UI manifest. Windows targets `A_ScriptHwnd`, never the foreground
application. macOS places the console after its native window is created.
Linux has no native console; these actions remain excluded by platform instead
of opening or resizing an unrelated terminal.

### project-menu-manifest-macos-hotstrings-layout-gap

macOS does not yet consume every hotstrings/layout manifest key that Windows
does. Treat the asymmetry as known scope, not proof that all menu parity exists.

### project-layer-key-under-another-holder

A tap-hold key whose own hold is the layer another key already holds follows
one rule on every driver: the layer's mapping when the layer maps the key,
otherwise the plain key (typed at once, auto-repeated), with one exception:
the layer swallows the left-thumb key tapping Backspace (Windows LAlt, macOS
left Command), which passed through puts a modifier under every layer chord
(Alt+Up moves the line in VS Code, Cmd+Left jumps to the line start). Windows
is the reference: `not LayerEnabled` on every tap-hold variant plus the
nav_layer.ahk LAlt swallower. macOS follows it with a `variable_unless
layer_active` condition on the key's Karabiner rule (layer_keys.json runs
first) and a `SWALLOWED_ON_LAYER` manipulator; Linux in its tap-hold engine.
Pins: `test_layer_key_under_another_holder.ahk`, `test_generator_layers.lua`,
`test_tap_hold_engine.lua`. Action: a new layer hold path on any driver must
stand down while the layer is on, or a second holder's release turns the layer
off under the first; change the swallow list on every driver at once.

### project-ui-dynamic-buttons

Windows dialogs use `Gui_HarmoniseButtonWidths`; macOS web UIs size through CSS
padding. Do not hardcode per-label widths.

### project-tooltip-shared-style

Tooltip style constants are shared. Per-driver alpha differences are
intentional because native compositors blend differently.

### project-tooltip-caret-sources

The tooltip locates the caret, never the focused element: an Electron or
Chromium editor's element is the whole editor. Windows' UIA worker asks MSAA
`OBJID_CARET` (a Chromium window's client object first, which switches its
accessibility on; a caret flagged invisible is refused), TextPattern2's caret
range, then TextPattern's selection, and tags the answer with its source; the
element rectangle is the tagged last resort. macOS sets `AXManualAccessibility`
once per application (VoiceOver's `AXEnhancedUserInterface` only on a Chromium
browser that refuses it: it slows window-manager animations). Linux reads the
caret on AT-SPI `object:text-caret-moved` in the resident focus worker, X11
only: Wayland toolkits answer window-relative "screen" extents. A collapsed
range without bounds uses its neighbors (`common/core/ui/data/tooltip/caret.js`,
replayed by every driver); the source that answered is asked first for
`[tooltip] caret_layer_memory_ms`. Keep cross-process caret reads out of the
Windows driver thread (they block the keyboard hook on a busy target): add a
source to the worker, not to `_TooltipResolvePosition`.

### project-tooltip-caret-follow

A visible tooltip follows the caret from the system's own events, at most once
per `[tooltip] caret_follow_min_interval_ms`, and never from a key callback.
Windows: the UIA worker owns the `SetWinEventHook` calls (out of context, scoped
to the process that holds the focus) and pushes the rectangle over WM_COPYDATA
(`UIASW_FollowCaret`, versioned; the driver posts its subscription and never
waits). A position written by a live feed has no age (`_TooltipPositionLifetime`):
the 200 ms idle gate and the 600 ms cache bound only applications that announce
no caret. macOS: `ax_caret_observer.lua` watches AXSelectedTextChanged on the
focused field, one observer at a time. Linux: the event loop asks
`watch.take_caret_move()` after its keys, X11 only. Move the existing windows;
never redraw, restart an expiry or announce from a follow.

### project-caret-out-of-process-limits

What another process can read of the caret, from vendor documentation
(2026-12-22). TSF (`ITfContextView::GetTextExt`) is reached by text services,
which are COM in-process servers, so a separate driver has no route to it. IMM
documents no cross-process use of an input context. IBus hands
`set_cursor_location` to its engine and panel, and Fcitx 5 accepts
`SetCursorRect` only from the client that owns the context and declares neither a
getter nor a signal for it. Wayland's text-input and input-method protocols carry
surface-local rectangles, and one input method per seat. Java Access Bridge does
answer (`getCaretLocation`), but only once the user has run
`jabswitch -enable`; no driver uses it, so a Swing editor keeps the element or
window fallback. During an IME composition the tooltip therefore relies on the
caret the application itself exposes. Do not add an IME or IBus reader without a
new documented route.

### project-llm-tooltip-chords-are-exact

Maintainer rule (2026-09-30), every OS: while predictions are shown, the exact
navigation chord (`nav_modifiers` + an arrow: ↑/← the previous slot, ↓/→ the
next, as `menu.llm.nav_label` says), Shift+Tab (the left Shift back, the right
one forward, whatever `nav_modifiers`) moves the active slot and the exact
validation chord (`val_modifiers` + digit N) inserts slot N, and the
application receives none of them. Any other modifier set, an arrow over a single
prediction (macOS, the reference, passes it and dismisses) and a digit beyond
the shown slots reach the application. macOS has two consumers, the tooltip's
per-render keyDown watcher and the keymap fallback `handle_llm_keys`, and tap
restarts decide which runs first; the fallback must match the watcher (Up is
the previous slot) and run before the keymap's idle word wipe, which resets the
predictions. Windows cycles and consumes the arrows in AHK, never natively
(`project-llm-nav-cycle-is-ahk-owned`). The validation digit is the
digit-row key on every driver: macOS keycodes, Linux `EvdevCodes.DIGIT_ROW_SLOT`
(the typed character made Shift+2 an `@` that never matched) and Windows
`_LLM_Menu_NavDigitRowKey`. A tap-hold whose tap is Tab is the user's Tab
(`project-llm-tap-hold-tab-is-the-users-tab`), and so is its Tab under one
Shift. The footer strings of `common/core/ui/data/tooltip/constants.toml`
(`hint_nav_left` "⇧G + Tab", `hint_arrow_left` "↑/←") are the advertised
contract: Windows and Linux cycled on ↑/↓ only, so ←/→ and Shift+Tab reached
the application behind a tooltip that named them, and the Windows footer hid
the bare arrows. `test-llm-nav-chord-contract.cjs` parses those strings and
every driver's tables; the Linux keyboard hook names the Shift side
(`held_shift_side`) because its modifier set does not. Action: change the rule
on all three drivers with the `llm-tooltip-chords-consumed`,
`llm-nav-left-right-windows` and `llm-accept-inserts` tests.

### project-native-menu-row-census

Menu rows belong in the shared manifest; rows still built in driver code are
counted by `npm run test:native-menu-rows` against a non-increasing baseline.
The scanner ignores dynamically supplied rows, so regenerate the baseline with
its owning generator and never lower it by hand; counts quoted in notes drift
with scanner variants. Reload, Quit and the top-level captions come from
canonical native-platform variants. On Windows a `dynamic` handler returns its
row data and `MenuRenderer_Build` draws it at the entry (a non-Array answer
refuses the build); only `action` handlers still draw into the menu they get.
A Windows submenu whose callbacks repaint it without a rebuild is a renderer
template child: reserve it with `MenuRenderer_TemplateChild(OwnedMenus)` before
building the commands that need its handle, fill it once with
`MenuRenderer_FillTemplateChild`, and repaint only through
`MenuRenderer_RepaintTemplateChild`, which refuses before the commit once the
child is released or no longer attached to the given parent.

### project-github-release-api-rate-limit

Update checks, the changelog window and the healthcheck share the
unauthenticated GitHub API limit (60 requests per hour per IP), so frequent
restarts exhaust it. macOS and Windows keep the release list and its ETag across
restarts and send `If-None-Match`; every driver names an exhausted limit (403 or
429 with `X-RateLimit-Remaining: 0`) with its UTC reset through one shared
sentence (`packages/services/updater/src/common/engine/rate_limit.lua`). When the API gives no list,
the macOS checks read the public releases Atom feed
(`release_sources.feed_release_list`): Sparkle installs from the appcast, so
tags suffice. A Versions-window install from a feed-only list takes only the
channel's newest release: macOS hands it to Sparkle, Windows and Linux install
it once the downloaded asset's size and SHA-256 match a detached signature of
the pinned key, required whatever the enforcement
([update-signing](../tooling/update-signing.md)); older rows, and every row
while no key is provisioned, refuse with a warning. The Windows and Linux
update checks still only announce a feed release. Action: never install a
release whose digest came neither from the API nor from a verified signature.

### project-loopback-probes-use-the-ipv4-literal

Every local AI endpoint the drivers probe is an IPv4 literal: Ollama and MLX
(`127.0.0.1`) and the local servers of `packages/services/ai/catalog/common/local_servers.json`
(oMLX, LM Studio, llama.cpp / LocalAI, Jan), which all bind `127.0.0.1` by
default. The name `localhost` may resolve to `::1` first, where they do not
listen, follow the system proxy, or answer slowly on Windows; with it the macOS
sweep of #99 found no running oMLX. A configured entry may still say
`localhost`: endpoint affinity compares scheme, port and path, never the host
(`packages/services/ai/src/common/engine/local_servers/auth.lua`). Action: a new local backend default
uses `127.0.0.1`, and a sweep logs each server's answer, not only the total.

### project-route-plan-is-for-environment-only-clients

The per-origin route plan (`common/core/network/engine/route_plan.lua`, Go and shell
twins, `route_plan_vectors.json`) exists for clients that honor only one
environment relay for a whole download: the Ollama daemon and uv. Their
origins, redirect targets included, are listed in
`common/core/network/data/route_origins.json`. Each origin is looked up natively.
The result is exported as `HTTPS_PROXY` plus `NO_PROXY` for the origins sent
direct; two relays are refused. Ergoptia's own managed HTTP clients (Linux
`infra/managed_http.lua`, Windows WinHTTP worker, macOS native workers)
re-resolve the route at every redirect hop, so a precomputed plan would only
weaken them. On Windows the managed Ollama daemon
(`ai/engine/ollama/ollama-runtime-launch.ps1`) gets no relay variable, and Go's
net/http there reads only the environment: a PAC-only network cannot pull a
model until that launcher applies the plan. Action: add a new
environment-driven client to `route_origins.json` and plan it; never put a
managed HTTP download on a plan.

### project-proxy-override-wins-before-the-pac-lookup

The user's proxy override (`common/core/network/data/proxy_override.json` for
the storage key and default, `common/core/network/engine/proxy_override.lua` for the
value grammar) is empty (automatic), `direct`, or one relay `route_plan.lua`
accepts. `proxy_policy.route` applies it right after loopback, so it wins over
an exported relay and the PAC/WPAD lookup never runs. Linux hands it to every
route through `infra/proxy_policy.lua` (managed HTTP gets the existing
`selected`/`direct` curl selections, the Ollama daemon its `HTTPS_PROXY` or
`NO_PROXY=*`). macOS exports `ERGOPTI_PROXY_OVERRIDE` at the head of every
`network_env.lua` prelude and `network-retry.sh` turns it into the explicit
route before capturing the inherited one; the signed Swift workers resolve
natively and never read it, so an override selects the environment-driven
client instead (opaque prelude, no `install_huggingface_transport`). macOS
`hs.http` requests (update checks) still follow the system settings. Windows
keeps the key in `config.toml`, holds the choice in the driver's memory and sets
`ERGOPTI_PROXY_OVERRIDE` only on the private environment of a network worker
(`ProxyOverride_SpawnWorker`, `core/network/adapters/proxy_override.ahk`), where
`Resolve-ErgoptiNativeNetworkRoutes` applies it. It never enters the driver's own
environment: `run_command`, `Run` and opened programs would inherit it. WinHTTP and
HttpWebRequest reach a plain http relay only, so an https relay, a socks5 relay or
credentials in the address go through the loopback hop of that file (C# in the
worker's own process, answering that process only); the owned daemon gets the real
relay in `HTTPS_PROXY`. Action: a new download client on macOS must take its
prelude from `network_env.lua`, a new native worker must read the override before
claiming it honors it, and a new Windows client must route through
`Resolve-ErgoptiNativeNetworkRoutes` or `SystemProxy_*`, start through
`ProxyOverride_SpawnWorker`, and join `test-windows-proxy-override-e2e.cjs`.

### project-metrics-package-mount

The shared metrics engine, its SQL and data, and the five `metrics_*.js`
dashboard helpers live in `packages/services/metrics` (`@ergopti/metrics`);
`common/metrics/engine/`, `common/metrics/data/` and those scripts in
`common/ui/` are generated mounts of it (manifest/paths.json `mounts`), so
the Lua keeps its `metrics.engine.*` names and every driver reads the same
paths. Its common code makes no OS call: a driver hands its file reader, path
resolver and time zone (`core.timing.host_zone`) in, and
`test-metrics-shared-purity` refuses a new one. Action: edit the package,
never the mount (`npm run gen` rewrites it); a codegen writing a metrics file
writes into the package's `_generated/`.

### project-metrics-day-and-correction-semantics

Metrics raw days use the local calendar day and "yesterday" is derived at noon
so DST cannot skip a day. The `[BS]` correction marker counts as a correction
but not as a typed character, ngram source labels other than hotstring, llm and
none fall into "other", and the dashboard's NONE app selection excludes all
input on every driver.

### project-metrics-passive-partition

A span of time is either an application's foreground time or passive time
(`locked_ms`, `sleep_ms`), never both: each driver closes or holds the open
interval at a lock or a sleep, so a dashboard divides by `app_time_ms` as it is
and never subtracts the passive time. macOS closes it in `caffeinate_cb`; Linux
at the sampler's own lock edge (`bind_lock_observer`), its clock already leaving
out a suspend; Windows in `KL_Hook_SetPassive`, because `A_TickCount` counts
sleep and `LockApp.exe` takes the focus. Days recorded by Linux and Windows
before 2026-12-23 still hold the locked time. Action: a new passive kind must
hold the foreground interval on the driver that records it.

### project-metrics-purge-tombstone

A dashboard Purge is one `events_system` row (`action = 'metrics_purge'`) the
owning writer appends to its ledger; `common/metrics/data/db/purge_schema.sql` (run
after `schema.sql` and `media_schema.sql` on every open, and before each
Windows incremental tail) deletes older raw and derived rows and ignores any
older raw row inserted later, so every replay order converges. Every row now
stores `ts` in UTC with its `utc_offset_min` (KMD-1, `maintainer-decisions.md`);
the tombstone carries the same UTC instant, milliseconds kept, in
`metadata_json.utc`, and the triggers compare a row with an offset (or an older
`linux` row) with it and an older macOS or Windows row with the tombstone's
local time. A store opened before the column gains it and drops these triggers
first (`utc_offset_column.lua`, Windows `KLR_EnsureUtcOffsetColumn`). A new raw
`events_*` table needs its guard trigger regenerated in that file.

## Logging and observability

### errors-only-log-sink

Daily `ErgoptiPlus_errors_YYYY-MM-DD.log` files contain WARNING and ERROR events.
`crash_reports/` is reserved for uncaught fatal failures.

### project-crash-report-and-log-volume-are-shared-lua

macOS and Linux write the same crash report through `common/diagnostics/engine/reports/crash_report.lua`
(field list and order, deterministic JSON, `<UTC timestamp>.json` names, the
20-newest cap that only ever selects report names), replayed by
`crash_report_vectors.json`. The logger core counts lines per level plus
dropped, suppressed and collapsed lines (`volume()`, `volume_interval()`; SPEC
5.3) and each driver appends them to its interval evidence record. A driver that
filters before the core must call `note_dropped()`. Windows has no Lua core and
replays the same vectors in `crash_reporter.ahk` and its two PowerShell workers,
with its own detail after the shared fields, and counts the same seven figures in
`logger.ahk`. A new field or counter joins the shared vectors, never a third
layout.

### project-logs-folder-single-resolver

`common/core/fs/data/paths/app_dirs.toml` is the single source of every Ergopti
data folder: `codegen-app-dirs.cjs` generates `common/core/fs/_generated/app_dirs.lua`,
`windows/_generated/app_dirs.ahk` and the launcher's `AppDirs.generated.swift`
from it, and Node tools read it through `tools/test/lib/app-dirs.cjs`. It owns
the folder name (the application's: `manifest/products.json` app.file_stem on
macOS and Windows, its lower case app.folder under every XDG base on Linux,
maintainer decision 2026-12-16), each OS root and its purpose folders, each OS default
logs folder, the LogsDirPath key, every log file-name prefix and the old
folder names come from `app.former`, so a rename moves the old folders with no
other edit. One root per OS, named once:
macOS `~/Library/Application Support/Ergoptia/` (beside `~/Library/Logs/Ergoptia/`
and `~/Library/Caches/Ergoptia/`; the default configuration folder is the one
exception, `~/.config/ergoptia` named `{xdg_app}` in the TOML, maintainer decision
2026-12-01, moved at boot from an old support folder's `config` by the macOS
legacy folder migration only when `ConfigDirPath` is absent or resolves to the
new default: a custom path sees nothing happen), Windows `%LOCALAPPDATA%\Ergoptia\` (the managed
Ollama runtime is `ollama\` inside it, with its own protected DACL;
`Open-OllamaManagedRoot` admits it only below a direct LocalAppData child that
grants no write, delete or re-permission right to another principal, held open
without DELETE sharing), Linux one `ergoptia` folder per XDG base.
A new data folder is a purpose folder under that root declared in the TOML,
never a new spelling; `test-legacy-folder-names.cjs` reads every tracked text
file and rejects an old spelling outside the migration tables, and a root
followed by the name in another case or with "Plus" (a prefix list of scanned
folders once let a stale old config path live in `static/ergopti/`). The macOS
owned Karabiner runtime takes the same name, compiled into its artifact
(`[owned_runtime.macos]`), so a rename needs a runtime rebuild. Each driver has one
resolver consumers call at the moment of use: macOS `Logger.logs_dir()` /
`today_log_path()` / `today_errors_path()` / `crash_reports_dir()`, Windows
`LoggerLogsDir()` and siblings, Linux `logger_sink.log_dir()` and siblings.
Never cache a dated path: the macOS menu once kept the one chosen at boot and
opened yesterday's file after midnight.
`test-log-file-names-single-source.cjs` rejects a new prefix literal. A
LogsDirPath that is neither the default nor named after the OS folder name
gets that subfolder, because retention (and, on macOS, the owner-only chmod)
must never touch a folder the user merely picked.

### project-diagnostic-snapshot-contract

Each driver logs one post-boot `[Diagnostics] Diagnostic snapshot (...)` line
whose fields come from `common/core/logger/data/diagnostic_snapshot.json`. Add a
field there, in both formatters and in every collector; the parity test and the
three driver suites fail otherwise. macOS emits it from the menu prime, not from
`init.lua`, and freezes `boot_ms` at the `Boot complete` mark; renaming that
mark turns `boot_ms` into `unknown`.

### project-instrumentation-absence-is-invisible

Missing profiling instrumentation produces deceptively clean output. Assert the
expected segment and boot-stamp inventory before interpreting timings.

### project-profile-label-placeholder-convention

Profiler labels and placeholders are schema. Producers and reports must use the
same exact names so missing segments cannot masquerade as zero cost.

### project-shared-export-schema-is-closed

The shared diagnostic export carries typed technical facts only, in English,
with no raw logs and no automatic upload; local log links stay out of
attachments. A new field needs a schema change and a privacy decision, not a
free-form string.

### project-readable-report-three-ports

The readable report (the bug form's Diagnostics prefill and the start of the
complete report) is written three times: `share.lua` (macOS, Linux),
`model.js` (the page preview) and `report.ahk`. The host refuses a page
preview whose text differs from its own, so the three must agree byte for byte:
`common/tests/corpus/healthcheck/report_vectors.json` pins them. Its groups
follow `share_policy.report_order` in `schema.json`, most useful first, with the
unbounded changed settings last, because the issue link cuts the end. The
configuration section holds only settings that differ from their manifest
default (`configuration.lua` and `configuration.ahk`). Action: change a label in
en.json, the order in `report_order`, and the format in all three ports with a
regenerated vector. The clipboard of « Report a bug » is pasted into the form,
whose body GitHub refuses past 65,536 characters: the runner copies
`fit_lines(text, full_report_max_bytes)` of `issue_link` (whole lines, a cut
code block closed, marker and note), the saved file stays whole, and the page's
Copy button keeps the complete text. Action: change the budget in
`issue_templates.json` only; `test-issue-templates.cjs` checks its room.

## Intentional asymmetries

### project-category-gating-ahk-only

Runtime category gating through `CategoryEnabled[...]` is intentionally AHK-only
unless another driver explicitly implements equivalent ownership.

### project-home-row-macos-holds-one-key-under

macOS runs the home row modifiers as Karabiner rules. One key waits under a
letter, so a third makes all three letters, and of two layer one-shots held
together only the last arms. Kept as a known limit: nothing typed is lost and
macOS is the more forgiving; a second slot costs 0.15 to 4 MB of rules, arming
both about 50 kB and a mark in every layer rule. One more, which types a wrong
shortcut: after two letters of a hand held past the delay, the first let go, a key
of the other hand struck while the second stays down is Shift+Alt+J where the
other systems type the three letters; Karabiner keeps the modifiers down until the
key that pressed them comes up, and lifting them takes a rule for every key, past
the size the graph test allows. The `macos` cases of
`common/tests/corpus/home_row/vectors.json` go red when this changes.

### project-declared-answered-and-absent

Distinguish declared capability, answered query, and absent value. Collapsing
them into false changes fallback and UI behavior.

### project-the-wrong-dialect-is-invisible

Shared data can be syntactically valid in the wrong consumer dialect. Validate
with each real parser, not only a generic JSON/TOML check.

### project-dynamic-places-list-materialises

Dynamic lists become persisted user choices. Preserve stable identifiers and
handle entries disappearing between discovery and use.

### feedback-windows-are-focused-never-topmost

Maintainer rule (2026-09-29): an ErgoptiPlus window is shown, raised and
focused when it opens or is requested again, and never given a level or
topmost flag. On macOS `hs.webview:bringToFront()` does not raise a window: it
SETS the level (floating, or screen saver with `true`), so the diagnostics
window stayed above every app. Present windows with `ui_builder.force_focus`
(macOS), `Gui.Show` for a first open and `WMPresentWindow` for a window
requested again (Windows; `Gui_Create` refuses a topmost option) and
`webview_manager._present_gtk_window` (Linux). Only the overlay allowlist in
`tools/test/test-ui-focus-fix.cjs` (tooltips, previews, WPM widget, spotlight)
may stay on top, each entry pinned to its exact site count; the overlay
adapters are topmost by default, so every file loading one is listed. That
gate scans the three drivers, the shared Lua, extensions and Ergoptia's own
vendor scripts.

### project-streaming-multi-polarity

The canonical `llm.display.streaming_multi = true` means progressive display on
every driver. Windows inverts it only at its native engine field
`show_all_at_once`; flipping the polarity anywhere else shows predictions all at
once where the user asked for streaming.

### project-local-reload-command-reports-three-states

The local reload command (`tools/control/request_driver_reload.ps1` on
Windows, `request_driver_reload.sh` on macOS and Linux) authenticates with the
token of a session file in a user-private folder declared by
`common/diagnostics/data/control/driver_control.json`, and is rung by the existing
Diagnostics window-control owner (Windows), a folder pathwatcher (macOS) or
SIGUSR1 (Linux). The driver hands an admitted request to its own reload owner
(`ReloadPreservingSuspend`, `TerminationCoordinator.request_reload_owned`,
the tray's `perform_reload`) and writes `requested` with the successor pid;
only that successor, once ready, writes `completed`. A Windows request carries
a refusal callback, so it is refused as `busy` instead of joining a pending or
deferred reload. Action: never report a launch or an exit as completion, and
change the folders or file names only in the declaration, then in the POSIX
tool, which the Linux suite checks against it.

### project-diagnostics-day-log-attachment

The diagnostics window can save a redacted copy of today's complete log beside
the report, only when the user ticks "Also save a redacted copy of today's
complete log" (unchecked at every snapshot; Copy and the Debug menu's Report a
bug never carry it). The collector is `common/diagnostics/engine/day_log.lua`
with its AHK port `windows/diagnostics/ui/healthcheck/day_log.ahk`, both replaying
`day_log_vectors.json`; limits (the refusal cap, the preview size, the file
name) live in `common/diagnostics/data/day_log.json`. The host keeps the
redacted text per snapshot (`healthcheck/day_log.lua` on macOS and Linux); the
page only ever receives the first and last redacted lines and the closed record
`day_log_attachment` (included, bytes, lines) of `share_policy`, which a report
contains only when its save or report action asked for the log. Redaction masks
the configuration directory's folder and file names (`config_dir` in the
context, `config_known_names` stay readable) and whole profile folders with
spaces. Nothing is uploaded: the user attaches the file by hand, after which it
is on GitHub (public repositories serve uploads to anyone with the link, and
GitHub's attachment documentation describes no revocation). Action: change the
cap or preview in `day_log.json` only; add a log rule to `redaction.json` and
its vectors, never a driver-local filter; keep any new page action out of Copy.

### project-keystats-query-catalogue-and-shared-walker

Keystats SQL that more than one driver runs lives once in
`common/metrics/data/db/queries.sql` (named queries, `{{where}}` for the driver's own
filter, `{{text col}}` for TEXT columns); `tools/codegen/metrics/codegen-keystats-queries.cjs`
compiles it to `common/metrics/engine/queries.lua` (macOS renders the `native`
dialect, Linux the `cli_json` one, which selects text through `json_quote`
because the CLI's JSON mode cuts TEXT at NUL) and `windows/_generated/keystats_queries.ahk`
(`KeystatsQuery`). `tools/test/test-keystats-query-catalogue.cjs` proves every
query on `query_fixture.sql` against `query_results.json` in both dialects, and
the AHK suite replays the same fixture. The typing walk of macOS and Linux is
`common/metrics/engine/walker/walker.lua` (ports: `finger_of`, a per-keystroke slot, a
session gap); Windows keeps its AHK walker, and all three replay
`aggregation_vectors.json` (the Lua side through the shared checker
`common/tests/lua/metrics/aggregation_corpus.lua`, which fails on an expected
key it cannot read). Action: add or change a shared query in `queries.sql`,
regenerate, and update the fixture rows; change walk behavior in the shared
walker with a corpus vector and its Windows branch in
`test_corpus_keystats_aggregation.ahk`. `node tools/audit/keystats-sql-census.cjs`
lists what is still hand-typed per driver.
