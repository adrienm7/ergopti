<!-- docs/plans/rename-ergopti-products.md -->

# Rename the Ergopti products

Plan for the maintainer decision of 2026-12-14 (tentative names, full rename
including technical identifiers). Measured on `origin/dev` at `e4bee1b9cd`,
2026-12-14 Paris time. Nothing here is implemented yet.

| Today                         | Tomorrow               | What it is                                                                     |
| ----------------------------- | ---------------------- | ------------------------------------------------------------------------------ |
| Ergopti+ (ErgoptiPlus)        | Ergopti                | The application: hotstrings, shortcuts, tap-holds, layers, AI, emulation       |
| Ergopti Studio                | Ergopti Studio         | The layout editor and analyser (unchanged)                                     |
| Ergopti (the layout)          | Ergopti FR             | The keyboard layout, leaving room for other variants                           |
| Ergopti+ (the layout variant) | Ergopti FR+ (proposed) | The layout with the extra dead keys and rolls (`ergopti_plus` in the registry) |

The maintainer added on 2026-12-14 that this rename must also make every
future rename simple, automated and near-instant. Phase 0 below does that
first; the rename itself then becomes a change of one data file plus the
manual steps the tool lists.

## 1. Naming table

### 1.1 The application: Ergopti+ becomes Ergopti

| Surface                         | Today                                                                                                                                                                                                                                      | Proposed                                                                 | Collision or note                                                                                                                                                                                                  |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Display name, FR and EN         | Ergopti+                                                                                                                                                                                                                                   | Ergopti                                                                  | Today « Ergopti » alone means the layout in 21 locales (fr.json: 88 lines name Ergopti+, 187 name Ergopti); every bare « Ergopti » string must be classified before the app takes the name                         |
| Reverse-DNS root                | `com.ergoptiplus`                                                                                                                                                                                                                          | `fr.ergopti` (recommended, the project owns ergopti.fr) or `com.ergopti` | Test fixtures already use `com.ergopti.*` (`com.ergopti.launcher`, `.owned-fixture`, `.sparkle-fixture`); Linux already uses `org.ergopti.*` (Flatpak, D-Bus) and `fr.ergopti.Plus` in one test: three roots today |
| macOS launcher bundle id        | `com.ergoptiplus.app`                                                                                                                                                                                                                      | `fr.ergopti.app`                                                         | New TCC identity (section 3.2)                                                                                                                                                                                     |
| macOS embedded Hammerspoon id   | `com.ergoptiplus.app.hammerspoon`                                                                                                                                                                                                          | `fr.ergopti.app.hammerspoon`                                             | Screen Recording and Accessibility attach to it                                                                                                                                                                    |
| macOS signing ids (5)           | `com.ergoptiplus.app.runtime-installer`, `.app.installed-physical-source`, `com.ergoptiplus.remap.core`, `.remap.console`, `.remap.cli`                                                                                                    | same suffixes under `fr.ergopti`                                         | Compiled into the owned runtime; needs its rebuild                                                                                                                                                                 |
| macOS launchd labels (3)        | `com.ergoptiplus.runtime.core`, `.remap-guardian`, `.runtime.vhid`                                                                                                                                                                         | same suffixes under `fr.ergopti`                                         | Root-owned plists in `/Library/LaunchDaemons`                                                                                                                                                                      |
| macOS notification              | `com.ergoptiplus.app.quit-request`                                                                                                                                                                                                         | `fr.ergopti.app.quit-request`                                            | Old launcher and new runtime must not talk across the bridge                                                                                                                                                       |
| macOS bundle file               | `ErgoptiPlus.app`, `ErgoptiPlus.icns`, `ErgoptiPlus-Remap-Core.app`, `-Remap-Console.app`, `-Runtime-Installer.app`                                                                                                                        | `Ergopti.app`, `Ergopti.icns`, `Ergopti-Remap-Core.app`, ...             | `Ergopti.app` appears 7 times today, all in historical structure-plan rows                                                                                                                                         |
| Owned runtime folders (macOS)   | `/Library/Application Support/ErgoptiPlus/**`, `~/Library/Application Support/ErgoptiPlus/karabiner`                                                                                                                                       | `.../Ergopti/...`                                                        | The one exception left by the folder unification (`[owned_runtime.macos]` of `app_dirs.toml`)                                                                                                                      |
| Windows executable and script   | `ErgoptiPlus.exe`, `ErgoptiPlus.ahk`, staging `ErgoptiPlus_new.exe`                                                                                                                                                                        | `Ergopti.exe`, `Ergopti.ahk`, `Ergopti_new.exe`                          | `Ergopti_windows.exe` is the layout installer asset (renamed in 1.2)                                                                                                                                               |
| Windows single-instance mutex   | `Local\ErgoptiPlusDriver`                                                                                                                                                                                                                  | `Local\ErgoptiDriver`                                                    | Bridge must hold both (section 3.1)                                                                                                                                                                                |
| Windows start-at-login shortcut | `Startup\ErgoptiPlus.lnk`                                                                                                                                                                                                                  | `Startup\Ergopti.lnk`                                                    |                                                                                                                                                                                                                    |
| Log file names                  | `ErgoptiPlus_YYYY-MM-DD.log`, `ErgoptiPlus_errors_*.log`, 20 retired topical names                                                                                                                                                         | `Ergopti_YYYY-MM-DD.log`, `Ergopti_errors_*.log`                         | Prefixes declared in `app_dirs.toml` `[logs.files]`                                                                                                                                                                |
| Configuration and data folders  | Already `Ergopti` (macOS, Windows), `ergopti` (Linux)                                                                                                                                                                                      | unchanged                                                                | Being finished by another agent; nothing to rename                                                                                                                                                                 |
| Linux packages                  | deb, rpm and AUR package `ergopti`, `/usr/bin/ergopti`, Flatpak `org.ergopti.Ergopti`                                                                                                                                                      | unchanged, or Flatpak `fr.ergopti.Ergopti` if the root changes           | The package identity already says Ergopti: no Replaces/Obsoletes needed                                                                                                                                            |
| Linux and macOS release assets  | `ErgoptiPlus-linux-amd64.deb`, `ErgoptiPlus-linux-x86_64.rpm`, `.flatpak`, `ErgoptiPlus-x86_64.AppImage` (+ `.sha256`, `.zsync`), `ergopti-plus-linux.tar.gz`, `ErgoptiPlus.app.zip`, `ErgoptiPlus.app.tar.xz`, `_ErgoptiPlus.app.zip.sig` | `Ergopti-...`, `ergopti-linux.tar.gz`, `Ergopti.app.zip`, ...            | Old clients look the old names up (section 3)                                                                                                                                                                      |
| Homebrew                        | tap `adrienm7/homebrew-ergopti`, casks `ergoptiplus`, `ergoptiplus@dev`                                                                                                                                                                    | tap unchanged, casks `ergopti`, `ergopti@dev`                            | No layout cask exists, so `ergopti` is free; it must never later mean the layout                                                                                                                                   |
| Sparkle feeds                   | `appcast-<channel>.xml` on branch `sparkle-appcasts`                                                                                                                                                                                       | unchanged file names                                                     | Installed apps read the URL baked into their Info.plist: keep it                                                                                                                                                   |
| SignPath                        | `.signpath/artifact-configuration.xml` names `ErgoptiPlus.exe`                                                                                                                                                                             | `Ergopti.exe`                                                            | The SignPath project's artifact configuration is also stored on their side: manual                                                                                                                                 |
| Repository folder               | `apps/ergoptia/` (11,077 tracked files; 1,599 files hold 8,539 path references outside `docs/`)                                                                                                                                            | `static/app/` (recommended, role name)                                   | `static/ergopti/` is the layout's folder: renaming the app folder to it would silently swap meanings                                                                                                               |
| Website section                 | `/ergopti-plus/*` (8 sub-pages), `/ergopti-plus-old` redirect                                                                                                                                                                              | `/logiciel/*` (recommended, role name)                                   | `/ergopti/*` is the layout today                                                                                                                                                                                   |
| Environment and test names      | `ERGOPTI_PLUS_LAYOUT_ID` and 4 other `ERGOPTI_PLUS*`, `ERGOPTIPLUS_OWNED_RUNTIME_TEST_ONLY`                                                                                                                                                | `ERGOPTI_*`                                                              | Already mostly `ERGOPTI_*`                                                                                                                                                                                         |
| GitHub repository               | `adrienm7/ergopti`                                                                                                                                                                                                                         | unchanged                                                                |                                                                                                                                                                                                                    |

The project brand and the application now share the name, so every existing
`Ergopti_`, `ERGOPTI_` or `ergopti` code namespace (C, AHK, Lua, env
variables, GNOME uuid `focus@ergopti.fr`) already fits the application and is
not renamed. Only the « plus » spellings move, and the bare `ergopti`
identifiers that mean the layout (1.2).

### 1.2 The layout: Ergopti becomes Ergopti FR

| Surface                                                 | Today                                                                                                                 | Proposed                                                                                            | Note                                                                            |
| ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| Display name                                            | Ergopti, Ergopti+ (variant), « Disposition Ergopti » on the site                                                      | Ergopti FR, Ergopti FR+                                                                             |                                                                                 |
| Registry ids (`packages/layout/layouts/catalog/common`) | `ergopti`, `ergopti_ansi`, `ergopti_plus`, `ergopti_plus_ansi`                                                        | `ergopti_fr`, `ergopti_fr_ansi`, `ergopti_fr_plus`, `ergopti_fr_plus_ansi`                          | `index.json` is generated by `build-layouts-index.cjs`                          |
| Configuration values                                    | `layout.ergopti_variant` = `none`/`ergopti`/`ergopti_plus`; switches `ergopti_base`, `ergopti_alt_gr`                 | `layout.variant` = `none`/`ergopti_fr`/`ergopti_fr_plus`; `layout_base`, `layout_alt_gr`            | User config.toml keys: a declarative migration op (decision D6)                 |
| Windows keyboard DLL                                    | `kbdergop.dll`, KLIDs `A0nn040C`, KbdEdit installer `Ergopti_windows.exe`                                             | DLL name kept (8.3, internal) or `kbdergfr.dll`; KLID slots kept; Layout Text « Ergopti FR »        | Written by `codegen-windows-keyboard-layout.cjs`                                |
| macOS keylayout                                         | `Ergopti_v2.2.2.bundle`, `Ergopti_v2_2_2.keylayout`, `_plus` copy                                                     | `Ergopti_FR_v2.2.2.bundle`, `name="Ergopti FR"`                                                     | The TIS input source id follows the name: users re-add it once                  |
| Linux XKB                                               | `symbols/ergopti`, variants `ergopti`, `ergopti_plus`, `Ergopti_v2_2_1`                                               | `ergopti_fr`, `ergopti_fr_plus`                                                                     | gsettings sources `('xkb','fr+ergopti')` stop matching: installer rewrites them |
| Layout release assets                                   | `Ergopti_windows.exe`, `Ergopti_windows_layout.zip`, `Ergopti_macOS.zip`, `Ergopti_xkb.zip`                           | `ErgoptiFR_windows.exe`, `ErgoptiFR_windows_layout.zip`, `ErgoptiFR_macOS.zip`, `ErgoptiFR_xkb.zip` | Frees the `Ergopti_` prefix for the app's logs and assets                       |
| Repository folder                                       | `static/ergopti/` (layout files), `static/layouts/` (registry)                                                        | `static/layouts/ergopti_fr/` (recommended)                                                          |                                                                                 |
| Website                                                 | `/ergopti`, `/ergopti/{presentation,installation,utilisation,benchmarks,informations}`; Studio query `layout=ergopti` | `/disposition/*` (recommended, role name); `layout=ergopti_fr`                                      |                                                                                 |

### 1.3 Ergopti Studio

Name unchanged; route `/studio/*` unchanged. Its texts that name the
products (« Frappe avec les raccourcis Ergopti+ », the layout picker) follow
the two renames through the placeholders of phase 0.

## 2. Inventory

Counts are `git grep -I -i -P` line counts on `origin/dev` at `e4bee1b9cd`,
grouped by path (scratch script, not committed). 18,912 tracked files.

### 2.1 Application name, all spellings

Pattern `ergopti[ _-]?plus|ergopti\+|com\.ergoptiplus`: 65,185 lines in
4,132 files. Per spelling: `ergopti_plus` 53,817 lines / 2,979 files (almost
all are the folder path), `Ergopti+` 26,893 / 3,294, `ErgoptiPlus` 7,608 /
1,441, `ergoptiplus` 1,066 / 240, `ergopti-plus` 737 / 174, `com.ergoptiplus`
290 / 100, `ERGOPTI_PLUS` 42 / 21.

| Category                           | Files |  Lines | Largest files                                                                                                                        |
| ---------------------------------- | ----: | -----: | ------------------------------------------------------------------------------------------------------------------------------------ |
| docs (audits, structure plan)      |   978 | 44,975 | `docs/design/structure-plan/rewrites.tsv` (15,138), `move-map.tsv` (7,964); `docs/audits/**` alone 930 files / 18,336 lines: history |
| tests (`tools/test`)               |   804 |  4,369 | `verify-change.cjs` (248), `site-semantic-html-allowlist.json` (210), `test-macos-bundle-payload.cjs` (127)                          |
| i18n locales                       |    36 |  3,916 | 21 locale JSON files, about 183 lines each                                                                                           |
| other tools                        |   290 |  3,722 | `tools/ci/windows/windows-key-combination-cohort-original-inputs.json` (1,963), `tools/lint/lint-conventions.js` (191)               |
| macOS driver                       |   572 |  1,981 | `launcher/Tests/ErgoptiPlusTests/RemapLeaseWorkerTests.swift` (49), `test_release_installer.lua` (31)                                |
| shared engine and data             |   285 |  1,421 | `settings/data/features/linux_evidence.json` (318), `core/ports/adapters.json` (55), updater release corpora (53)                    |
| build tools                        |   123 |  1,339 | `tools/build/generators/generators.cjs` (229), `windows_bundle_manifest.json` (117)                                                  |
| Windows driver                     |   535 |  1,280 | `ErgoptiPlus.ahk` (46), `test_runner_shard.ahk` (40)                                                                                 |
| Linux driver                       |   264 |    595 | updater and logger tests                                                                                                             |
| CI workflows                       |    17 |    473 | `ci-linux.yml` (220), `ci-windows.yml` (88), `ci-macos.yml` (87), `ci-release.yml` asset list                                        |
| website (`src/`)                   |   104 |    465 | `routes/ergopti-plus/menu-gaps.json` (69), `lib/js/siteNavigation.js` (33)                                                           |
| root files                         |    22 |    186 | `README.md` (55), `.gitignore` (45), `.prettierignore` (25)                                                                          |
| layout files                       |    39 |    135 | XKB installer and its tests                                                                                                          |
| app docs and ADRs                  |    15 |     93 | `apps/ergoptia/docs/glossary.md` (14)                                                                                                |
| project memory                     |     7 |     84 | `maintainer-decisions.md` (43)                                                                                                       |
| TODO files                         |     4 |     65 |                                                                                                                                      |
| layout registry                    |     9 |     39 | `index.json` (generated), `ergopti_plus*/meta.toml`                                                                                  |
| agent skills (`.agents`, mirror)   |    20 |     32 | `windows-toolchain/SKILL.md`                                                                                                         |
| `packages/features/hotstrings-web` |     7 |     12 |                                                                                                                                      |
| SignPath                           |     1 |      3 | `.signpath/artifact-configuration.xml`                                                                                               |

Distinct technical identifiers (excluding `docs/`): 15 `com.ergoptiplus.*`
values (most-used `com.ergoptiplus.app.hammerspoon` 60, `com.ergoptiplus.app`
55, `com.ergoptiplus.remap.core` 32) plus about 15 test-only ones; 40 artifact
names (`ErgoptiPlus.app` 671, `ErgoptiPlus.ahk` 593, `ErgoptiPlus.exe` 306,
`ErgoptiPlus_hotstrings.log` 93, `ergopti-plus-linux.tar.gz` 114).

### 2.2 Layout name

Bare `ergopti` (not followed by plus, Studio or `.fr`): 38,119 lines in
4,984 files, but most of it is the project brand and stays (1.1, last
paragraph). The three largest Windows native C files alone hold 3,568
brand-prefixed lines (`nav_event_owner.c` 2,441). The layout-meaning
identifiers, outside `docs/audits` and the structure plan:

| Identifier                          | Files | Lines |
| ----------------------------------- | ----: | ----: |
| quoted id `"ergopti"` / `'ergopti'` |   339 |   907 |
| `ergopti_base`, `ergopti_alt_gr`    |   150 |   674 |
| `ergopti_variant`                   |    95 |   249 |
| `Ergopti_v2.2.2` keylayout names    |    45 |   141 |
| `ergopti_ansi`, `ergopti_plus_ansi` |    36 |    66 |
| `kbdergop`                          |    14 |    30 |
| Studio query `layout=ergopti`       |    13 |    29 |

The display texts that say « Ergopti » for the layout (site, locales, menus,
onboarding) cannot be told from the brand by a pattern: phase 0 classifies
them by hand once, into placeholders.

### 2.3 Existing single sources and generators

Partial sources already exist and phase 0 builds on them, not beside them:

- `apps/ergoptia/src/_shared/core/text/data/identifiers.json` (`app`,
  `bundle_ids`, `signing_ids`, `service_labels`, `macos_notifications`,
  `linux_launchers`, `linux_desktop`); `tools/codegen/app/codegen-identifiers.cjs`
  emits `identifiers.lua`, `.py`, `.sh`, `_shared/ui/_generated/identifiers.js`
  and the Swift copy; `tools/lib/product/identifiers.cjs` serves Node.
- `apps/ergoptia/src/_shared/core/fs/data/paths/app_dirs.toml` (folders, log
  prefixes); `codegen-app-dirs.cjs` emits Lua, AHK and Swift.
- `apps/ergoptia/src/_shared/core/text/data/app_metadata.json` (publisher,
  summary, descriptions) via `tools/lib/product/app-metadata.cjs`.
- `apps/ergoptia/src/_shared/updater/data/defaults.json` `release_assets`
  (Linux tarball and AppImage, macOS archives).
- `apps/site/src/web/lib/js/siteNavigation.js` `PRODUCTS` (site names, routes, legacy
  redirects through `LegacyRedirect.svelte`).
- Ratchets: `tools/test/test-repo-url-single-source.cjs` with
  `tools/lint/baselines/identifier-literal-baseline.json` (18 files, 56 typed copies
  left: AHK, PowerShell, C++, Objective-C, SwiftPM have no generated copy) and
  `tools/test/test-legacy-folder-names.cjs` (old folder spellings).

Generators that own generated artifacts carrying a product name (all listed
in `tools/build/generators/generators.cjs`, 76 generators, run by `npm run gen` and the
no-drift gate): `codegen-identifiers`, `codegen-app-dirs`,
`codegen-exe-version-info` (Windows file properties), `codegen-windows-app-icons`,
`codegen-macos-app-icon`, `codegen-linux-menu-icons`, `codegen-window-titles`,
`codegen-locale-tables`, `codegen-linux-shell-messages`,
`codegen-onboarding-catalogue`, `codegen-update-channels`,
`codegen-windows-keyboard-layout`, `codegen-layout-editor-klc-js`,
`codegen-layout-editor-kbd-dll-js`, `codegen-layout-source-emulation`,
`codegen-site-keyboard`, `codegen-feature-inventory`, `codegen-platform-parity`,
`codegen-owned-runtimes`, `build-features-manifest`, `build-menu-manifest`,
`build-domain`. Outside the registry: `build-layouts-index.cjs`
(`npm run build:layouts-index`), `homebrew-cask.cjs`,
`render-arch-pkgbuild.cjs`, `packages/layout/generator/src/macos/generate_keylayouts.py`,
the XKB generator under `packages/layout/generator/src/linux/xkb_generation/`,
`build_macos_app.sh`, `build-linux-{deb,rpm,flatpak,appimage}.sh`,
`remap_runtime_patch.py` (compiles the owned runtime's names into C++).

## 3. Migration of existing installs

The guiding mechanism: **old updaters keep working without new code, because
the rename release also publishes its assets under the old names** for a
deprecation window, and **the new build fixes its own identity on its first
start**. The bridge release (phase 1) only teaches the old-named build to
accept an asset whose content carries the new names, and to hand over cleanly.

### 3.1 Windows

- The updater (`windows/updater/engine/self_update.ahk`) stages
  `ErgoptiPlus_new.exe` and `swap_update.ps1` replaces `A_ScriptFullPath` in
  place, so an updated install keeps the file name `ErgoptiPlus.exe`. Bridge:
  the swap script learns a target name; the rename release's first start, when
  its own file is `ErgoptiPlus.exe`, copies itself to `Ergopti.exe` in the same
  folder, rewrites the start-at-login shortcut (`Startup\ErgoptiPlus.lnk` to
  `Ergopti.lnk`, `onboarding/engine/start_at_login.ahk`), starts the new copy
  and lets it delete the old one, with a log line for each step.
- Single instance: during the window the driver claims both
  `Local\ErgoptiPlusDriver` and `Local\ErgoptiDriver`, so an old copy started by
  a stale shortcut cannot run beside the new one.
- No Uninstall registry key exists today (none found by `git grep`); the
  KbdEdit layout installer registers its own and is a layout asset. SendTo
  links, WebView2 user data and toast AppUserModelID (if any) are listed by the
  phase 0 inventory and follow the source of truth.
- SignPath signs the new name after its artifact configuration changes on the
  SignPath side (manual). SmartScreen reputation is per signed file, so the new
  name costs nothing extra.

### 3.2 macOS

- **TCC.** Grants are stored against the designated requirement, which is
  identifier plus certificate hash (`project-macos-grants-follow-the-designated-requirement`).
  A new bundle id is a new client: Accessibility, Input Monitoring, Screen
  Recording and the Login Item must be granted again, for the launcher and
  for the embedded Hammerspoon. This cannot be avoided by any signing trick
  while the identifier changes. Minimise it:
  1. Change the identifiers exactly once, in the release that also rebuilds
     the owned runtime (TODO item 31), so the user meets one admin prompt and
     one grant session.
  2. Keep the same self-signed certificate (`create_macos_signing_identity.sh`
     secrets): rotating it as well would add nothing but risk.
  3. Renaming only the bundle file (`ErgoptiPlus.app` to `Ergopti.app`) does
     not touch TCC; it can ship earlier, in phase 3a, if the maintainer wants
     the visible rename before the identity change (decision D2).
  4. The boot wait already shows `ui/permission_dialog` steps naming the
     launcher bundle; the rename release adds a one-time notice « Ergopti+ is
     now Ergopti: macOS asks for its permissions again » and removes the stale
     entries of the old ids (`tccutil reset <service> com.ergoptiplus.app`,
     to be proven per service on a Mac: some services need the user's
     consent).
- **Updates.** Sparkle reads the appcast URL in the installed Info.plist, so
  the feed file names stay. Sparkle installs over the existing path, so a
  Sparkle-updated app keeps the file name `ErgoptiPlus.app`. Whether Sparkle 2
  accepts an update whose bundle id differs from the host's must be proven on a
  Mac in the bridge qualification; if it refuses, the bridge release routes the
  rename update through the app's own installer (`release_installer.lua`, the
  Versions window path), which installs `Ergopti.app` beside the old bundle,
  starts it and lets it remove `ErgoptiPlus.app`.
- **Owned Karabiner runtime.** The launchd labels and the root-owned
  `/Library/Application Support/ErgoptiPlus` tree are re-identified by the
  runtime installer: boot out and remove the three old plists, install the new
  ones, remove the old tree, all in the one admin-authorised transaction. The
  DriverKit extension is upstream `org.pqrs.Karabiner-DriverKit-VirtualHIDDevice`
  and keeps its identity, so no system extension approval is asked again.
- **Homebrew.** Add `cask_renames.json` to the tap root:
  `{"ergoptiplus": "ergopti", "ergoptiplus@dev": "ergopti@dev"}`
  (`tap_migrations.json` is for moving to another tap, not needed).
  `homebrew-cask.cjs` writes the new tokens and the new `app` stanza; `brew
upgrade` uninstalls the old cask's artifact and installs `Ergopti.app`. The
  release notes and README name the new tokens.

### 3.3 Linux

- deb, rpm, AUR (`pkgname=ergopti`) and Flatpak (`org.ergopti.Ergopti`)
  already carry the new name: no `Replaces`, `Provides`, `Obsoletes`,
  `replaces=()` or Flatpak `end-of-life-rebase` is needed, only the asset file
  names change. If decision D1 moves the Flatpak id to `fr.ergopti.Ergopti`,
  the old id gets an `end-of-life-rebase` entry.
- AppImage self-update (`updater/engine/appimage_update.lua`) looks up
  `release_assets.linux_appimage`; it is served by the old-name alias during
  the window. The memory note « installed AppImages never self-update » in
  `linux-web-release.md` predates 2026-11-26 and must be corrected.
- Desktop files, autostart entries and the udev rule are already `ergopti`.

### 3.4 Layout installs

- Windows: the KLID slot stays, the Layout Text changes; the installer
  rewrites the existing slot.
- macOS: the new bundle name gives a new input source id; the app's layout
  manager removes the bundle it installed and installs the new one, and the
  emulation's layout detection accepts both names during the window. A
  manually installed bundle gets a notice.
- Linux: the installer rewrites the gsettings and `localectl` entries that
  name the old variant.
- Configuration: `layout.ergopti_variant` and the two switches move through
  one declarative op of `codegen-config-migration-ops` (decision D6).

### 3.5 Website

GitHub Pages has no server redirects, so every former address gets a
`LegacyRedirect` page fed by the `siteNavigation.js` map (6 exist today). The
map gains one entry per former route, generated from the source of truth's
`former_routes`: `/ergopti-plus` and its 8 sub-pages to `/logiciel/*`,
`/ergopti-plus-old`, `/ergopti` and its 5 sub-pages to `/disposition/*`, and
the Studio query `layout=ergopti`. A test asserts that every former route of
the source of truth still resolves.

### 3.6 Decisions for the maintainer

- **D1. Reverse-DNS root?** Recommended: `fr.ergopti` for every OS (macOS
  bundle and signing ids, launchd labels, Flatpak id, D-Bus names), since the
  project owns ergopti.fr. Alternative: `com.ergopti` as first suggested.
- **D2. When does the macOS bundle id change?** Recommended: once, in the same
  release as the owned runtime rebuild, with a one-time re-grant notice.
  Alternative: keep `com.ergoptiplus.*` forever as invisible identifiers
  (no re-grant, but the rename is not complete).
- **D3. Name of the layout variant Ergopti+?** Recommended: « Ergopti FR+ »,
  slug `ergopti_fr_plus`.
- **D4. Site routes?** Recommended: role names that no future rename touches:
  `/disposition/*` (layout), `/logiciel/*` (app), `/studio/*`; every old route
  redirects. Alternative: `/ergopti/*` for the app and `/ergopti-fr/*` for the
  layout, which swaps the meaning of `/ergopti/installation` for every old
  link.
- **D5. Repository folders?** Recommended: role names, `static/app/` and
  `static/layouts/ergopti_fr/`, after the structure migration's S35 to S38
  land (they have: phase 2 is complete). Alternative:
  `static/ergopti/` for the app, which requires moving the layout out first
  and lets any stale path resolve to the wrong product.
- **D6. User configuration keys and values of the layout?** Recommended: one
  declarative migration op (the existing mechanism), because macOS and Windows
  have users. Alternative: clean break, the user re-selects the layout.
- **D7. Installed apps: automatic bridge or manual reinstall?** Recommended:
  automatic on all three OS (old-name asset aliases plus a first-start
  self-rename). Alternative: the last ErgoptiPlus release shows « install
  Ergopti from the site » and stops updating.
- **D8. How long are old asset names published?** Recommended: two stable
  releases or 60 days, whichever is later.
- **D9. Old log files `ErgoptiPlus_*.log`?** Recommended: the first start
  deletes them through the existing retention cleanup (owned data, no
  migration). Alternative: leave them.
- **D10. Windows layout DLL name?** Recommended: keep `kbdergop.dll` (internal,
  8.3, no product word that will change). Alternative: `kbdergfr.dll`.
- **D11. Layout asset names?** Recommended: `ErgoptiFR_*` (frees `Ergopti_`
  for the app). Alternative: `Ergopti-FR_*`.
- **D12. Is the rename final?** The names are tentative: phase 0 is worth
  doing either way and should land before the names are settled.

### 3.7 Decided by the maintainer (2026-12-14)

Final names, superseding the naming table in section 1 where they differ:

- Layout: **Ergopti** and **Ergopti+**, unchanged. Phase 2 (layout rename)
  and decisions D3 and D11 no longer apply.
- Application: **Ergoptia** on every OS, replacing Ergopti+ / ErgoptiPlus.
- Editor, analyser and installer: **Ergopti Lab**, one tool; URL `/lab`, site
  menu label « Lab »; the `/studio` routes redirect to `/lab`.
- D1: `fr.ergopti`. D4 follows from the names: the app pages move to
  `/ergoptia/*`, the layout keeps its routes, every old app route redirects.
- D2, D5 (`static/app/`; the layout folder keeps its name), D6 to D10, D12:
  the recommendations above.

## 4. Execution phases

Every phase is a series of atomic commits, each CI-green and releasable.
Nothing user-visible changes before phase 2.

### Phase 0: one source of truth, a ratchet, a rename command

0a. **Product names source.** Create
`apps/ergoptia/src/_shared/core/text/data/product_names.json`:

```json
{
	"products": {
		"app": {
			"display": { "fr": "Ergopti+", "en": "Ergopti+" },
			"slug": "ergoptiplus",
			"file_stem": "ErgoptiPlus",
			"asset_stem": "ErgoptiPlus",
			"cask": "ergoptiplus",
			"route": "ergopti-plus",
			"former": []
		},
		"layout": { "display": { "fr": "Ergopti", "en": "Ergopti" }, "slug": "ergopti", "...": "..." },
		"studio": { "display": { "fr": "Ergopti Studio", "en": "Ergopti Studio" }, "...": "..." }
	},
	"reverse_dns": "com.ergoptiplus",
	"manual_actions": ["..."]
}
```

`identifiers.json`, `app_dirs.toml` `[logs.files]`, `defaults.json`
`release_assets`, `app_metadata.json` and `siteNavigation.js` stop spelling
names: their values become templates (`"{reverse_dns}.app"`,
`"{app.file_stem}.exe"`) that `codegen-identifiers.cjs` resolves. The
generator gains the outputs the baseline lacks today: an AHK include, a
PowerShell data file, a C header for the native DLLs and the owned runtime
patch, and a CI env file. Values do not change in this step, so every output
is byte-identical: that is its proof.

0b. **Consumers read the source.** Per category, one commit each:
CI workflows (a first step runs `tools/ci/product-env.cjs` into `$GITHUB_ENV`;
YAML uses `${{ env.APP_EXE }}`), build scripts, Lua, AHK, Swift, shell, site,
tests. i18n: locale strings use `{app}`, `{layout}`, `{studio}` placeholders,
resolved by each driver's i18n engine and the site; the `i18n` skill and its
locale check learn that a placeholder is not translated. The layout-meaning
« Ergopti » texts are classified by hand here (2.2).

0c. **Ratchet.** `tools/test/test-product-name-literals.cjs`, generalising
`test-repo-url-single-source.cjs` and `test-legacy-folder-names.cjs` (both
fold into it): it derives every spelling of every current and `former` name
from `product_names.json`, scans tracked text files, and fails on a literal
outside the source, the generated outputs (read from `generators.cjs`) and
`tools/test/product-name-literal-allowlist.json`. The allowlist names path
globs for history only: `docs/audits/**`, `docs/design/structure-plan/**`,
dated entries of `docs/memory/maintainer-decisions.md`, ADRs, changelog
pages, recorded release corpora. A per-file baseline that may only shrink
lets 0c land before 0b ends; 0b drives it to zero.

0d. **Role-named paths** (decisions D4, D5), after the structure migration
lands: `apps/ergoptia` to `static/app` (one `git mv` plus the
generated path tables; the structure-plan tooling `--from --to` already does
this kind of move), `static/ergopti` to `static/layouts/ergopti_fr`, site
routes to `/logiciel` and `/disposition` with redirects. After this, no path
contains a product name.

0e. **Rename command and its page.** `node tools/maintainer/rename-product.cjs
--product app --display "Ergopti" --slug ergopti [--dry-run]` edits
`product_names.json` (the old values go to `former`), runs `npm run gen`,
runs the ratchet, and prints the manual checklist from `manual_actions`:
SignPath artifact configuration, Homebrew `cask_renames.json`, Flatpak
end-of-life entry, AUR package, macOS TCC notice text, release asset aliases,
store or directory listings. `docs/tooling/rename-product.md` documents it in
the same commit (a docs/tooling page rather than a skill: the procedure is
rare and must be readable by the maintainer). A test runs the command with
`--dry-run` on fake names and asserts that the would-be diff touches only the
source and generated outputs.

### Phase 1: bridge release (old names, release N)

Ships first, on dev then stable, at least one stable release before phase 3:

- Windows: swap script with a target name, dual mutex, shortcut rewrite.
- macOS: release installer and launcher accept an archive whose bundle is
  `Ergopti.app` with the new ids, and hand over; prove Sparkle's behaviour on
  a Mac (3.2).
- Linux: AppImage updater accepts a renamed inner AppImage.
- Layout detection accepts the future layout names; the config migration op
  exists but is inactive.
- Updater asset lookup accepts both name sets.

Risk: a client that skips the bridge (an install older than release N) only
updates through the old-name aliases, so D8's window must exceed the slowest
channel's update interval.

### Phase 2: layout rename, Ergopti to Ergopti FR (release N+1)

`rename-product.cjs --product layout`; regenerate keylayouts, XKB, KLC/DLL,
registry index; activate the config op; layout assets `ErgoptiFR_*` plus
old-name aliases; site `/disposition`. Done first so the slug `ergopti` is
free before the app takes it.

### Phase 3: application rename, Ergopti+ to Ergopti (release N+2)

`rename-product.cjs --product app` and the reverse-DNS root; owned runtime
rebuild under the new labels (`publish-remap-runtime.yml`); SignPath and
Homebrew manual steps; assets under new and old names; one-time macOS
re-grant notice; first-start self-rename on Windows and macOS; old logs
pruned (D9). Optional 3a before it: display name, file names and assets
only, keeping the bundle ids (D2 alternative).

### Phase 4: close the window (release N+2 plus D8)

Stop the old-name asset aliases, delete the bridge code and the dual mutex,
keep the redirects (they cost nothing), correct the memory notes, and keep
the old names in `former` so the ratchet refuses them forever.

### Risks

- TCC re-grant is unavoidable with new bundle ids; field-test it on a Mac
  before stable (D2).
- Sparkle may refuse a changed bundle id: proven in phase 1 or routed through
  the app's own installer.
- 11,077 files move in 0d: it must wait for the structure migration's
  unlanded steps and be done by the existing move tooling, never by hand.
- The `ergopti` slug changes meaning between phases 2 and 3; the ratchet's
  `former` list and the phase order keep a stale layout reference from being
  read as the app.
- Another agent is unifying the configuration folders on Ergopti now; its
  `app_dirs.toml` work is the base of 0a, not a conflict, but 0a must rebase
  on it.
- Manual external state (SignPath, Homebrew tap, AUR, certificate secrets)
  cannot be tested by CI: the rename command lists it and the release
  checklist confirms it.
