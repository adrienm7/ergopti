<!-- docs/memory/maintainer-decisions.md -->

# Maintainer decisions

Settled product and engineering choices. Do not raise them again unless the
named constraint changes; a change of mind comes from the maintainer.

## The next stable release of the app is 2.0.0, not 1.3 (2026-12-23)

The maintainer chose 2.0.0 for what was planned as v1.3: the windows, the site, the features and the source tree all
changed. Older entries keep the number of their time: « v1.3 » there names this same release, so what waits for « after
v1.3 » (the WebView and macOS floors) waits for 2.0.0 to be out. One exception: `common` becomes `common` before the
release, with a probe left at the old place for the Linux updaters already installed (chosen the same day, knowing it
delays the release). The Ergopti layout keeps its own number,
2.2.2: a text that shows both says which is the app's. Action: set the number with a `Release-As: 2.0.0` commit (skill
`release-to-main`) only when the maintainer asks for the release.

## A container or CI run closes a manual check when it covers the whole point (2026-12-24)

A box of `TODO-tests-linux.md`, `TODO-tests-macos.md` or `TODO-tests-windows.md` closes on a container proof or a CI
run that covers everything the box asks. A run that covers a part only shortens the text, and what is left (a real
key, a real screen, a permission a hosted machine cannot give) stays for a person. This widens the 2026-11-10 decision
below to the three systems and replaces the sentence « container and CI proofs are not physical evidence » of the
Linux file. Which box a machine could take: [audit of 2026-12-24](../audits/todo-tests-2026-12-24/README.md).

## Without the Accessibility permission: for the first 2.0 prerelease (2026-12-24)

On macOS, everything that does not need Accessibility starts before it is granted. This lands for the first prerelease
of 2.0.0, not after the release.

## No SendInput call stays in the Windows app (2026-12-29)

« SendInput to 0 » (2026-11-25) is reached. One call had been kept on 2026-12-24 because it typed an accepted prediction
in a terminal; nothing in the driver called it. The maintainer had that terminal output removed, with its tests; git keeps
it. `tools/ci/security/windows-exe-av-surface.json` now forbids the name in the compiled script. The native library still exports
the functions it used: they leave with its next build.

## Every action is a workflow step, and shortcuts per keyboard come with 2.0.0 (2026-12-23)

Every parameterized action (run a program, search the web, wrap the selection, the AI ones…) can be a step of a
workflow. A shortcut can belong to one physical keyboard, after a design the maintainer has seen. The older Ergopti
layouts (2.1, 2.0, 1.1) get no plus drawing of their own: the standard one with the plus tap-hold keys stays.

## Tap dance: five taps, two shipped double taps, none on Backspace (2026-12-22)

Decided by the maintainer on 2026-12-22.

- A key counts up to five taps, and the number is written once:
  `max_tap_count` in `packages/features/tap-hold/catalog/common/shared_file.toml` `[tap_dance]`.
  The fields, menu rows, JSON Schema, messages and tests derive from it, a field
  past it is refused when the file is read, and
  `test-tap-dance-fields-single-source.cjs` refuses another copy.
- Shipped: Left Shift taps Copy, taps twice Cut, holds Shift; Left Ctrl taps
  Paste, taps twice Paste without formatting, holds Ctrl.
- Left Shift's Copy waits for nothing: a Cut after it leaves what Cut alone
  leaves, so it runs at its release. `[tap_dance.superseded_by]` declares such
  pairs, for any key; a clipboard history may keep one more entry. Left Ctrl's
  Paste waits one key delay, 201 ms after the release at the shipped 200 ms
  (it was 0 ms), since pasting twice shows. Each slot is
  switched off in the key's own submenu, which gives the immediate tap back. A
  file written before this keeps what it says; « Restore recommended values »
  brings the double taps.
- Copy never interrupts a program: in a terminal on Windows and Linux, Copy, Cut
  and Paste send that terminal's own keys (`terminal_chords.toml`), once, with
  no second try. Ctrl+Insert is preferred to Ctrl+Shift+C, which some terminals
  let through as Ctrl+C when nothing is selected. A window nobody can name gets
  Ctrl+Insert too. These chords go alone: a held modifier is lifted for them and
  put back, one a tap-hold holds included, which a plain AutoHotkey Send never
  lifts (`TextPressChordAlone`). Not covered: the terminal inside an editor (VS Code,
  JetBrains), and the actions that read the selection with Ctrl+C. macOS sends
  Cmd+C, which interrupts nothing.
- Backspace and Delete ship no double tap. Word deletion on two taps is the
  user's choice, and then the first press still deletes at once and repeats
  while held (`at_once_keys`): their taps are never held back.
- An action of several taps on a key often pressed several times in a row
  (`risky_keys`) is allowed and told: a line above the choice in the menu, a
  WARNING at each load, one notice per run. The shipped defaults raise none.
- macOS ships Left Shift with the same double tap and the same immediate copy. A
  tap that must wait there runs two key delays after its key-down (400 ms), the
  first instant no second tap can count. Left Control still taps Cut and Fn, at the place of Left Ctrl, taps
  Paste once only (`[hs_tap_hold]`): Karabiner's catalogue has no paste without
  formatting. Both wait for the maintainer, with the other differences of PAR-17.

Action: never add a wait to Backspace, and never type the maximum again.

## The release stage of a system is one value (2026-12-23)

Decided by the maintainer on 2026-12-23: whether the app is alpha, beta or stable
on Windows, macOS or Linux is one value, `manifest/platforms.json`, never typed.
The README files said alpha while the site said beta. Action: change the value,
run `npm run gen:platform-stages` and `npm run gen`, commit. The README files hold it between `<!-- stage:… -->`
marks; an article writes `{{data:platforms.ergoptia.linux.badge}}` right after
the name; the release notes and the Linux packages print its sentence. Stable
shows nothing. `test-platform-stages.cjs` refuses a stage typed beside a system.

## The repository writes American English (2026-12-23)

Decided by the maintainer on 2026-12-23: one English everywhere, American
(optimize, behavior, color, license, center, canceled, gray, check a box). British
and American forms were mixed in the app, the site and the documents. Action: the
words live in `tools/lint/american-english.toml` and nowhere else;
`npm run lint:american-english` checks every text a user reads and every document,
and the commit hook also the lines added anywhere else. "Catalogue" is American too: it stays in code
and comments, and a text for users says "catalog". Never respell an identifier, a
key, a file name, a published address or anchor (`## Title {#anchor}` keeps one on
the site), a wire value, a quotation, or a word a user types: “theatre” is what the
French correction changes. The older comments and logs are to be converted
last, at a moment when no other branch moves those files. A quotation of five words
or more keeps the spelling of its author.

## Every window follows the system's appearance (2026-12-22)

Decided by the maintainer on 2026-12-22: the windows that were always dark
(changelog, download, token prompt, number prompt, model browser) or always light
(paths, personal information, release notes) follow the system's light or dark
appearance, and so does the first-run window, which was always light too. Action:
never pin `data-theme` on an app window without a new decision, and give a new
color both its values in `web_theme_scale.toml`. On Windows the color shown
before the page is drawn, the title bar and the live change come from
`WebView_DressWindow()`, which every page window calls before it shows.

## The WebView floors rise after v1.3 (2026-12-22)

Decided by the maintainer on 2026-12-22: the app windows will require WebView2
99, macOS 12.3 and WebKitGTK 2.36, so that `@layer` can be used, but only in the
release after v1.3, which stays the last one for macOS 11 (and 12.0 to 12.2).
The higher step (`color-mix()`, `oklch()`) was not chosen. Action: until v1.3 is
released, keep WebView2 87, macOS 11 and WebKitGTK 2.32, and put no raised floor
or `@layer` on dev; then follow the plan in
`docs/audits/quality-bar-2026-12-21/webview-floors.md`. v1.3 has to carry the
minimum-system check, or its macOS 11 users are offered the next release.

## The first hotstring preview is drawn at once (2026-12-22)

Decided by the maintainer on 2026-12-22, relayed by the coordinating session, on
the three OSes: a requested preview is drawn on the next turn, and
`[tooltip] preview_render_throttle_ms` only separates two draws. It replaces the
fixed wait before every draw (2026-12-12), which was 30 of the 34 ms between a
key and its preview. The window runs from the last draw and survives a hide, so a
burst does not flicker. The rule is
`common/core/ui/engine/tooltip/draw_throttle.lua`; every driver replays
`common/tests/corpus/tooltip/draw_throttle_vectors.json`. Action: never add a
wait before the first preview again, and never draw inside the key's own handling.

## Runtime names, the Sparkle consent and the AZERTY source (2026-12-21)

Decided by the maintainer on 2026-12-21. The embedded Hammerspoon.app is renamed
after the app, with a migration of the users' TCC grants (the Mac re-grant check
is `embedded_runtime_rename_regrant`). The site's Compare and Platforms pages keep
naming AutoHotkey and Hammerspoon: they compare platforms, while every app text
reads Ergoptia. Sparkle installs after « Mettre à jour » through a consent token
the launcher verifies (a nonce), proved in macOS CI, never a new URL verb. The
AZERTY `.keylayout` the site's keyboards need is generated in the repository, not
vendored. Action: do not reopen the site naming; build the other three as decided.

## Left Ctrl and left Shift released together search the hotstrings (2026-12-22)

Decided by the maintainer on 2026-12-22, in place of the double Shift of the same
day: left Ctrl and left Shift pressed together and let go quickly, with no other
key or click in between, run `hotstring_palette` from a fresh install on the
three drivers. The chord is only watched, so Ctrl+Shift+letter is what it was,
and one gesture runs one action: neither key's own tap (copy, cut, paste, plain
paste) runs with it. The row `shortcuts.sequences.release-left_ctrl-left_shift`
is `active_by_default` with a `rule_exception`, like the script-management
chords, and `cleared = "none"`: a clear or the editor's switch writes `"none"`,
since deleting the key brings the default back. The shared reader
(`shortcuts/engine/sequences/config.lua`, `ShortcutSequencesReadBindings` on
Windows) appends the manifest's rows after the user's own bindings, so a conflict
refuses the shipped trigger and never the user's. Where the system switches its
keyboard layout with the same keys, Windows is kept from doing so while the
shortcut is on; on Linux both happen, which the editor and the menu say. Action:
add another shipped trigger as a manifest row, never in a driver.

## A guillemet and a no-break space open a word (2026-12-21)

### decision-guillemet-and-no-break-space-open-a-word

Decided by the maintainer on 2026-12-21, on the three OSes: a word-start
trigger also fires after « and after a no-break space (U+00A0 and U+202F), so
« coeur becomes « cœur with or without the no-break space, whether or not the
no-break-space word delimiters are enabled. The set is the one the curly quotes
opened (`HOTSTRINGS_QUOTE_WORD_BOUNDARIES` on Windows,
`HOTSTRING_QUOTE_WORD_BOUNDARIES` in `common/core/text/engine/utils_core.lua`,
`QUOTE_WORD_BOUNDARIES` in the browser engine and the layout analyser);
`test-hotstring-quote-word-boundaries-single-source.cjs` holds the four copies
together and the `word_boundary_after_*` vectors pin the behaviour. These
characters open a word and end no trigger: a no-break space is still looked past
before `:` and `;` (HCD-2). The next decision extended
the set, » included. Action: add an opening character to the four copies
and to the vectors, never to one engine.

## The typographic apostrophe and foreign opening quotes open a word (2026-12-22)

### decision-apostrophe-and-foreign-quotes-open-a-word

Decided by the maintainer on 2026-12-22, on the three OSes: a word-start trigger
also fires right after ’, as after the straight apostrophe, and after the other
languages' opening quotes, so d’oeuf becomes d’œuf. The set gains ‘ ’ ‚ „ ‹ › » 「 『
in the four copies of decision-guillemet-and-no-break-space-open-a-word. These
characters end no trigger. No shipped rule may damage a word that holds an
apostrophe (« aujourd’hui », « quelqu’un », "don’t", "it’s"): `intact_words` in
`catalogue_regression.cases.json` types each one with both apostrophes against
every catalogue file and all of them together. The maintainer added » and › the
same day: they open a quotation in Danish and in some German books, and a word
glued to a closing French » is rare. Action: before
shipping a word-start trigger that is the tail of a contraction (s, t, re, hui,
un), read that check; add a contraction to the list, never an exception to a rule.

## The date hotstrings are recommended on (2026-12-21)

Decided by the maintainer on 2026-12-21, after a Windows report that
« Hotstrings dynamiques » stayed unchecked after « Restaurer les valeurs
conseillées »: the three date families (`hotstrings.dynamic.date`,
`.date_fr`, `.date_long_fr`) are recommended on, on every OS. The personal
information, the IBAN, phone and social security prefixes and the
programmable hotstrings stay recommended off. Their default stays off (a
feature's neutral default). A category row is still ticked only while one of
its hotstrings is active, never « checked (0) » (2026-11-25), so the row now
reads ticked after a restore; `test-hotstrings-restore-recommended-ticks.cjs`
pins which categories a restore leaves unchecked (only the English magic key).

## Every external command is named by its absolute path (2026-12-20)

### decision-absolute-command-paths

Decided by the maintainer on 2026-12-20, on all three OSes, after a field
report from a Mac whose `ls` is an eza-style replacement and whose PATH can
hold Homebrew coreutils named `ls`, `rm` or `find`: a user's alias or PATH
remap must never change what Ergopti runs. Every process the drivers,
helper scripts and installers start names its program by an absolute path:
`/bin/ls`, `/bin/rm`, `/usr/bin/find`, `/usr/bin/defaults`,
`/usr/bin/plutil`, `/usr/sbin/lsof` on macOS; a `%SystemRoot%\System32`
path (`ShellRunner_SystemProgramCommand` in AHK, `$env:SystemRoot` in
PowerShell) on Windows; on Linux, the path the trusted resolver answers
(below). That covers
`hs.task.new` executables, the first word of every command an `io.popen`,
`os.execute` or `hs.execute` shell runs, the argv of the Python scripts the
Lua embeds (`subprocess`/`run_child` lists), AHK `Run`/`RunWait` and
WScript.Shell commands, PowerShell `Start-Process` and `&`, and Swift
`Process` executables. No command runs through a login or interactive
shell (`sh`/`bash`/`zsh` with `-l`, `-i` or `--login`): a profile would
load the user's aliases and PATH; user actions and workflow shell steps run
`/bin/sh -c`, and their READMEs tell users to name programs by absolute
paths. A Terminal window a user action opens is the user's own shell and
stays so.

Two guards enforce it. `node tools/test/test-absolute-command-paths.cjs`
(`npm run test:absolute-command-paths`, an always-run check) reads the
sources. The macOS and Linux Lua runners install
`common/tests/lua/core/runner_poisoned_path.lua`, which runs every shell
command a production source starts through `io.popen` or `os.execute` with
poisoned fakes of `ls`, `rm`, `find`, `defaults`, `plutil`, `grep` and the
other common programs first on PATH; a fake records its call and exits 97,
and the run fails naming it. `tools/test/test-poisoned-path-runner.cjs`
proves that mechanism. The AHK runner has no such poison yet: Windows
programs resolve through `ShellRunner_SystemProgramCommand`, and the static
gate covers its `Run` calls. Its
`absolute-command-paths-allowlist.json` holds `entries` (only what truly
cannot be absolute, each with its reason, such as Git for Windows in the
source-run crash worker) and `pending`: files whose conversion is a later
pass, each with its exact count of findings, so a new bare name fails and a
fixed one must lower the count. Every pending reason is open work, not an
exception: shipped shell scripts whose Lua tests or XCTests inject fakes
through PATH (moving them means a path-rewriting test seam, the precedent
being the App Cloner test that rewrites `/usr/libexec/PlistBuddy` in a
script copy), and the Linux installer scripts, which run before the
daemon's resolver can load.

Linux shell texts kept in module-level constants or tables write each
program as `@{name}`, and the use site passes them through
`SystemCommands.fill`: the constant stays readable, nothing is looked up at
load, and an absent program becomes a path under `ABSENT_DIR`, so the shell
answers 127 and an `a || b` cascade goes on as it did for a bare name. The
owned process adapter resolves a bare argv[0] itself, because libuv searches
PATH for one. The gate follows every form a program reaches a launch
through (`tools/test/lib/linux-bare-programs.cjs`) and proves each on a
planted source.

Linux (maintainer decision 2026-12-20): NixOS has no `/usr/bin` or `/bin`
tools and its wrapper puts `/nix/store` folders on PATH, so a `/usr/bin`
literal is not safe there. The driver names every program through
`core/process/engine/system_commands.lua`: `path(name)` looks the name up
once in `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin`,
`/run/current-system/sw/bin`, `/run/wrappers/bin` and the `/nix/store`
folders those resolve to, takes only a regular executable that is
root-owned and not group- or other-writable in a root-owned folder, never
reads the user's PATH for the lookup, and logs an error and stops the
caller when no trusted copy exists. A trusted folder's link may resolve
into `/usr/lib`, `/usr/lib64` or `/usr/libexec` (Ubuntu's Rust coreutils
link `/usr/bin/mkdir` to `/usr/lib/cargo/bin/coreutils/mkdir`, which made
every real command of the hosted runner fail on 2026-12-21); there every
folder from the file's own up to `/` must pass the same ownership check. Inside a Flatpak sandbox
(`/.flatpak-info` present, maintainer decision 2026-12-21) ownership proves
nothing, since the runtime and the application are read-only bind mounts
the sandbox remaps: the resolver then searches `/app/bin` and `/usr/bin`,
keeps a resolved file only under `/app` or `/usr`, on a mount that
`/proc/self/mountinfo` reports `ro`, executable and not group- or
other-writable, and logs at init which rule admits programs.
`ShellRunner.has_command` answers through the same resolver, so a menu
never offers a tool that `path()` then refuses. The daemon's entry, each
worker and each child Lua process own its single `init`. Unit tests get a
double whose `path()` answers `/usr/bin/<name>` and whose `has()` answers
from the host's own trusted lookup; `helpers.with_available_programs`
declares which programs a fixture has, and a fixture that runs a private
stand-in swaps that one answer for its name instead of prepending a
folder to PATH. The double answers `notify-send` with the test sentinel
(`tests/support/notify_send_guard.lua`), since the resolver would never
find a sentinel that only PATH holds.

Action: name a new command by its absolute path (on Linux, through the
resolver); never add a bare name, a `-l` shell or a PATH-extending
`export PATH=...:$PATH` line; a test that needs a fake rewrites the absolute
path in a copy, or swaps the resolver's answer, instead of prepending a
folder to PATH.

## The repository is split into apps and packages (2026-12-17)

Decided by the maintainer on 2026-12-17; it replaces the `src/<product>`
target and batches M4 to M7 of the restructure plan, and keeps what is done
(manifest, mover, rename drill, M1 to M3). The root holds `apps/`
(the app, named by its slug, with `src/{common,windows,macos,linux}/`; `lab`, which
assembles editor, keyviz, analyzer, optimizer and generator; `site`;
`video`), `packages/`, `manifest/`, `tools/` and `docs/`; `src/`, `static/`
and `video/` leave the root. `packages/` has four group folders: `layout/`
(`format`, the Ergopti source format: a keylayout with tap-holds,
hotstrings, magic and repeat keys; `layouts`; `generator`; `editor`;
`keyviz`, the SVG keyboard display, name settled), `analysis/` (`corpus`,
`analyzer`, `optimizer`), `features/` (`hotstrings`, `shortcuts`,
`workflows`, `tapholds`, `gestures`, `actions`) and `services/` (`metrics`, `ai`,
`updater`, `i18n`, the last holding locale mechanics only). The tree is in
[restructure plan section 9](../plans/restructure-by-product.md). Action:
place new code in this tree; never recreate `src/<product>` folders.

## Feature data lives in a nested catalog package (2026-12-17)

Decided by the maintainer on 2026-12-17, the final shape after two
corrections that day (it replaces a `core/` plus platform folders shape and
a separate `hotstrings-catalog` module). A module keeps its code under
`src/{common,windows,macos,linux,web}/`, beside `tests/`, `package.json` and
`README.md`. A feature with hand-edited data keeps it in a nested
`catalog/` package inside the feature folder, with its own `package.json`
and published separately: `packages/features/hotstrings/catalog/`
(`@ergopti/hotstrings-catalog`: `languages/{common,french,english}/`, where
`common` holds what is valid in every language such as symbols, arrows and
emojis; `categories.json` with categories and defaults; `locales/` with the
category names and descriptions shown in menus; `README.md`), while
`src/` is `@ergopti/hotstrings`, the engine. The same holds for
`shortcuts/catalog/` (`@ergopti/shortcuts-catalog`), `workflows/catalog/`
(`@ergopti/workflows-catalog`) and `actions/catalog/`. A catalog is usable
without its engine (exports to espanso or AutoHotkey later); the engine
reads its catalog, never the reverse, and a gate enforces it. `corpus` and
`layouts` stay full modules because several modules share their data
(`corpus/languages/{french,english}/`; `packages/layout/layouts/` holds the
layout folders directly: `ergopti/` and its variants). Other hand-edited
data gets one explicitly named folder (`keyviz/geometries/`). A feature
becomes a package only when it has its own engine reusable outside the
app; settings and views (Debug, Settings, Language, About, Pause) stay in
the app. Action: add a French hotstring to
`packages/features/hotstrings/catalog/languages/french/`; never nest
hand-edited data under `src/`, never make a catalog import its engine.

## One universal module template, mutation-tested at 100 % (2026-12-18)

Decided by the maintainer on 2026-12-18: every package and app follows
`<module>/{catalog/{common,languages/<lang>,platforms/<os>}/ with
defaults.toml, schema/, locales/, src/{common,windows,macos,linux,web}/,
tests/, module.json, package.json, CHANGELOG.md, README.md}`, using only
the folders it needs and never inventing others. `src/common/` is pure (no
OS call); each `src/<os>/` may hold its own `locales/`. Tests are flat:
`tests/{common,windows,macos,linux,web}/{unit,integration,e2e}/`, with no
`cases/` folder; `tests/common/` tests `src/common/`, and a table shared
across the AutoHotkey, Lua and JavaScript implementations (input to
expected) is a `*.cases.json` file in `tests/common/unit/`, read from there
by each platform's unit tests.
Apps follow it too: `apps/<app>/catalog/` holds the menus (today's
`menu.toml`) and the defaults. Gates refuse an unknown root folder, check
`src/common` purity (the macOS OS-API purity ledger, generalized), read the
OS parity and the written reason for each gap from `module.json`, require
the `*.cases.json` tables on every platform and the entry points `src/common/index`
and `src/<os>/index`, and keep generated files in `_generated/`;
`npm run new:module` scaffolds it. Each module has a mutation config at its
root and needs a 100 % score, with an in-house mutator for Lua and
AutoHotkey beside Stryker, starting with `hotstrings`, `tapholds`,
`updater` and `actions`. One name only for what is shared, `common`
(`src/common/`, `catalog/common/`, `tests/common/`,
`apps/<app>/src/common/`), never `core` (correction the same day).
Action: create a module only through the scaffold, add no root folder
outside the template, and never name a shared folder `core`.

## Engineering platform: affected-only CI first (2026-12-18)

Decided by the maintainer on 2026-12-18, eleven items: (1) a monorepo task
runner with a dependency graph and a cache (Turborepo or Nx) so local runs
and CI run only affected modules, URGENT and the top priority right after
the prerelease (« 2 h of CI each time is untenable »); (2) Changesets for
per-package versions and changelogs, CI publishing to npm and PyPI, the
commit scope enforced as the module name; (3) published types and
breaking-change detection forcing a major bump; (4) versioned formats
(source format, metrics journal, catalogs) with written migration rules;
(5) a generated `docs/architecture.svg` and a gate refusing cycles and
forbidden edges; (6) one pinned toolchain file (mise: Node, Python, Lua,
LuaJIT) and `npm run doctor` for host prerequisites (the `python3` Store
stub, `pwsh`, symlink rights); (7) shared lint, format and TypeScript
configuration at the root, extended by modules; (8) a docs site at
ergopti.fr/docs generated from READMEs and how-tos; (9) npm provenance, an
SBOM per release, Dependabot grouped per module, the OpenSSF Scorecard
badge; (10) issue and PR templates with module labels, good-first-issue,
CODEOWNERS; (11) a checked deprecation policy (warn for at least one major
before removal). Items 1, 2, 6 and 7 come first. The commit scope is one entry of a closed
list: exactly the modules, derived from the `module.json` files, plus a
minimal explicit set of root scopes (`ci`, `repo`, `docs`, `deps`,
`release`); the commit-msg hook and CI refuse any other; several scopes may
be comma-separated (`feat(ci,docs,hotstrings): …`), each from the list, at
most 3, in alphabetical order, while commits stay atomic; and the same source generates the
commitlint configuration and the VS Code and Zed scope lists. Action:
start with the affected-only task runner once the prerelease is out; never
keep a scope list by hand.

## A string lives beside the code that shows it (2026-12-17)

Decided by the maintainer on 2026-12-17: shared UI strings go to
`locales/` at the module root, platform-only strings to
`src/<platform>/locales/`, and a large
module splits its locales by feature; apps merge the small files at
runtime. The global gates keep key parity across the 21 locales, no typed
product names and French punctuation, and a new gate refuses one string in
two folders. Action: add a string to the folder of its caller, never to a
central catalogue.

## Packages expose one entry and never depend on apps (2026-12-17)

Decided by the maintainer on 2026-12-17: a package exposes only its public
entry, published under a flat name `@ergopti/<name>` whatever its group
folder. Gates refuse an app that reaches into package internals and a
package that depends on an app. The root npm workspaces declare `apps/*`
and `packages/**`; Python parts may offer pip extras. Packages are
published by CI to npm and PyPI with trusted publishing (OIDC, no stored
token), with per-package versions, changelogs and a stable public API; the
maintainer creates the npm organization and the PyPI projects and
confirmed that these accounts and the package release CI are important.
Action:
import a package by its name, never by a relative path into it.

## OS actions are one package with native actions per OS (2026-12-17)

Decided by the maintainer on 2026-12-17: `packages/features/actions`
(`@ergopti/actions`) is the catalogue of OS actions the app can trigger
(brightness, volume, media, scrolling, window management, …). The
catalogue sits in the nested `catalog/` package; `src/common/` holds the
shared action ids and schema, `src/windows/`, `src/macos/` and `src/linux/` the
implementations. The goal is as many actions as possible, each OS exposing
its native ones (every action of the macOS Shortcuts app, the equivalent
Windows and Linux sources). Today's `common/shortcuts/data/actions/` moves
there. Beyond OS actions, an action can send a key, a key combination, a
text, run a workflow, emit a gesture, open an app, URL or file, run a script
or command, or chain actions; one action model (`src/common/` schema and ids)
serves every binding: shortcuts, tap-holds, gestures, the magic key,
hotstrings and menus. Action: add a new action to this catalogue, not to a
driver, and bind through this model only.

## One README per module and a short root README (2026-12-17)

Decided by the maintainer on 2026-12-17: every app and package has its own
English README; the root `README.md` is short, professional and in English,
links each module and app README by audience, and carries badges (CI
status, latest release, npm and PyPI, license). Long content lives in the
module READMEs and `docs/`. Action: do not grow the root README again.

## Module moves: one per green batch, keyviz first (2026-12-17)

Decided by the maintainer on 2026-12-17: after the dev prerelease, one
module moves per green batch, each first proven movable by the rename
drill, in this order: `keyviz`, `metrics` (an external consumer needs it),
`corpus`, `layout/format` with `layouts` and `generator`, `analysis`,
`features`, `services`, then the apps `site`, `lab` and the app itself (the
largest, with its current root). Action: do not batch two modules in
one move or reorder without the maintainer.

## The keyboard viewer is the package `@ergopti/keyviz` (2026-12-17)

Decided by the maintainer on 2026-12-17: the keyboard display the site, Ergopti
Lab and the app WebViews share is one self-contained package named
`@ergopti/keyviz`, in `packages/layout/keyviz` (paths manifest anchor
`keyviz`), an npm workspace of the root `package.json`. Its only layout input is a
`.keylayout`; geometries are data inside it. Consumers import it by package
name only, never a file inside it, and it imports nothing of the repository.
Every other top-level part follows the same `@ergopti/<part>` naming when it
becomes importable (Python parts as pip extras). Action: never call it
keyboard-view or add a second keyboard renderer; extend the package.

## Updaters offer the newest release that carries their own files (2026-12-15)

Decided by the maintainer on 2026-12-15, after v1.1.6-dev.1 to .3 were
published by hand with the Windows executables only: fast single-OS
prereleases are a feature. Each updater offers the newest release of its
channel that holds its own platform's files and skips the newer ones, logged
at info level, never as a warning or error. The rule is
`pick_latest_with(tags, id, carries)` in `packages/services/updater/src/common/engine/channels.lua`
and `UpdateChannels_PickLatestWith` in `packages/services/updater/src/windows/engine/channels.ahk`,
both replaying `packages/services/updater/tests/common/unit/platform_pick_vectors.json`.
Linux's predicate is the bundle or the AppImage by name, macOS's the archives
of `release_install.macos_archives`, Windows's the bundle executable. A feed
list names no assets, so it keeps the channel's newest tag. A release that
carries the file but not its checksum is still a `no_asset` failure. Action:
never make a missing-platform release an error again; give a new artifact
kind to its driver's predicate.

## Every feature is tested under every class of OS layout (2026-12-14)

Decided by the maintainer on 2026-12-14, after a tester on Windows AZERTY had
LAlt held as AltGr leave Ctrl stuck and the AltGr Tab tap dead (fixed in
0c75d1cd02) while the maintainer's Kana Ergopti layout hid both: every driver
feature is tested under every class of OS keyboard layout, with as many tests
as reasonable. The classes live in one data file,
`common/tests/fixtures/os_layout_classes.json` (AZERTY, QWERTY
US, US-International, QWERTZ, BÉPO, Ergopti Kana and AltGr builds), one entry
per class, with per-OS identifiers. Windows runs it as the `layout-matrix`
unit category (`tests/unit/layout_matrix/`) with a feature x layout table in
the job summary; the macOS and Linux plans are in TODO-tests-macos.md and
TODO-tests-linux.md. Action: a new feature that depends on the layout adds a
`LM_Register` case, a new layout adds one entry to the data file.

## Product names: Ergopti, Ergoptia, Ergopti Lab (2026-12-14)

Decided by the maintainer on 2026-12-14, after a first choice the same day
(app « Ergopti », layout « Ergopti FR », « Ergopti Studio ») was reopened:

- **Ergopti** stays the keyboard layout, with its variant **Ergopti+**; the
  layout is not renamed.
- **Ergoptia** names the application on every OS (formerly Ergopti+ /
  ErgoptiPlus): ergonomics, optimization and IA in one word. One word, so
  nobody has to guess a space or a hyphen.
- **Ergopti Lab** names the layout editor, analyzer and installer (formerly
  Ergopti Studio), one tool for the three jobs. Its URL is `/lab` and its site
  menu label is « Lab ».
- Identifiers use the reverse-DNS root `fr.ergopti`; everything stays on
  ergopti.fr and in the `ergopti` repository.
- Phase 0 of `docs/plans/rename-ergopti-products.md` comes first: one source of
  truth for every product name and identifier, a test refusing stray
  literals, and a one-command rename, so a later rename is a one-line change.

## The Ergoptia rename ships in 1.2.0 with an alias window (2026-12-14)

Decided by the maintainer on 2026-12-14 with the names above (plan
`docs/plans/rename-ergopti-products.md` section 3.7): 1.2.0 renames the
application to « Ergoptia » and the tool to « Ergopti Lab » in one release.
The layout and its variant keep their names, so a text naming the layout
variant (its configuration value, its ★ key, its hotstring typing) keeps the
variant's name; only a text naming the application moves. Identifiers move to
`fr.ergopti`. Each release asset is also published under its 1.1.x name until
two stable releases after 1.2.0 have shipped and 2027-02-12 has passed (D7,
D8), so a 1.1.x updater still finds, authenticates and installs it, and the
new build renames itself at first start. The daily logs of the former name are
deleted by the retention sweep (`[logs.files] retired_prefixes`, D9). No user
configuration key or value names the application, so no config migration step
exists for the rename (D6 applies to nothing).

## One user folder name: « Ergopti » everywhere (2026-12-14)

Decided by the maintainer on 2026-12-14 after his Mac showed both
`~/Library/Application Support/Ergopti` and `…/ErgoptiPlus`: every user-level
folder Ergopti writes is named from the one app_dirs constant (`Ergopti` on
macOS and Windows, `ergopti` under XDG on Linux), never side by side with an
older name. The configuration stays in `~/.config/ergopti` on macOS (as on
Linux), and a `ConfigDirPath` override in paths.toml is the user's and is never
moved; Windows keeps `%LOCALAPPDATA%\Ergopti\config`. Mechanism: the macOS
legacy folder migration empties every entry of the old user support folder
into the Ergopti root (a taken name goes to `before-folder-migration/` with a
warning, so no two live copies remain) and removes it; the one entry left is
the owned Karabiner runtime's per-user `karabiner` home while
`[owned_runtime.macos] folder_name` still names the old folder, because the
pinned runtime artifact compiles that path. When the rebuilt runtime names the
Ergopti root, that entry moves by itself, the cask zap drops the extra folder,
and `tools/test/test-legacy-folder-names.cjs` starts refusing every user-level
old spelling. The system folder `/Library/Application Support/<owned folder>`
is renamed separately with that runtime rebuild.

## Every app-owned folder takes the application's name (2026-12-16)

Decided by the maintainer on 2026-12-16, replacing the folder name of « One
user folder name » above (shipped in 1.2.1 with the macOS application and
runtime rename): every folder the application owns is named after the
application on the three OS, never after the layout. The layout's files and
ids keep the layout's name. Mechanism: `app_dirs.toml` holds no folder
literal; `[app]` names the `manifest/products.json` fields (`file_stem` on
macOS and Windows, `folder` under every XDG base on Linux) that
`tools/codegen/app/codegen-app-dirs.cjs` and every reader resolve. The
single-name folders of the builds up to 1.2.0 are one `folder_only` entry of
`app.former` (kept out of the product-name spellings). Action: never spell an
app folder; read the generated helpers.

## The folder migration follows `app.former`; a refused move stops the start (2026-12-16)

Decided by the maintainer on 2026-12-16 with the entry above: each driver's
legacy folder migration moves every former folder name
(`tools/lib/product/products.cjs` `formerFolders`, generated as
`migration.former_macos`, `former_linux` and `AppDirsMigrationFormerFolderNames`),
newest first, in every place the application keeps a folder, so a name two
old folders hold keeps the newer data and the older entry goes to
`before-folder-migration/`. Only folders at their defaults move; a custom
`ConfigDirPath` stays. A refused move (`rename_failed`,
`parent_unavailable`, `list_failed`, `restore_failed`, `refused`: the shared
core's `failures`) stops the start with the localized
`startup.folder_migration_failed` message; a taken backup slot stays a logged
warning (decided by the agent, to review: the coordinator's choice under the
maintainer's carte blanche). Action: a new old location is a new `{app}`
segment of `app_dirs.toml`, never a list of old names.

## A custom logs folder named after an old folder is the user's (2026-12-16)

Decided by the agent, to review (coordinator, under the maintainer's carte
blanche): a `LogsDirPath` whose last name is a current or former application
folder name is used as it is, never given a second application folder inside
it and never renamed by the migration (the custom-logs rename of 2026-11-11 is
retired). Mechanism: `is_app_folder_name` of the macOS and Linux path owners,
`LoggerResolveLogsDir` on Windows, `isApplicationFolder` of the macOS
launcher, all reading the former names.

## A rename of the application is one manifest change (2026-12-16)

Decided by the maintainer on 2026-12-16: if the application's name changes
again, it changes everywhere from one value of `manifest/products.json`.
Mechanism: code and tests derive the name from the generated helpers of each
language; the few files that must spell it (Markdown, helpers shipped without
the generated files, shared corpora, the Windows `#Include` resolved at load
time) are the manifest's `literal_holders`, which
`tools/maintainer/rename-product.cjs` rewrites and then regenerates; old names
go to `former`, which the folder migration reads. The product rename drill
(`tools/ci/drills/rename-drill.cjs --product`, the Rename drill workflow)
renames the application to a dummy name in a scratch copy and runs the
product gates and the folder-migration tests of the three OS there; it must
pass with no other edit. Markdown and the shipped helpers kept the real name
« literal » (decided by the agent, to review: users read those files), with
their product-name baseline raised once in that change. Action: a file that
must spell the name joins `literal_holders`; every other file derives it.

## App Cloner profiles and shortcuts move with the folders (2026-12-17)

Decided by the maintainer on 2026-12-17, replacing the agent's choice of
2026-12-16 to leave the clone profiles in the old data folder: the folder
migration of Windows and Linux also moves every App Cloner profile into the
current application folder and rewrites each clone's shortcut (the Windows
`.lnk`, the Linux `.desktop` entry and its launcher) to the moved profile, so
no old folder is left. A shortcut that cannot be rewritten keeps its clone's
profile where it is and shows a localized warning; it does not stop the start.

## The storage registry key takes the application's name (2026-12-17)

Decided by the maintainer on 2026-12-17: the Windows storage key
`HKCU\Software\<application folder>\Storage` is named from the products
manifest like the folders. At start, each former key is copied once into the
current one (a value already there is kept), verified, then deleted; a copy
that fails stops the start like a refused folder move.

## Rename migrations are permanent infrastructure (2026-12-17)

Decided by the maintainer on 2026-12-17: the folder, App Cloner and registry
migrations are kept for good, so a later rename reuses them. They are driven
only by `products.json` `current` and `former` (any number of former names,
newest first) and spell no application name; they have no removal date (only
the published old asset names have a removal window, D8). The product rename
drill renames to a dummy name, so `former` gains the current name and the
migration tests move its folders to the dummy one. Action: never add a
hard-coded old name or a « remove after » plan to a migration; add the new
location to the generated tables instead.

## User texts never name the runtime a driver is built on (2026-12-21)

Decided by the maintainer on 2026-12-21 (« retirer toute mention à
AutoHotkey et à Hammerspoon pour vraiment tout mettre sous la forme »
de l'application): a menu, dialog, notification or reason names the
application, never AutoHotkey or Hammerspoon. Mechanism: locale values write
`{@app}`, or the OS name where a reason compares the drivers;
`tools/test/test-user-facing-runtime-names.cjs` refuses any other locale value
or menu literal naming a runtime, outside a reasoned allowlist (another
AutoHotkey program the user runs, a System Settings entry the user must find);
Windows registers the application's AppUserModelID
(`platform/system/app_identity.ahk`) and the macOS build names the application
in the embedded engine's property lists (`tools/build/macos/macos-engine-names.cjs`).
Developer texts (logs, comments, identifiers, diagnostics' runtime version)
keep the runtime names. The website's comparison column and platform badges
were left for the maintainer. Action: a new user text names `{@app}`; a name
the user needs goes to the allowlist with its reason.

## Product names are placeholders, never typed in a translation (2026-12-17)

Decided by the maintainer on 2026-12-17 (« un nom ne se traduit pas »): a
locale value names a product with a placeholder, `{@app}` (the application),
`{@app_file}` (its file stem, for `{@app_file}.app`), `{@layout}`
(the layout), `{@layout_plus}` (its variant) or `{@lab}` (the editor), defined in
`manifest/products.json` `text_placeholders` and projected into every language
by `tools/codegen/app/codegen-identifiers.cjs`. Every catalogue reader fills them
at load: the shared Lua core (`common/core/i18n/engine/product_names.lua`),
AutoHotkey (`windows/core/i18n/engine/product_names.ahk`), the web pages
(`common/ui/i18n.js`, after `_generated/identifiers.js`), the Swift launcher,
App Cloner's Python and AppleScript, Encryptor's AppleScript (through
`ergopti_product_fill` of `identifiers.sh`) and the Node codegens
(`tools/lib/product/products.cjs` `fillCatalogue`). Window titles and dialogs built in
code read the generated names (`Identifiers.ProductNames`,
`identifiers.product_names`). `tools/test/test-i18n-product-placeholders.cjs`
refuses a typed name in a locale, an unknown placeholder, a reader that does
not fill and a user-facing call that types a name. The KWin script, the GNOME
Shell extension, the demo extension and the tray-header oracle spell the name
as `literal_holders`. Action: write a placeholder, never a name, in any
locale; a new reader calls its language's fill helper.

Decided by the agent, to review: a phrasing that depends on the name keeps
the form of today's name around the placeholder rather than typing it. French
elides before it (« d’{@app} », right for a name starting with a vowel),
Danish, Norwegian and Swedish add a genitive « s » (« {@layout}s »), German
and the Scandinavian languages hyphenate compounds (« {@layout}-Layout »), and
Korean particles follow today's final sound (« {@app}가 », « {@app}를 »; a
name ending in a consonant would need 이 and 을). A rename to a name with
another initial or final sound reviews these forms.

## The field test shortcut is named after the app (2026-12-20)

The macOS field run's Shortcuts shortcut is « <app display name> Field Test »,
never a typed product name, so an application rename covers it with no edit.
Its declarations (`diagnostics/data/field_run.json` and
`field_todo_coverage.json`) write `{@app} Field Test`; the macOS check derives
it from the generated product names, and `tools/dev/field-report/field-todo-summary.py`
fills the placeholder for the reports and the coverage docs on every OS.
`tools/test/test-field-test-shortcut-name.cjs` refuses a typed name. Action:
name a new user-made fixture after the app the same way.

## The video's best-of keeps the ★ default selection (2026-12-20)

The promotional video's best-of abbreviations
(`apps/video/src/common/scenes/ExtremeHotstrings.tsx`) are the ★ text
replacements the site's hotstrings section shows by default, read from the
same data (`prepare.mjs`); there is no hand-picked list. Action: change the
selection in the site data, never with a separate list for the video.

## Degraded but working hotstrings draw no status dot (2026-12-14)

Decided by the maintainer on 2026-12-14, replacing for this case the red dot
of « macOS unreadable AX focus, as Linux » (2026-11-25): a status dot on the
Hotstrings row reads as « hotstrings are broken », so it is drawn only when
they cannot expand. Hotstrings that still expand with less (the window mode
without the password-field check, metrics and AI cut there) draw no dot; their
explanatory row stays. Mechanism: macOS `hotstrings/ui/menu/status.lua` paints
`unreachable` only for its `NOT_WORKING` conditions (`taps_down`), the watch
still repaints on every condition change for the grayed `focus_unchecked` row;
Linux `component_status.report{ degraded = true }` (set by
`text_automation_status` for its `window` reasons) draws the top-of-tray row
without the dot, `closed` reasons stay red; Windows has no degraded
hotstrings condition and its Hotstrings title draws no dot (source pinned by
`test_top_level_drift_gate.ahk`). Action: a new feature condition that
leaves the feature working is a row without dot; red stays for a feature that
does not work (Tap-Holds runtime refused, typing taps down, hotstrings
withheld).

## The Windows driver runs without its AI runtime while the AI is off (2026-12-13)

Decided by the maintainer on 2026-12-13, from the parse split note
(`apps/ergoptia/docs/design/windows-ai-parse-split.md`):

- While the AI is off, the Windows driver loads a variant of its include graph
  without the AI runtime (about 280 ms of parse per start). Turning the AI on
  from that variant saves the switch and reloads the driver; the action gate's
  "no reload" promise ends with it.
- In that variant the IA and agent submenus keep their rows, grayed, as macOS
  shows them, rendered from a snapshot the full driver writes; the menu parity
  tests keep covering the full menus.
- Superseded on 2026-12-14: the compiled release ships one `ErgoptiPlus.exe`,
  which always holds the full AI graph. The second compiled variant (built,
  signed, released, updated and uninstalled beside it on 2026-12-13) was
  removed; the off variant stays for source runs only.

## A chosen layout without its copy emulates the shipped one; Ollama reasoning off by `think` alone (2026-12-12)

Decided by the maintainer on 2026-12-12, from the parity continuation
(EMU-02, AI-02):

- A layout chosen to emulate that the layout manager has not installed is
  emulated from the copy the app ships, on the three OS
  (`packages/layout/layouts/src/common/engine/emulation/settings.lua` `M.source`, Windows
  `KeylayoutEmulation_Boot`). A damaged installed copy is reported, never
  replaced, and the boot never downloads.
- An Ollama reasoning model is switched off by the request's `think` field
  only (`LLM_OllamaThink` and its Lua twins): no `/no_think` suffix in the
  prompt. Action: a new backend uses its API option, not a prompt directive.

## No Lua function is duplicated between macOS and Linux (2026-12-07)

Decided by the maintainer on 2026-12-07: the `macos+linux.lua_function`
count of `tools/audit/shared-literal-inventory.cjs` (100 that day, held by
`tools/test/shared-literal-inventory-ledger.json`) goes to 0 and stays
there. A function both Lua drivers carry lives once under
`apps/ergoptia/src/common/<feature>/engine/` and both drivers require it;
OS calls stay in the driver adapters and are injected into the shared
module. When the two copies genuinely differ per OS, the common part is
shared and the difference injected; a pair is never merged when its meaning
differs, and keeping one apart needs the maintainer's agreement. Renaming a
copy so the lexical detector stops matching it is not a deduplication.

## The Encryptor container is authenticated (2026-12-07)

Decided by the maintainer on 2026-12-07, after a flaky Encryptor test showed
that about one wrong password in 256 passed AES-CBC's padding check and
replaced the user's file with garbage: on the three OS a new `.enc` file is
the tagged container of `apps/ergoptia/docs/security/encryptor_format.md`
(header `ErgoptiEnc` v2, OpenSSL's `enc` envelope, HMAC-SHA256 over both, tag
key HKDF-Expand of the PBKDF2 output). The tag is checked before any output is
published, so a wrong password is always refused. Encrypt-then-MAC over CBC,
not AES-GCM: `openssl enc` has no AEAD mode and macOS has only its system
LibreSSL command line.

A file in the former bare envelope is user data and still decrypts, but its
result never replaces an existing file (refusal
`apps.encryptor.err_legacy_keeps_destination`): its padding cannot tell a
wrong password from a right one. Encrypting the file again writes the current
container. There is no migration of existing files. Regressions
`encryptor-wrong-password-always-refused`, `encryptor-legacy-keeps-destination`.

## The corpus moves without a mirror (2026-12-16)

The 44 MB corpus (now `packages/analysis/corpus`) moved with no copy at the old
`static/corpus` (a mirror would double it in every clone). The site keeps every
old URL through the public map entry `corpus` of `manifest/paths.json`; the apps
download a Studio corpus text below the parent of the manifest's `corpus`
folder, so apps released before the move lose the typed corpus texts. Do not
add a mirror back.

The corpus's inside moved to the module template on 2026-12-19 (texts and
frequency lists under `catalog/languages/<language>/`, registers and code texts
under `catalog/common/`, the conversion script under `src/common/`). The site
still serves every former inner URL (`corpus/original/fr/…`,
`corpus/frequency/…`, `corpus/register.json`, `corpus/conversion_corpus.py`)
through public map entries with a `path` (a `*` segment for the language),
checked by `tools/test/test-site-public-map.cjs` against
`tools/test/fixtures/corpus-former-urls.json`. Keep those entries when the
corpus changes again.

## Dictionary autocorrection and completion (2026-12-06)

Asked by the maintainer on 2026-12-06: a deterministic, offline dictionary
layer under the hotstrings and the AI, on the three OS. The choices are the
agent's, to review by the maintainer (`apps/ergoptia/docs/design/dictionary-autocorrect.md`):

- Sources: Lexique 4.10 for French, 12dicts 2of12inf ranked by OpenSubtitles
  2018 for English, both shipped as CC-BY-SA-4.0 adapted files. The Hunspell
  dictionaries were set aside: no frequencies, and affix rules the AutoHotkey
  driver would have to expand. German, Spanish and Italian wait for a curated
  word list.
- The correction is on by default since 2026-12-30, on the computers as on the
  phones, in the languages of the computer (`languages = ["system"]`), and only once
  their words are there; the completion stays off. A language the computer has and
  no release has words for is silent. A written choice always wins. A word of any language typed in the
  window in front is never corrected, and a typed language without a dictionary
  turns autocorrection off in that window.
- Lowest priority: a hotstring, a hotstring preview and an AI prediction all
  win. One edit at most, accent restoration first, a ten-fold frequency margin
  or nothing. Completion uses the prediction tooltip and its Tab.
- Never in secure fields, terminals, code editors (`excluded_apps.json`) or the
  applications of `hotstrings.dictionary.disabled_apps`.

## Hotstring sections keep their catalogue order (2026-12-06)

Decided by the maintainer on 2026-12-06: the tray no longer lets a user
reorder the sections of a hotstring category (the « Ordre des sections »
submenu with Monter, Descendre and Revenir au défaut, saved under
`[hotstrings.order_overrides]`). It added code on three drivers for no
value. Every driver now shows the sections in the order their catalogue file
declares (its `sections_order` array, the source order), and config v26
deletes any saved `[hotstrings.order_overrides]` table on every OS. Section
and file priority is a separate feature and is unchanged. Do not bring the
reordering back, as a menu, a setting or an editor control.

## The prefix trigger index is built after ready (2026-12-04)

Decided by the maintainer on 2026-12-04: the Windows boot builds the prefix
watcher's trigger index (`HotstringPrefixWatcherRebuildIndex`) from a one-shot
timer armed after « Driver fully initialised — ready », no longer before it.
The index feeds near-miss analytics and catalogue diagnostics only: expansion
and the preview row (`HSE_PreviewNextDecision`) never read it, so a keystroke
typed before it exists is expanded and previewed exactly as before. It cost
about 250 ms of the boot's critical path on the maintainer's configuration.
`test_ready_contract.ahk` and `test_boot_deferred_tasks.ahk` pin the new
order; do not move the build back before ready.

## The update channel rows carry no pre-release aside (2026-12-03)

Decided by the maintainer on 2026-12-03: « Canal de mise à jour : Dev » and
« Canal dev », never « (préversions moins testées) » or « (préversions) »,
in any locale. The aside made the row and its submenu too long and said
nothing the channel name does not. The WCAG 3.3.5 tray review
(`docs/audits/accessibility/tray-settings-help-review.json`) therefore
counts the row as self-explained; do not put the aside back to satisfy it.

## Hotstring collisions: masks everywhere, priority before length (2026-12-04)

Decided by the maintainer on 2026-12-04, for Windows, macOS, Linux and the
Studio port:

- An identity rule (output equal to the trigger) is a mask on every OS: it wins
  with no edit and blocks shorter rules, as Windows always did.
- Order of priority and length: replaced on 2026-12-24, below.

## Overlapping hotstrings: the longer one wins (2026-12-24)

Decided by the maintainer on 2026-12-24, for Windows, macOS, Linux and the web
engines, in place of « priority first » (2026-12-04):

- When two hotstrings cover the same letters (`ab` and `ab` with a space), the
  longer trigger wins, whatever the priorities. Priority decides between equal
  lengths, then group order, then registration order.
- The short one fires at once, so nothing is lost when no key follows. When the
  longer one completes on the letters typed, it takes back what the short one
  wrote. Nothing depends on the typing speed.
- A Backspace, a click, an arrow or a change of window ends the longer one's
  chance. Only a result that cannot be taken back (an action, a pressed key)
  waits for the next key instead. Mechanisms: `text-input-and-config.md`,
  `project-hotstring-collision-order`.

## Studio: shortcut typing models the cascade, magic tables stand alone (2026-11-26)

Decided by the maintainer on 2026-11-26, built the same day:

- « Frappe avec les raccourcis Ergopti+ » models the engine's cascade
  (`hotstrings.cascade_max_arrows`, one net edit, same-rule guard, `final_result`
  ends it) and the collision priority tiers (individual > section > file > source
  tier, `priority.json`), as `matcher/init.lua` does, in
  `packages/analysis/analyzer/src/common/shortcut_typing/shortcut_typing.js`
  (`packages/analysis/analyzer/docs/layout-analysis.md`, « Typed with the Ergopti+ shortcuts »).
  The user's own end characters and the cascade bound come from the host's
  `loadHotstrings()` answer, the catalogue's defaults otherwise. It runs in a
  Web Worker, on the page where none can start. Count the analyzed layout's
  presses instead of characters was not chosen: a keystroke stays one character.
- A layout's magic tables are independent of its keys (a table no key names is
  valid and kept; `addMagicTable` and `removeMagicTable` in the editor) and a
  magic rule or fallback may type a text of one to `context_keys.types_max`
  characters (`analysis_model.json`, the one source of the source validator, the
  analysis and the importers). The three drivers already typed any text; the
  Studio's analysis counts such a rule as one press of the key where its text
  follows its context (a Markov estimate from the trigram table for longer texts).
  `types_max` is 256, one registry value (a rule may type a whole phrase).

## Touches de jeu: held keys, a choice per game (2026-11-26)

Decided by the maintainer on 2026-11-26, for v1.0.10. Games read two channels:
a key identity for controls (a scan code, an evdev code, a macOS key code, or a
layout-dependent virtual key in Unreal-type games) and a character for chat.
Ergopti always types its character; « Touches de jeu » chooses the identity:
`layout.game_keys` = `physical` (default: the key keeps its physical place, WASD
stays WASD) or `letters` (the key that types the Ergopti letter on the system
layout), and `layout.game_keys_apps` (the manifest's first `map` type:
application identity, the executable on Windows, the bundle identifier on
macOS, the WM class or app_id on Linux, to a choice). An application listed
there is a game: its tap-holds are skipped on Windows (`_TapHoldGameSkips`)
and Linux (`tap_hold_manager.set_game`); macOS and the per-application
hotstring switch are open in TODO.md. Mechanisms, one source each:

- The route table and the held-key rule are
  `packages/layout/layouts/src/common/engine/emulation/game_keys.lua` and its Windows twin
  `packages/layout/layouts/src/windows/engine/keylayout/game_keys.ahk`, held together by
  `common/tests/corpus/layouts/game_keys_vectors.json`.
- Held keys in the emulation (the bug: Windows sent each emulated character as
  a `{Text}` Unicode packet, scan code 0, down and up at once; Linux typed a tap
  and forwarded no release): a character the system layout types with exactly
  the modifiers the hand holds goes out as that layout's key, down on the
  press, again on each repeat of the physical key, up on its release. Windows
  `GameKeys_TryHold` (`{vkXX down}`, or the split event `{vkXXscYYY down}` for
  `physical`, released by one Suspend-exempt `*SCxxx Up` hotkey per key, and
  by `GameKeys_ReleaseAll` on a pause); Linux the keyboard hook's `hold_code`
  receipt (the consumed press holds that key on the wire like a pass-through
  key, its up only while the forwarded-down record is still the one its down
  wrote, so a reset never owes a second up). Any other character keeps the
  text route.
- Per OS and mode: Windows emulation `letters` sends the system layout's key;
  `physical` sends the split event (physical scan code, the letter's VK:
  unproven, field check in TODO-tests-windows.md) or, in a game with the
  Ergopti system layout installed, switches that window to it and lets its
  keys through (`GameKeys_PassThrough`). Linux emulation `letters` holds the
  session layout's key; `physical` in a game switches the session to the
  installed Ergopti XKB layout while the game has the focus
  (`layouts/engine/game_keys_focus.lua`), and is grayed with
  `platform_reason.game_keys_physical_needs_installed_layout` without one.
  macOS keeps the physical key code (`physical`) or rewrites the down, repeat
  and up key codes to the input source's key of the character (`letters`),
  over the emulation and the installed layout (US positions there).
  `letters` over the installed layout on Windows and Linux is grayed with
  `platform_reason.game_keys_letters_needs_base_layout` (one code carries both
  channels; the emulation over a QWERTY or AZERTY layout is the way).
  Unreal-type games follow the letters on Windows and GameController games
  keep the physical place on macOS: a grayed note row under the checked
  choice.
- The menu: one `list` row `layout_game_keys` in the tuning section of
  « Dispositions et émulation » on the three OS (`menu.lua` `game_keys_rows`,
  Windows `_LAY_GameKeysRows`): the global choice as a single-choice group,
  then the application last in front with « Comme les autres applications »
  and the two choices.

Action: a new emitter of an emulated character goes through the held-key
primitive first; never send an emulated down without its release owner.

## Games: QWERTY game mode, Ergopti chat mode per chat key (2026-12-07)

Decided by the maintainer on 2026-12-07, answering the tester request of
2026-11-26 (switching Ergopti off and on to chat was not fluid). A game listed
in `layout.game_keys_apps` starts in game mode: plain QWERTY at the physical
places, Ergopti (remapping, emulation, hotstrings, magic and repeat keys,
dictionary, AI) off for that window, the window switched to a QWERTY layout of
the user's list where the system layout is not one. The game's chat key
(`layout.game_chat_keys`, else `layout.game_chat_default_keys`, default Enter),
passed through, switches to chat mode where Ergopti types; Enter (not
Shift+Enter) or Escape, passed through, and any focus change return to game
mode; AltGr + `layout.game_chat_resync_key` forces game mode back. The chat keys
are a sibling map of `game_keys_apps` (W3C codes of the physical-key registry,
QWERTY names), so the released per-game « physical »/« letters » values keep
their meaning. Design: [apps/ergoptia/docs/design/game-chat-mode.md](../../apps/ergoptia/docs/design/game-chat-mode.md);
machine `packages/layout/layouts/src/common/engine/emulation/game_chat.lua` and its twin
`packages/layout/layouts/src/windows/engine/keylayout/game_chat.ahk`, pinned by
`common/tests/corpus/layouts/game_chat_vectors.json`. Optional visual chat
detection through the screen vision service (phase 2, `layout.game_chat_vision`:
a reference image of the open chat box, matched in its region of the game
window at a capped rate, two looks in a row, the keys winning for a grace)
only corrects the mode, never replaces the chat key (a look would miss the
first keystrokes).

Action: never gate game mode with the global Suspend (it stops the local
servers and dozens of subsystems on every chat); each driver asks the shared
gates at its own chokepoints, and the window layout has one switching owner.

## Ergopti's own fields type like any other; only recording fields are raw (2026-11-25)

Decided by the maintainer on 2026-11-25: the layout emulation and the
hotstrings stay active in every Ergopti window and text field, so the user
types Ergopti or Ergopti+ everywhere. The one exception is a field that records
a trigger, a key or a shortcut (the hotstring editor's trigger field `e-trig`,
key-capture and shortcut fields): it receives the raw keys, with neither the
emulation nor the hotstrings. Mechanism: the trusted-UI capture gate is held
per field, only by recording fields; while it is held every consumer, the
emulation included, waits. Key-capture fields read the physical key through
the hook's position capture, before any consumer. Action: a new Ergopti text
field holds nothing; a new recording field holds the gate while focused.

## Layout to emulate: recent layouts, then « Others… » (2026-11-25)

Decided by the maintainer on 2026-11-25: « Dispositions et émulation ›
Disposition à émuler » stays one single-choice group with exactly one checked
row, applied live: « None » (the system layout types), then the layouts chosen
last, the one in force first even when another owner (the onboarding, a hand
edit) chose it, then a separator and « Autres… » (`menu.layout.emulation_others`),
which opens the emulation picker window (`common/ui/emulation_picker`, the
shared WebView of the small windows): every layout but « None », a search field
that ignores case and accents, arrows and Enter or a click to choose, Escape to
clear then cancel; its choice runs the same write as a row of the group.
Mechanisms, one source each:

- The recents are `layout.emulated_layout_recents` (absent by default, an
  outdated shape reads as none), most recent first, written in the same write
  as the selection (`layouts/engine/emulation/settings.lua` `choice_values` on
  macOS and Linux, `_LayMgrWeb_SelectionOperations` on Windows, so the menu,
  the picker and the layout manager all record it); « None » is never recorded. Their length is `emulation.recent_count` of
  `packages/layout/layouts/src/common/data/defaults.json` (3).
- The rows: `packages/layout/layouts/src/common/engine/emulation/recents.lua` and `menu.lua`
  (macOS, Linux), `packages/layout/layouts/src/windows/engine/keylayout/emulation_recents.ahk` and
  `layouts/ui/menu/layout.ahk`, held together by
  `common/tests/corpus/layouts/emulation_recents_vectors.json`; the separator
  and « Others… » are the manifest's `layout_emulation_others_commands`.
- The picker's page contract is `packages/layout/layouts/src/common/engine/emulation/picker_session.lua`
  (macOS `layouts/ui/emulation_picker.lua`, Linux `layouts/ui/emulation_picker.lua`)
  and its Windows twin `EmulationPickerSession` (`layouts/ui/emulation_picker.ahk`):
  only a choice it offered, for its own session token, is written.

Linux exports the group as dbusmenu radio items; the macOS menu bar
(`hs.menubar`) and the Windows tray (AutoHotkey `Menu`) have no radio item
style, so they draw the same single tick as a checkmark. Do not grow the
submenu back into the whole catalogue; a new emulatable layout appears in the
picker, and in the quick rows once chosen.

## The anti-sleep mode gains an optional auto-clicker (2026-11-25)

Answers to the auto-click questionnaire. The auto-clicker is integrated into
the existing Ctrl+M anti-sleep action (`sg_actions.activity_simulation`), with
no shortcut of its own: Ctrl+M still toggles the whole mode, and an
« Anti-veille » submenu switches its parts, keep awake (on by default) and
auto-click (off by default), persisted through the single defaults source
(`packages/features/shortcuts/catalog/common/auto_click_defaults.json`).

- Placement (2026-11-26, maintainer: « totalement nul » at the top level,
  answer « Dans Paramètres/Configuration »): the submenu is the `keep_awake`
  group of `configuration_menu`, under its own « Mise en veille » header after
  Accessibility, on the three OS; it is no longer a `top_level` row. Each
  driver's Configuration builder hangs the unchanged keep-awake rows there
  through a group builder; `test-menu-top-level-parity.cjs` refuses it back at
  the top level.

- Placement (2026-12-20, maintainer): the `keep_awake` group moved out of
  Configuration into the Shortcuts menu, beside the workflows editor, under
  « — Actions et automatisations — » (`menu.shortcuts.header_actions`) right
  after the switch, restore and clear; its submenu is unchanged and its label
  is « ☕ Anti-veille ». Each driver's Shortcuts builder now hangs it. Menu
  item references name `keep_awake_menu/<row>` and
  `shortcuts_menu/user_workflows_editor`, which the move kept, so no binding
  needed a migration. `test_shortcuts_actions_section.lua` (Linux), the
  `menu-actions-section` cases (macOS tray, Windows settings) pin it.
  The group stays live while Shortcuts is off (maintainer, 2026-12-20: it
  never depended on that switch): it declares `independent_of_category`,
  the data exemption from the category-off rule both renderers honor, and
  the `menu-category-independent` cases on the three OS hold it. Action: a
  row whose feature does not follow its menu's switch declares that field,
  never a driver special case; `test-menu-category-off-rule.cjs` pins the list.

- Library: a button image is added by drawing a rectangle on screen (the
  interactive capture flow) or by importing a PNG; a shared window lists the
  images with their tolerance, their switch and the allowed apps.
- Scope: allowed apps only, VS Code and VS Code Insiders by default (bundle id
  on macOS, executable on Windows, WM class on Linux), inside that window's
  bounds; an empty list allows every app (maintainer, 2026-12-09); never when the screen is locked, Ergopti is paused or a secure field
  has the focus (`packages/features/shortcuts/src/common/engine/keep_awake/auto_click_policy.lua`).
- Matching: deterministic normalized cross-correlation on grayscale with a
  tolerance per image (default 0.92), resized by the exact ratio of the
  screen's display scale to the one the image was captured at (the image entry's
  `capture_scale`, recorded when a button is drawn, maintainer "oui, fais-le",
  2026-12-01), the fixed factors 1, 0.5, 2, 1.25 and 1.5 only for an image of
  unknown capture scale (an imported file, an older image) or a scale outside
  `display_scales` of `auto_click_defaults.json`
  (`packages/features/shortcuts/src/common/engine/keep_awake/auto_click_matcher.lua`; Windows defaults
  to 125 %, also 150 %, so ratios such as 6/5 and 5/6 are not in the fixed list).
  Do not add the fixed list back after a miss at the known ratio: it costs five
  passes on every tick that finds nothing. The same corpus is replayed by every driver
  (`packages/features/shortcuts/tests/common/unit/keep_awake/`). Do not replace it by a learned or
  OCR-based detector: the maintainer chose a predictable tolerance.
- Text targets too (2026-11-25, later the same day): a target may be a
  caption (« Autoriser une fois », « Allow once » and variants) found by the
  OS's own OCR on the allowed window (Vision on macOS, Windows.Media.Ocr,
  tesseract on Linux as an optional dependency), compared without case,
  accents or spacing with an edit distance per target
  (`packages/features/shortcuts/src/common/engine/keep_awake/text_target.lua`), so a red theme still matches.
- Import: every common image format the OS decodes (PNG, JPEG, WebP, GIF's
  first frame, BMP, TIFF, HEIC where available) is converted to the library's
  PNG; anything else is refused with a translated message.
- Presets: the library persists; named presets hold the allowed apps, the
  targets and the keep-awake and auto-click switches. Starters are data
  (`packages/features/shortcuts/catalog/common/keep_awake_presets.json`): « Anti-veille simple »
  and « Acceptation auto + anti-veille (VS Code) » (Copilot captions,
  auto-click on), renamed from « Anti-veille dans VS Code » on 2026-11-26
  (maintainer) because it also auto-accepts « Autoriser une fois »; its id
  stays `vscode`, which saved active choices and user copies name, and only
  the `keepawake.preset.vscode` text changed. « Anti-veille
  dans Teams » was removed on 2026-11-26 (maintainer): keep-awake only, it did
  what « simple » does. A user document that copied it keeps it, active or not;
  its name key is gone, so the store names that copy after its id (`teams`)
  until the user renames it. The « Anti-veille » submenu
  shows them as a radio group, the active one remembered; Ctrl+M runs it. A
  management window creates, duplicates, renames, deletes, exports and imports
  presets (one JSON file with its images, portable between OSes).
- Screen vision is one service per driver (`apps/ergoptia/docs/design/screen-vision.md`):
  capture, image matching and OCR behind one interface that the auto-clicker,
  the Ctrl+O capture and the user workflows share.

## Ctrl+O is the OCR capture; the parentheses wrap moves to Ctrl+B (2026-11-25)

Ctrl+O = OCR capture to clipboard (text + notification); the parentheses wrap
(« Entourer la ligne de parenthèses ») moves to Ctrl+B on the three OS, with a
migration that keeps a configuration that bound it explicitly working. The
capture reuses the interactive region selection of Ctrl+H, recognizes the
text with the OS's OCR in the user's languages, puts it on the clipboard with
its line breaks and shows a short notification of its beginning; nothing
recognized leaves the clipboard alone with a « aucun texte reconnu » notice,
Escape changes nothing, and missing OCR or capture permission grays the action
with its reason. No recognized text is ever logged.

Maintainer's answer « Ctrl+B partout »: the wrap moves to Ctrl+B on Windows
too (slot `primary_b`, also created on Linux, and `secondary_b` on macOS), and
Ctrl+O becomes the capture on the three OS (`primary_o` created on Windows and
Linux, `secondary_o` on macOS). The slot ids are unchanged, so a
configuration that binds `primary_b` or `secondary_o` explicitly keeps its
binding; only « Restaurer les recommandations » applies the new letters. On
Windows the capture no longer needs PowerToys: an overlay selects the region
and Windows.Media.Ocr reads it.

## microsoft_bold removed (maintainer, 2026-11-25)

The Windows-only `microsoft_bold` action (Ctrl+G in Microsoft apps, Ctrl+B
elsewhere, recommended on Ctrl+B) is removed rather than moved to another
letter: Ctrl+B is the parentheses wrap on the three OS. The config step v23
to v24 empties a shipped Windows keyboard slot bound to it (logged once with
the upgrade); a binding elsewhere is reported by the configuration cleanup as
any action the driver cannot run.

## User workflows are actions, also run by hotstring (2026-11-25)

Answers of the maintainer's QCM of 2026-11-25:

- Each user workflow becomes an action assignable exactly like a built-in
  one: to a shortcut slot (Ctrl+letter…), a gesture, a tap-hold key.
- Any action (built-in or workflow) can also be triggered by a hotstring: the
  trigger is erased, then the action runs.
- The step set is complete, shell included: keys, text, wait, wait for an
  image or a text on screen, open an app, URL or file, focus an app, screen
  capture, OCR to a variable, clipboard get and set, click on a found image or
  text, mouse at coordinates, any Ergopti action, a notification and a shell
  command. Shell steps are as fluid as possible (maintainer change of
  2026-11-25): in a workflow the user made or edited in the editor they run
  with no prompt; a workflow that arrives by import with shell steps is
  « shell steps not approved » until one « Approve » click in the editor
  (recorded with a hash of its shell steps) or an edit of a shell step there,
  and until then a run stops at its first shell step with a translated
  notice. The starter workflows Ergopti ships hold no shell step.
- Logic: a linear sequence plus « if » (image or text visible, app in front,
  clipboard or variable matches) with else, « repeat N times » and simple
  variables usable through placeholders in later steps. Escape or the
  emergency stop aborts at once, a workflow never runs twice at a time, every
  step is bounded by a timeout of the timing registry and an error stops the
  workflow with a translated notice naming the step.
- A shared web window creates, edits, duplicates, renames, deletes, test-runs,
  exports and imports workflows; it opens from « Workflows personnalisés… » in
  the Shortcuts submenu on the three OS. Workflows live in the Ergopti config
  folder in one versioned, validated schema.
- Each hotstring that runs an action has the option « effacer le
  déclencheur » (maintainer change of 2026-11-25), on by default. Off, the
  typed text and its end character stay exactly as typed and the action runs
  after them. The hotstring editor shows it as an accessible box under the
  action picker, the source file stores `erase_trigger = false` only when it
  is off, and the three drivers honor it from the shared vectors
  (`packages/features/hotstrings/tests/common/unit/action_entry.cases.json`).

The step model, validator and interpreter contract are one shared definition
(`packages/features/workflows/catalog/common/`) replayed by every driver from
`packages/features/workflows/tests/common/unit/`; only the OS effects are per-driver
adapters. Screen capture, OCR and image or text detection reuse the per-OS
services of the auto-clicker and OCR capture work (`feat/keep-awake-autoclick`),
never a second matcher.

## Maintainer decisions pending

Choices an agent had to make to proceed; each is the safest option and stays
open until the maintainer confirms or changes it.

- **One parameterized action, not one catalogue row per workflow** — decided
  by the agent on 2026-11-25, to review by the maintainer. The action
  catalogue is generated at build time from `actions.toml`; a workflow is user
  data. A single `run_workflow` action whose parameter is the workflow id is
  assignable everywhere an action is, and the pickers list the workflows as its
  choices.
- **An import's approval is bound to its shell commands' digest, kept
  outside the workflow file** — decided by the agent on 2026-11-25, to review
  by the maintainer. The hash is the SHA-256 of the workflow id and its shell
  commands in order; approvals live in their own file of the config folder,
  so an export never carries one and an imported file cannot claim one.
- **Editing any shell step of an imported workflow approves the workflow** —
  decided by the agent on 2026-11-25, to review by the maintainer: the editor
  then shows and owns the commands; editing another kind of step does not.
- **An import is marked by the editor, not by the file** — decided by the
  agent on 2026-11-25, to review by the maintainer. The editor stamps every
  imported workflow `origin = "import"`; its shell steps are refused at run
  time (with a notice pointing to the editor) until the user approves them
  there. A file copied by hand into the config folder is as trusted as
  `config.toml`, like a `run_command` binding.
- **Text conditions compare literally** (equals, contains, starts with, is
  empty), never by regular expression — decided by the agent on 2026-11-25,
  to review by the maintainer: Lua patterns, PCRE (AHK) and JavaScript regular
  expressions disagree, and the three drivers must take the same branch.
- **An « Ergopti action » step carries the value of its action** (maintainer,
  2026-12-23, replacing the parameterless rule of 2026-11-25): one optional
  `parameter`, checked with the action's own rule, on every system that has the
  action. `run_workflow` is a step too when no workflow comes back to itself
  (refused at the save, bounded at the run). A program, command or shortcut in
  an imported workflow waits for the same approval as a shell step; an action
  that sends text to an online AI keeps its consent and notice; logging out,
  restarting and shutting down always ask first, also inside a workflow.
- **A hotstring's action picker offers the parameterless actions this OS
  runs, plus the user's workflows** — decided by the agent on 2026-11-25, to
  review by the maintainer. A hotstring entry has no field for an action's
  value, so a parameterized action (other than `run_workflow`, whose value is
  the workflow) is not offered. An entry naming an action this OS does not
  offer keeps it through an edit, shown by its id, rather than losing it.
- **The screen steps look in the front window and name a fixable cause** —
  decided by the agent on 2026-11-25, to review by the maintainer. `wait_for`,
  `click_target` and « visible » search the front window, as the
  auto-clicker does (it is captured under XWayland too). A `capture` stores
  the path of a PNG in the driver's cache, and the `region` mode uses the
  system's own region selection (`screencapture -i`, the Linux screenshot
  cascade). A screen vision refusal becomes one of four run reasons (screen
  recording not allowed, capture refused, no text recognition, screen not
  read), never « not found ».
- **A workflow click is refused while a gesture holds a mouse button** —
  decided by the agent on 2026-11-25, to review by the maintainer: on macOS
  the click would release the button a « clic maintenu » gesture holds, so
  the step stops the run with its notice instead.
- **A key the engine held back is typed back when the trigger is kept** —
  decided by the agent on 2026-11-25, to review by the maintainer: an end
  character the driver swallowed before matching would otherwise vanish, and
  « exactly as typed » must hold on every driver.
- **A step that needs the screen services refuses with a named notice while
  they are absent** — decided by the agent on 2026-11-25, to review by the
  maintainer: until the OCR and template-matching services land, the
  validator accepts those steps and the run stops at them with
  `workflows.error.screen_service_missing`, never a silent skip.
- **Windows names an application by its process** — decided by the agent on
  2026-11-25, to review by the maintainer. A « focus app » step or an « app in
  front » condition reads `Code` as `Code.exe`; the condition also holds when
  the active window's process name contains the text, as the Linux driver
  matches an application id. A window title is never matched.
- **Windows workflow coordinates are physical pixels** — decided by the agent
  on 2026-11-25, to review by the maintainer: the pointer steps go through the
  mouse adapter (`MCSetPos`, SetPhysicalCursorPos), so a coordinate does not
  move with the display scaling, as the auto-clicker's clicks do not.
- **A Windows key binding starts its workflow on the next timer turn** —
  decided by the agent on 2026-11-25, to review by the maintainer: the first
  step would otherwise run inside the hotkey callback, its keys typed under the
  modifiers of the shortcut that fired it.
- **A Windows « Ergopti action » step succeeds once the action returned** —
  decided by the agent on 2026-11-25, to review by the maintainer: the
  gesture executor's actions return no success flag on Windows, so only an
  error stops the workflow there.
- **A Windows « full » capture is the primary monitor** — decided by the
  agent on 2026-11-25, to review by the maintainer, as macOS captures its
  first screen; « region » draws the overlay of the « Capture → texte »
  action (`RegionSelect`), and an embedded image becomes a private template
  file in the screen vision service's cache folder, written once per image.
- **A Windows shell step fails on a non-zero exit code** — decided by the
  agent on 2026-11-25, to review by the maintainer: its stdout, read once the
  child exits and bounded by `[limits] user_action_output_bytes` as a
  `run_command` capture, fills the step's variable without its trailing line
  breaks; stderr is not kept.
- **A Windows action entry always types through the atomic burst** —
  decided by the agent on 2026-11-25, to review by the maintainer: Notepad's
  paste owner and the paced terminal owner commit a text the action then
  replaces, so an action entry's erase and output go out as one SendInput
  burst there too, and its action runs on the next timer turn. As on macOS
  and Linux the buffer is dropped after it: nothing chains off an action
  entry and Backspace does not undo it. A bundled hotstring file never
  carries one (its cache refuses the row); an action entry of a personal or
  extension file may leave out its output and flags, read as "" and false.

### Ergopti Studio (moved from TODO.md on 2026-12-09)

The first three were decided by the agent to proceed and stay as built
until the maintainer confirms or changes them; the last two wait on third
parties (a license, a source) and need no work until one appears.

- **ErgoDox keys** (2026-11-19 to 2026-11-25; `packages/analysis/analyzer/docs/layout-analysis.md`,
  « ErgoDox keys »). The keys with no KeyboardEvent code take analysis-only
  board codes (`board_only_keys`), never F13–F24, Tab or CapsLock. A letter on
  an ErgoDox Shift key reads as QMK's mod-tap (`LSFT_T`): tapped it types on
  `LeftOuterBottom` or `RightOuterBottom`, held it is Shift. A letter on
  AltGr's 2-unit key (75), when the right thumb has no free code left, reads
  as `RALT_T` on `RightThumbOuter` (KLAnext's VCKB and VCKB2, whose d or l sit
  there). Changing any of these moves the ErgoDox values of the layouts that
  use them, and the KLA reader and writer (`LAYOUT_FORMATS.KLA_KEYS.ergodox`,
  `KLA_THUMB_BOARDS.ergodox.modTap`).
- **Best way of typing and the bonuses** (2026-11-16; `docs/design/
layout-analysis.md`, « Ways of typing » and « Coverage and simplicity
  bonuses »):
  - the choice of ways uses the default weights, not the user's, so live
    weight editing (`rescore`) stays exact;
  - a dead key closed by the space bar is never a context alternative (the
    pair metrics leave thumb keys out, so it hid SFBs behind an extra press:
    bépo typed « . » that way 6,936 times on Nemolivier);
  - `coverage_cap` 1,000, `coverage_bonus` 0.05 and `simplicity` 0.03, each
    bonus worth less than one point of SFB;
  - `char_coverage` (weight 0.1) is kept beside the coverage bonus; the
    choice left open is to retire it or keep both;
  - three simplicity rules are left out as not objective: a shifted sign
    related to its base sign, a consistent layer logic, few mechanisms;
  - the trigram metrics of a layout with choices complete a fourth character
    as a Markov chain (SFS within 0.04 points of the text's own stream on
    Swann and Nemolivier).
- **Dockable panes are not built; the Studio keeps its tabs** (2026-12-09).
  The Layouts Wiki playground's docked, draggable panes were the one idea of
  `packages/analysis/analyzer/docs/layout-analysers/layouts-wiki-playground.md` left: rated low
  value and high cost there, and a drag-docked workspace is hard to make
  keyboard-operable and AAA (« AAA everywhere »), where the tabs already are.
  Building them is a maintainer call, not an open task.
- **Formats without a license are not read** (checked again on 2026-12-09).
  chogalyzer (`Lenchog/chogalyzer`: no license file, no `license` in its
  `Cargo.toml`) and the Layouts Wiki playground (no license, copyright or
  source link on its page, no public repository found) publish none, so their
  layout and magic-key formats stay unread; the Studio reads Kawalyzer's
  (GPL-3.0). Reading either waits for a license or its author's permission.
- **Layout sources that do not exist yet** (searched again on 2026-12-09). Each
  is re-encoded the day a source appears; nothing else is left of it:
  - BEO is Oxeylyzer's letter block without è ê ç ù (`beo.dof`, the only file
    found; no author page, cmini or oxeylyzer-2 entry). With a fuller source,
    re-encode it and empty `KNOWN_GAPS` of `test-layout-analysis-engine.cjs`
    (« library-block-own-letters »).
  - In the Ergo-L family: Wismill's Erglace with the 1DK under a thumb
    (ergol.org names it, no file), Hypergol (a Kanata and QMK configuration
    with combos and a magic key, no letter layout file), Adextre from its
    author (adextre.fr is now a personal blog that publishes no layout; the
    library holds KLAnext's ErgoDox copy) and a French Engram (none
    published). cyxae's Erglace-ng and x-keyboard's national layouts came in
    on 2026-12-09. When cmoinard/Erglace or the Ergo-L repository publishes
    a new version (both were at their pinned commits on 2026-12-09), bump its commit and SHA-256 in `LAYOUTS` of
    `tools/build/imports/import-kalamine-layouts.cjs` and run it again.
  - Credits: KOY stays « knowledge » (« Neo community »: neo-layout.org and
    adnw.de name no author), Kazerty stays « knowledge » (Fabien Cazenave:
    only the commit that added it, Nuclear-Squid/ergol #379, is his). The
    « collection » credits are KLA's « author » field, shown as such; each is
    checked against its author's page when one is found. On 2026-12-09
    QWERTY (Sholes, patent 207,559's Fig. 3), Klausler (Peter Klausler's
    « Evolved » page, not KLA's « Kaimakides ») and KLA's Arensito (Håkon
    Hallingstad's page) became « source ». CarpalxQ and QWERTY Wide Mod keep
    KLA's « Dave Ferree »: the CarpalxQ post (« jumpedthesynapse »,
    2007-07-20) is unsigned and names Martin Krzywinski's Carpalx as its
    base, and no page of either names another author.

## The reading font draws the tray menus too (2026-11-24)

The reading font chosen in Configuration › Accessibilité
(`script.reading_font`) applies to the tray menus as well as to the app's
windows; an earlier pass had judged it infeasible and kept the system font.
Mechanisms, one source for the faces (`common/ui/fonts/menu_faces.json`,
sfnt decodes of the bundled WOFF2 written by `tools/build/imports/import-menu-fonts.py`,
since GDI and Core Text cannot load WOFF2):

- macOS: the Swift launcher registers the faces for the login session
  (`MenuFontRegistration.swift`, `CTFontManagerScope.session`) before it
  starts Hammerspoon, which has no call that loads a font file, and
  unregisters them on quit; the builder restyles every plain title as
  `hs.styledtext` at the system menu size (`menu/ui/builder/reading_font.lua`,
  `tray/adapters/menu_font.lua`), drawing the disabled gray itself.
- Windows: tray-tree rows become owner-drawn on WM_INITMENUPOPUP
  (`tray/adapters/menu_font.ahk`, face loaded with `AddFontResourceEx`,
  FR_PRIVATE); the default font owner-draws nothing.
- Linux: not possible. dbusmenu items carry no font and the desktop shell
  draws the menu in its theme; the Linux row says so in its label
  (`menu.configuration.reading_font_windows_only`) and the parity table carries
  `platform_reason.reading_font_menus_need_native_drawing`.

The label is « Police des fenêtres et menus » where menus follow. Do not
reintroduce the « menus keep the system font » rule; a new tray surface draws
in the reading font or states why it cannot.

## Wikisource texts are checked by the importer (2026-11-24)

Confirmed by the maintainer on 2026-11-24 (TODO « Wikisource texts as
corpora », option 1), the rule of « Wikisource, Norvig, Tatoeba and chat
corpora » (2026-11-21) is now enforced, not only written in register
prose: `wikisourceRefusal` (`tools/build/imports/import-corpus-texts.cjs`) refuses
a `wikisource_texts` work unless its register entry is CC BY-SA 4.0,
credits « Wikisource contributors » and names every page read as
« <title> (revision <revid>) » in its note; its `gutenberg_absent` records
when (`checked_on`) and how (`evidence`) Project Gutenberg was found to lack
it; and its `public_domain` years were free in the year of that check
(first published more than 95 years before, United States; author dead
more than 70 years before, European Union). Judging the years at the check's
year keeps a pass a pass as the cut-offs move forward. A new Wikisource work
fills both records and cites each revision; do not reopen the license.
Tests: `tools/test/test-corpus-text-sources.cjs`.

## The layout selection gates four on-by-default layers (2026-11-23)

The maintainer found the macOS emulation of Ergopti+ typing the system
layout's Option characters: `layout.ergopti_alt_gr` defaulted off and a layout
choice wrote only `ergopti_base`. Decision: the four layers (base and Shift,
`ergopti_base`; AltGr and Shift+AltGr, `ergopti_alt_gr`) default on in the
manifest, and the layout selection (`emulated_layout`, else `ergopti_variant`)
is their one gate. With « None » selected (the default) the switches do
nothing, so a new installation still emulates nothing; a selected layout
emulates all four layers, and unchecking a switch turns that layer alone off.
A choice writes the selection only, never a layer switch, and the menu shows
« None » from the selection alone. Owners: `packages/layout/layouts/_generated/common/engine/emulation/
settings.lua` (macOS, Linux), `ErgoptiLayout_LayoutIsSelected` and
`_MG_GateLayersOnSelection` (Windows); regressions
`layout-selection-is-the-gate`. Values equal to the old default were never
stored, so existing users get the new default; an explicit value is kept. The
earlier « the AltGr layer alone types Ergopti's AltGr over the OS layout »
under « None » is superseded: select Ergopti and uncheck the base layer for it.

## The layout mark is an index on QWERTY; pinky_ring 0.14 (2026-11-24)

The maintainer found the score's points opaque and asked (2026-11-23) for one
mark per layout, higher is better with no ceiling, gaps read in %, QWERTY,
shared by every language, as the reference rather than AZERTY. On 2026-11-24
the maintainer replaced the zero at « the theoretical worst layout » (a bound
so loose that Ergopti+ read only 2 % above QWERTY) with an index on QWERTY,
like Alt Alpha Ranker: on the same corpus, board and settings QWERTY reads
100 and a layout 23 % better reads 123, reproducible because QWERTY never
changes and independent of the library. The cost is minus the total, and the
mark is linear in it, 100 × (2 − cost / QWERTY's cost) (`markIndex`): the
rewards nearly offset the penalties of good layouts (Ergopti+ costs 7.37
points on Don Quichotte, QWERTY 181.16), so the ratio cost(QWERTY) / cost
would read thousands and has no value at a cost of 0, which the optimizer
can pass. A QWERTY cost at or below 0 (a toy text, rewards alone) is refused
as `mark_reference_cost`, never read with a stand-in
(packages/analysis/analyzer/docs/layout-analysis.md, « Mark »). Do not bring back a theoretical
zero or a library-relative mark.

The same day: `pinky_ring` weighs 0.14 (Oxeylyzer's ratio of its pinky–ring
weight to its SFB weight, beside `sfb` 5) and every penalty floor stays 0
(`score_weights.json`).

## AAA everywhere (2026-11-23)

Accessibility targets WCAG 2.2 AAA (the latest WCAG) on the site, Ergopti+ and
every app window, measured in CI by every tool that covers AAA criteria, red at
the first finding (TODO « AAA measured in CI »). The QCM of 2026-11-23 also
re-confirmed decisions already recorded here (change penalty free, Undo with no
timer, `/ergopti-plus-old` retired, site texts in English, a switch for the
screen-reader notices).

## Pending leaf rows are sealed (2026-11-22)

The maintainer chose sealed rows (QCM 2026-11-22). The contract a later change must keep:
`MenuPopulation.Fill` keeps a leaf's remaining rows in `MenuSealedRows`
(`windows/menu/engine/population.ahk`): one store, keyed by the ticket's identity, holds a deep
copy no caller references and only hands out fresh copies; `Complete` and
`CompleteReplayIdentity` read through it. The data frames whose receipts stamped those rows had
no user since 2026-12-20 and were removed on 2026-12-30.

## The Optimizer's change penalty starts free, at 0 (2026-11-21 to 2026-11-22)

Decided by the maintainer in the 2026-11-21 to 2026-11-22 review (TODO
« Optimizer change penalty »): the change penalty stays « Libre », weight 0,
chosen first, so a run moves what pays until the reader asks otherwise. The
other values stay as the agent built them on 2026-11-19 (`score_weights.json`
`change_penalty`: presets « few changes » 3, « balanced » 1, « free » 0, the
slider up to 5, a limit of 6 when switched on, a letter and its capital one
unit); `packages/analysis/optimizer/docs/layout-optimizer.md`, « Change penalty », measures them.

## Agent decisions of 2026-11-14 to 2026-11-17 validated as they are (2026-11-21 to 2026-11-22)

Validated by the maintainer in the 2026-11-21 to 2026-11-22 review (TODO
« Agent decisions to review »), each implemented as written:

- a transform whose field changed after its Ctrl+C puts the saved clipboard
  back over what the copy's own wait left (the selection);
- one `sticky_altgr` covers AltGr and Kana (Windows sends the layout's own
  AltGr key, Kana on a Kana-style layout); the shipped AltGr key keeps its Tab
  tap; the compilers keep AltGr in a KLC when Kana's key is Right Alt;
- the value limits of `apps/ergoptia/docs/design/value-validation-inventory.md`
  (« Migration status »): LLM temperature 0 to 1.3, context length 80 to
  4000, CapsWord idle timeout at most 3600 s, URLs at most 2048 characters,
  the updater interval on its snap-to-preset rule,
  `tap_holds.sticky_timeout_ms` up to 2147483647 ms, and each family's row
  decision;
- Ergopti Studio: one page per window; its menu row right after « Keyboard
  layout »; the editor's tab bar placement; the key-color selector and its
  green-to-red scale; the Comparer's colors, folding and share wording; one
  fingering profile per keyboard model (version 1 profiles not carried over);
  app downloads land in the Downloads folder (Hammerspoon and WebKitGTK have
  no save dialog); the KLA JSON and Kalamine TOML exports; the source's `nav`
  layer as the one navigation source, `layers.toml` its compiled form with a
  `# source:` and `# body-fnv1a32:` header;
- Linux: the GNOME extension's `org.ergopti.InputSource1` admits any client of
  the session bus; GTK 3 Compose sets `GTK_IM_MODULE` only, from the user
  installer only;
- pause: a dead key pending in the system's own layout (no emulation) stays
  the OS's state; the macOS and Linux pause and resume notices stay;
- Windows notifications go through `NotifierSend`, silent by default like the
  macOS and Linux adapters; only the update offer, the AI notices and the
  composer check keep the system sound;
- parity: GSD-1, the macOS live x1 swipe fires twice for a touch going right
  then back left (Windows and Linux once); HCD-3, macOS and Linux type one
  field for the named personal tags, as Windows;
- performance: no `input.latency` span on Windows (its InputHook callbacks
  carry no event time, and a second permanent low-level hook would add a hook
  timeout risk to every key); the Linux `migrations.toml` parse stays uncached
  (about 7 ms cold under LuaJIT).

## Configuration rows outside a reload are validated (2026-11-21)

Validated by the maintainer in the QCM of 2026-11-21 (TODO « Configuration
rows outside a reload »), as the agent implemented them: on macOS and Linux an
absent `[script]` row clears its native value at the next start and every
menu change writes the row (question 1, option a); an external edit of
`config.toml` while Linux runs keeps today's behavior, the hotstrings
rescanned and every other row waiting for a reload (question 2, option a).
The mechanism is in « An absent `[script]` row reads as its default on macOS
and Linux, the locale excepted » below.

## The reviewed number-row test image is renewed (2026-11-21)

Decided by the maintainer in the QCM of 2026-11-21 (TODO « Renew the reviewed
number-row test image »): the renewal the agent prepared on 2026-11-19 is
accepted. It moves the reviewed test image of
`number_row_current_test_causal.py` to the one of 685cec9b89
(`CURRENT_TEST_SHA`, `CURRENT_TEST_BLOB`, `CURRENT_ASSERTION_LINE`, the
matching values in `test_number_row_current_test_causal.py` and the test row
of `fixtures/number-row-current-test/build-inputs.json.raw` with
`ROSTER_SHA`), with a new approval record for the published commit, instead
of keeping the selection inside the XCTest process. Integrated on dev by
9a5867cc49 (the image) and a96fc3333d (its review and approval records).

## Every timing duration is integer milliseconds (2026-11-22)

TIM-Q1 of the timing engines campaign. A duration of
`common/core/timing/data/constants.toml` is an integer number of
milliseconds on the three OS; only a distance (`*_mm`) or a factor
(`*_factor`) holds a fraction.

- Windows `TimingsGet`/`TimingsGetSec` admit only a TOML integer;
  `TimingsGetNumber` reads a distance or a factor.
- The Lua reader (`common/core/timing/engine/timings_core.lua`): `ms` and
  `sec` raise on a fraction; `count` reads a distance, a factor or a count.
- `tools/test/test-timings-registry-liveness.cjs` refuses any other key that
  is not a TOML integer. No shipped duration held a fraction when the rule
  landed, so no value changed; a new one is rounded to a whole millisecond and
  its comment says why that value.

## A reload is timed from its admission, on each OS (2026-11-22)

TIM-Q2 of the timing engines campaign. `[budgets] driver_reload_ms` judges
three measures that each start once the reload is accepted, and they stay so:

- macOS: from the `hs.reload()` call (`core/lifecycle/engine/reload/guard.lua`);
- Linux: from the stamp written after the cleanup-debt checks, just before the
  restart is requested (`core/timing/engine/reload_timing.lua`);
- Windows: from the successor's launch, after the configuration lease and the
  workers' stop (`core/timing/engine/reload_timing.ahk`); a reload queued
  behind a configuration write is not counted while it waits.

The budget measures teardown plus boot; a wait before admission is not the
reload's cost. Do not move a starting point to the user's request.

## A blank override answer removes the override (2026-11-22)

Decided by the maintainer on 2026-11-22 (PCK-13 for overrides, after the
2026-11-21 rule for global settings): on every prompt of a value that
inherits another one, a blank answer removes the override, so the inherited
value applies again, on the three OS. Out-of-range and unreadable answers stay
refused with the shared range message.

- The shared entry grammar owns it: an override passes the inherit marker
  (`ValueCheck.INHERIT` in `value_check.lua`, `INHERIT` in `value_check.js`
  and `ui/_generated/value_check.js`, `ValueCheckInherit()` in AHK) as its default, and a
  blank number answers `{ ok, inherit = true }` with no value.
  `value_check_vectors.json` (`override` vectors) replays it on the three
  ports and in JS.
- The override prompts: a hotstring category's delay (tray rows of the three
  OS), a key's own tap-hold delay (the three OS, which reset it as « Use the
  global delay » does), a personal file's or section's delay and priority on
  Windows's tray (the empty value removes the `[_meta]` leaf), and the
  hotstrings settings page's delay and priority fields (three OS; a number
  field's unreadable text stays refused, never read as blank).
- An app's productivity score has no inherited value: a blank goes back to
  the score of an app never edited (`UNEDITED_SCORE`, 0).
- The per-key tap-hold prompt now names the global delay on the three OS,
  « leave blank to use the global delay: N ms », in the 21 locales; the other
  override prompts named no default, so their hints are unchanged.

## Three choices without code change (2026-11-22)

Decided by the maintainer on 2026-11-22:

- **Windows without WebView2 opens the metrics dashboard in Edge app mode.**
  It is the same web page in an Edge window, not a native fallback, so it
  stays.
- **The Optimizer's « existing layout » similarity shows the weighted share
  first**: the share of the characters on the same key, finger and row,
  weighted by their occurrences, with the unweighted share beside it
  (packages/analysis/optimizer/docs/layout-optimizer.md, « Existing layouts »).
- **The text replacements of the former « Essayer » page are listed on
  `/ergopti-plus/hotstrings`**, read from the same catalogues; the Studio's
  « Essayer » tab keeps typing the layout only. Another change implements the
  listing.

## A locale chosen without config.toml creates the file (2026-11-22)

Decided by the maintainer on 2026-11-22: choosing a language while
config.toml does not exist creates the file with its `[script] locale` row,
on the three OS. Before, macOS and Linux refused the choice and saved nothing.

- macOS: `script_config_authority.rewrite_owned` creates an absent file; its
  receipt (`before_absent`) restores the absence, removing the file only while
  it still holds the bytes this rewrite published. The folder is the one
  `paths.get("ConfigTomlPath")` already ensures.
- Linux: `script_scope.edit_setting` for the locale first calls
  `paths.prepare_default_config_dir()`, which creates the folder only when it
  is the default one (`$XDG_CONFIG_HOME/ergopti`); a missing custom folder is
  never created (it may be an unmounted volume) and its write refuses the
  choice.
- Windows already did it: the boot creates the configuration folder and the
  configuration writer creates an absent config.toml
  (`test_neutral_value.ahk` pins it with the real writer).

Everything else stays fail-fast: an unreadable or malformed config.toml still
refuses the change and is left as it was.

## macOS caches the migration registry's typed parse (2026-11-21)

The maintainer chose to port the Windows registry cache
(`windows/settings/engine/publication/registry_cache.ahk`) to macOS before the
Mac measurement: `macos/settings/engine/registry_cache.lua`, handed to
`config_migrate.run` as its `registry_loader` by `init.lua`. Its contract, which
a later change must keep:

- the key is the native `hs.hash.SHA256` of `migrations.toml` and of every
  parser file (the TOML codec folder, `table_util`, `utils_core`, the cache
  module itself) plus `_VERSION`; the cache module's own bytes stand in for a
  format version, so a format change is a stale cache;
- the payload codec is typed (`string.pack` tags, bounded by
  `[limits] registry_cache_payload_bytes`, counts checked against the bytes
  left, sorted unique keys, no trailing byte) and never loads cached code, as
  the hotstring `toml_cache` does;
- `migrate.validate_registry` runs on every hit;
- a stale cache is logged at INFO, a corrupt or rejected one at WARNING, then
  the source is parsed again and the cache rewritten.

Linux keeps parsing (about 7 ms cold under LuaJIT). Measured under lua5.4 on
WSL, 3 × 21 interleaved rounds: the registry is 10.9 KB since its squash (the
30 ms figure was the 74 KB one); decode and validate 2.3-2.5 ms median, a hit
0.35-0.40 ms on a quiet host (16 ms against 1 ms on a loaded one). The native
SHA-256 of the 365 KB identity is not in the hit figure; the Mac boot
measurement stays the field point `migrations_registry_parse`.

Confirmed again by the maintainer on 2026-11-24 (port the Windows cache now,
which this entry already is): a stale cache is an INFO miss and a corrupt one
a WARNING rebuild, as on Windows, never a boot failure; the tests are
`macos/tests/unit/settings/migration/test_registry_cache.lua` (hit, registry
change, parser change, corrupt file, rejected model). Linux still parses, by
the earlier choice of no cache for the Linux parse.

## Linux runs the synchronous metrics writer on one sqlite3 child (2026-11-21)

The maintainer chose the persistent child of
`apps/ergoptia/docs/design/linux-sqlite-persistent-child.md`:
`packages/services/metrics/src/linux/engine/journal/sqlite_child.lua`, used by `sqlite_writer.lua`'s `_exec`
and `_query_output` (so `query_rows`, `get_meta`, the store boot) when
`open_db` gets `{ persistent_child = true }`, which only the daemon passes
(`keystats.init({ persistent_sqlite = true })`). Its contract:

- one `sqlite3 -init /dev/null -bail -noheader` started with LuaJIT FFI
  (`posix_spawnp`, no luv); stock Lua keeps one process per statement;
- each success is the `.print` of a per-call token from `/dev/urandom`, drawn
  absent from the script; a forged token line is data;
- `-bail` ends the child on a refused statement, rolling its batch back; a
  script that leaves a transaction open is refused (`BEGIN;` fails); the next
  call starts a new child, and a child that died between calls is replaced
  before the script is sent;
- every exchange has a deadline (`[keystats] sqlite_child_deadline_ms`, 30 s
  for VACUUM INTO on a large store): past it the child is killed and reaped;
  bytes written out of frame end the child too;
- standard input is a socket so a dead child gives EPIPE, never SIGPIPE;
- the writer logs only `sanitise_error` categories; the child logs no SQL,
  output or stderr byte; `close_db` ends the child and waits for it.

The periodic flush has a second long-lived sqlite3 of its own since 2026-12-22
(`linux/core/fs/engine/sqlite_batch_process.lua`): its three scripts used to
start three processes every 5 s, each holding the key loop. A fixture that
flushes must end it (`tests/support/core/sqlite_flush_native.lua` `close`):
luv crashes when Lua closes with its handles open.

Measured with `linux/tests/hardware/bench_sqlite_store_boot.lua` (LuaJIT, WSL,
system sqlite3 3.46.1, 3 × 21 interleaved warm boots, six statements each):
store boot median 157.6-184.4 ms with a process per statement, 42.4-45.4 ms
with the child, start included (-73 %). This host starts a process in about
28 ms where the design's container took 4 ms, so the design's 29.5 → 5-7 ms is
the same ratio; the Linux field boot is the figure to confirm.

## A blank numeric answer resets the setting to its default (2026-11-21)

Decided by the maintainer on 2026-11-21 (PCK-13 in the pickers and prompts
campaign, `2026-11-21-pickers-prompts`): validating an empty numeric prompt
resets the setting to its default on Windows, macOS and Linux, as macOS's AI
settings already did (« Leave blank to reset »). Windows refused it as empty
and Linux with the range sentence. The shared entry grammar owns the rule:
`parse_entry(entry, text, default)` (`value_check.js`, `ui/_generated/value_check.js`,
`value_check.lua`, `ValueCheckParseEntry`) answers a blank integer or decimal
with `{ ok, value = default, reset = true }` when its caller passes the
setting's default, and still refuses it as `empty` without one;
`value_check_vectors.json` replays both on the three ports and in JS. Every
setting prompt passes its default: the manifest default of its key, the
tap-hold global default (`TAPHOLD_DEFAULT_ACTIVATION_SECONDS`,
`tap_hold_loader.GLOBAL_DEFAULT_SECONDS`, `DEFAULT_TAP_HOLD_TIMEOUT_MS`), and
on Linux the AI numeric page receives it in its request (`numeric_prompt.lua`,
`ui/numeric_prompt/script.js`). Overrides follow their own rule since
2026-11-22: a blank removes the override (« A blank override answer removes
the override », 2026-11-22).

## The locale's neutral value is the absent row (2026-11-21)

Decided by the maintainer on 2026-11-21 (TODO « The locale's neutral
value »): an explicitly chosen locale is always written to config.toml and
never deleted as neutral, French included; an absent locale row means the
system language when a shipped catalogue matches it, else English
(`identifiers.json` `locales.system_fallback`), on the three OS. One
representation keeps one source of truth: the manifest's `script.locale`
default is `""`, the neutral value, which the sparse writer turns into the
absent row; any shipped code differs from it, so it is written. Consequences:

- Lua drivers: an absent or empty locale row clears the native value at start,
  like every other `[script]` row, and a change writes the row even when the
  file lacks it (`script_config_authority.lua`). Choosing the language shown
  while nothing is saved writes it (`set_locale` compares with the saved
  value, not the active one).
- Windows: `I18nConfiguredLocale()` is the row the file holds (`""` when
  absent). A full save writes it, never the detected language, so a detected
  language is never frozen into the file, and `I18nSetLocale` writes a choice
  equal to the detected language.
- Callers that needed a last-resort language read `locales.system_fallback`,
  never the manifest default.

Tests: `test_neutral_value.ahk` and the `locale-neutral-2026-11-21`
cases of `common/tests/lua/settings/script_config_authority_contract.lua`
(macOS and Linux).

Confirmed again by the maintainer on 2026-11-24 (option a of the TODO
entry, which had outlived this implementation): no other neutral value, a
chosen language always written. Do not reopen it.

## The live speed counts the produced text (2026-11-21)

Decided by the maintainer on 2026-11-21 (MET-17 in
`docs/audits/platform-parity/2026-11-21-metrics-views/report.md`): after a
hotstring or an AI rewrite, the live WPM (the pill and the tray or menu bar
readout) counts the text that reached the page, as macOS did: the producer's
erased characters (the trigger, the rewritten text) first take back the newest
samples at or before its time, then its output is added. Windows and Linux
used to keep the trigger and add the whole output, so the readout ran faster
than the page. Owners: macOS `notify_synthetic` (`metrics/engine/init.lua`,
the reference), Linux `LiveWpm.retract` (`common/metrics/engine/wpm/live_wpm.lua`)
from `record_hotstring` and `record_synthetic_output`, Windows `WPMRing_Retract`
(`metrics/ui/wpm/produced_text.ahk`) through `WPMWidget_Retract` from
`KL_LogHotstring` and the AI commit.
The three OS replay
`packages/services/metrics/tests/common/unit/live_wpm_produced_text_vectors.json`. The
dashboards' saved-keystrokes figures are unchanged: they measure savings, not
speed.

## The end of a keep-awake session is told once, on the three OS (2026-11-21)

Decided by the maintainer on 2026-11-21 (SNU-12 in the small native units
campaign, `2026-11-21-small-native-units`): every end of a running keep-awake
session while the driver keeps running (the toggle, the user's activity, a
pause) shows one short notice with one shared key,
`shortcuts.keep_awake_ended` (21 locales), through a transient surface with no
window to close: a Windows tray balloon (`StopActivitySimulation`), a macOS
2 s alert banner (`show_awake_ended` in `shortcuts/engine/actions/system.lua`,
which also speaks it to VoiceOver), a Linux desktop notification
(`shortcuts/engine/keep_awake.lua`). A session that was not running shows nothing, and
the driver's exit stays silent (macOS `stop_awake`, Linux `M.stop` with
`quiet`; Windows does not stop it at exit, SNU-11). Linux has no activity
cause: its logind inhibitor does not move the pointer. The retired keys
`keepawake.stopped` and `shortcuts.keep_awake_off` must not come back. The
three suites replay `packages/features/shortcuts/tests/common/unit/shortcuts/keep_awake_end_notice_vectors.json`.

## Keep-awake texts never name its binding (2026-12-10)

Decided by the maintainer on 2026-12-10: keep-awake is an action whose
default binding (Ctrl+M) the user can move to another shortcut or a gesture,
or remove, so no user-facing text names a key for it. The start notice says
only that the mode is on, `keepawake.started` (« ☕ Anti-veille actif »), on
the three OS (Windows tray balloon, macOS banner, Linux notification), with
no « — <key> pour désactiver » or « relancez cette action » clause. The
retired keys `shortcuts.keep_awake_on` and `shortcuts.keep_awake_inhibitor_on`
must not come back; `tools/test/test-keep-awake-text-names-no-key.cjs` fails
on either and on any locale string naming Ctrl+M.

## The take-note folder ships empty, meaning the Desktop (2026-11-21)

Decided by the maintainer on 2026-11-21 (SNU-10 in the small native units
campaign, `2026-11-21-small-native-units`): `[shortcuts.take_note]
destination_folder` defaults to `""` in the feature manifest, its generated
templates and the Windows example, and the driver reads an empty value as the
user's Desktop (`A_Desktop`, `shortcuts/engine/take_note.ahk`). It used to ship
`D:\Bureau`, a folder that exists on the maintainer's PC only. macOS has no
take-note folder setting, and Linux writes its daily notes under its data
folder (`Paths.data("notes")`), so neither ships a machine path.
`test-neutral-installation.cjs` refuses any shipped default, recommended value,
template or example line that names a drive letter, `/Users/` or `/home/`.

## A left click on the Windows tray opens its menu (2026-11-21)

Decided by the maintainer on 2026-11-21 (TRAY-02 in
`docs/audits/platform-parity/2026-11-20-tray-adapters/report.md`): a primary
click on the Windows tray icon opens the same menu as the right click, as
macOS (any click) and Linux (libayatana's primary click) already do.
AutoHotkey opens its tray menu on the right button only, so the early-click
owner `TrayStartupClick.OnTrayMessage` (`windows/tray/adapters/startup_click.ahk`)
answers `WM_LBUTTONUP` itself: once ready it presents `A_TrayMenu` and consumes
the notification; during boot it queues the click exactly like a right click,
so the native menu loop still never opens before input is ready. The right
click stays AutoHotkey's own. Do not set `A_TrayMenu.Default` for this: a
default item runs an action, it does not open the menu.

## Ergopti Studio undoes every edit, Word-like (2026-11-21)

Decided by the maintainer on 2026-11-21 (TODO « Undo with no timer »): the
restores' « Undo » offer keeps no timer (WCAG 2.2.1), and beyond it every edit
of Ergopti Studio is one step of a history that Undo takes back and Redo
replays, in order: the layout editor (keys, levels, tap-holds, fingering,
renames, a layout opened in the tab), the Comparer's score settings and
ticked layouts, the Optimizer's settings. Restores, presets and imports are
steps. One module owns it, `common/ui/edit_history.js`: named steps
(`edit_history.step.*`, 21 locales), a bound in `[ui] studio_history_steps`
of the timing registry (pinned, a page script cannot read it), Redo cleared
by a new edit after an undo, and a throw on any inconsistent use (nothing to
undo, a nameless step, an edit recorded while a step is taken back, a page
that does not take back the state it was given). Ctrl+Z, Ctrl+Y and
Ctrl+Shift+Z, with Cmd on macOS, act outside text fields, which keep their own
Ctrl+Z; the Undo and Redo buttons name the step (« Undo: change key A »). The
editor keeps one history per tab (the layout it opens on starts it); the
Comparer and the Optimizer one per page. Agent choices inside the decision:
the Comparer's own layouts (Rename, Duplicate, Remove, kept in the host's
store) keep their own « Undo », and an import's step unchecks the layout
rather than deleting it; the Optimizer's place tab, download format and
pasted text (whose field has its own undo) are not steps.

## Ergopti Studio's « Essayer » tab replaces the site's page (2026-11-21)

Decided by the maintainer on 2026-11-21 (TODO « Site placements »): Ergopti
Studio has an « Essayer » tab (`/studio/essayer`, frame
`common/ui/layout_try/`) where the visitor picks a layout of the Studio's
library (the Comparer's, Ergopti by default or the one of `?layout=`) and
types in a text area; the browser types that layout by its physical keys,
its four levels and its dead keys, keyboard and screen-reader accessible.
`/ergopti/utilisation` redirects to `/studio/essayer?layout=ergopti`, its
anchors (`#input-text`, `#keyboard_emulation`) handed on to the frame; the
Disposition Ergopti's « Essayer » link and the Studio tab bar open it. No
compatibility beyond the redirect. Agent choices inside the decision: the
former emulator (`apps/site/src/web/lib/keyboard/KeyboardEmulation.js`) knew only Ergopti's
visualization file and its six dead keys, so its text-area behavior (typing
at the caret, Tab leaving the field, Backspace, a waiting dead key) moved to
`layout_try/typing.js`, which reads any library layout; the former page's
Ergopti+ extras (the ★ text replacements and its replacement list) went with
the page. The maintainer settled them on 2026-11-22: the site lists every ★
replacement by section (since 2026-12-22 on `/ergoptia/text-expansion`), read at build
time from the magic key catalogue the drivers load (the neutral
`magickey.toml` and each language pack `_index.toml` declares), never a copy;
the site shows ★ as written in the data. The Studio tab stays layout only.

## The site reads in English where Ergopti+ does (2026-11-21)

Superseded on 2026-12-24: every page of the site is in English and in French, its
words in the two files of `apps/site/src/web/lib/i18n/locales/`, and the pages this
entry names forward to them. Kept for its reasons.

The maintainer chose to translate now. The ten Ergopti+ sections that were
French only, the accessibility statement (`/accessibilite`) and its settings
dialog (`A11ySettings.svelte`) go through the Ergopti+ `t()` dictionary
(`apps/site/src/web/routes/ergopti-plus/locales/en.js`, keyed by the French source); none of
them carries a section-level `lang="fr"` any more (French example words keep
their own). The statement restores the Ergopti+ language choice and offers its
toggle; the dialog follows it with `lang={i18n.lang}` inside the French site
header. `tools/test/test-site-languages.cjs` fails when a French-only section comes
back under the English page, so a new section is written through `t()` from the
start. The rest of the site keeps no locale system; the 21 locales stay the
apps' own.

## The legacy Ergopti+ page is retired (2026-11-21)

The maintainer removed `/ergopti-plus-old` and the « Ancienne version de cette
page » link. The old address is a prerendered 308 redirect to `/ergopti-plus`
(`apps/site/src/web/routes/ergopti-plus-old/+page.js`, the `/editeur` pattern), exercised by
`site-structure.playwright.cjs`'s redirects; it is no site page in
`tools/ci/release/site-artifact.cjs`. Do not restore the old content.

## A switch for the screen-reader notices of the previews (2026-11-21)

The maintainer asked for a menu row that can silence the tooltip notices. The
hotstring previews and the finished AI predictions are still said only while
a screen reader runs (Windows `SPI_GETSCREENREADER`, VoiceOver, Orca), and
`hotstrings.preview_announcements` (default on, three OS, labels in the 21
locales) turns them off. It is the preview menu's last row, in its own
section after the colors and glyphs (`menu.preview_announcements_control`). Each
announce path reads it: Windows `_TooltipAnnouncePresented` through
`HSE_PreviewSwitchCurrent`, macOS `renderer.announce` through the tooltip
config's `announcements_enabled`, Linux `graphics_renderer.describe_window`,
which keeps the tooltip role instead of the notification Orca speaks. The other
spoken surfaces (the WPM widget, the spotlight, the banners) follow the screen
reader alone.

## High contrast and the heatmap order stay as built (2026-11-21)

The maintainer kept the second accessibility pass's other choices: the
heatmap table lists keys by value, largest first, not in board order, and the
system's « increase contrast » (`prefers-contrast: more`) does not switch the
Studio frames to the black-and-yellow theme, which stays the site setting's.

## A pair's tap under the navigation layer lifts it, then restores it (2026-11-21)

Decided by the maintainer on 2026-11-21 (THD-1,
`docs/audits/platform-parity/2026-11-10-tap-holds/report.md`), with Linux as
the reference: a key combination's tap struck while its first key holds the
navigation layer runs out of the layer, and the layer comes back after the
action while that key still holds it. Windows `_KeyCombinationRunTap` turned
the layer off until the layer key was pressed again; macOS left
`layer_active` set. Now: Linux `combination_lift` / `combination_restore`;
Windows `_KeyCombinationRunOutOfLayer` (it lowers `LayerEnabled` but keeps
`_TH_LayerOwner`, so a release during the action still closes the owner, and
never restores a closed owner); macOS `tap_out_of_layer` in the Karabiner
generator (F19 and `layer_active` 0, the action, F20 and `layer_active` 1,
each gated on the layer being on before the list; a repeating tap-only pair
restores at its second key's release, gated on its own lift variable and the
first key still held). Regressions: `pair-tap-layer-restored` (AHK and macOS).

## A key combination's own tap takes the strict threshold (2026-11-21)

Decided by the maintainer on 2026-11-21 (THD-2): a key combination's own tap
is judged on the second key's strict tap-hold threshold on the three OS, the
shared pair policy that macOS and Linux follow. Windows gave it the lone tap
window (`tap_holds.lone_modifier_tap_max_ms`) whenever the pair's hold was a
modifier, because `TapHoldOwnImmediateModifier` grants that window to a key
pressed alone; `KeyCombinationFire` now refuses a pair tap whose
`elapsed_ms` passes the threshold, for a modifier hold and a layer hold alike.
The lone window keeps applying to a key pressed alone. Regression:
`thd-2-strict-pair-tap` (`test_key_combinations.ahk`).

## A layer key under a pair's layer hold cancels its tap (2026-11-21)

Decided by the maintainer on 2026-11-21 (THD-3): a key struck under a key
combination whose hold is the navigation layer cancels the pair's tap on every
OS, as the shared pair policy (`packages/features/tap-hold/src/common/engine/key_combinations.lua`,
`activity`) and Karabiner's `to_if_alone` already did. Windows
`TapHoldOwnImmediateLayer` judged that tap on its release time alone (a
defect); it now takes an optional `CancelTapFn`, which the pair's `own_layer`
port fills, as `TapHoldOwnImmediateModifier` does. Since 2026-12-29 both holds
of a pair ask `_KeyCombinationHoldWatch.CancelTap`: the tracker, the key history
(a key the layer hides never reaches the tracker) and the first key let go before
the second. Windows replays `key_pairs/owner_vectors.json` with both holds. The keys' own layer hotkeys keep asking the tracker in
`TapHoldDispatchTap`. Regression: `pair-layer-hold-activity`.

## The macOS thumb Backspace follows BackSpaceLogic (2026-11-21)

Decided by the maintainer on 2026-11-21 (THD-4): left Command tapping
Backspace deletes what Windows' `BackSpaceLogic` (now in
`keyboard/engine/keys/constants.ahk`) and the Linux engine's `lalt_backspace_chords`
delete under the keys held: Forward Delete under Shift or the one-shot right
Option (sticky_shift); a word back under Control; a word forward under
Control and Shift, or Control with the one-shot key. macOS deletes a word with
Option (Option+Backspace, Option+Forward Delete), where Windows uses Ctrl. The
Karabiner generator gives that tap one manipulator per variant
(`thumb_backspace_variants`), claiming the flags it reads so they are lifted
around the deletion, as TextPressKey lifts them; the variants are marked
`KEEPS_OWN_FLAGS` so the control-output rewrite's exact-modifier split keeps
their flags. `packages/features/tap-hold/tests/common/unit/tap_hold/thumb_backspace_vectors.json` pins
the three drivers; add any new variant there first.

## The left thumb types on one key (2026-11-21)

Decided by the maintainer on 2026-11-21: on a real keyboard the left thumb has
no useful second key (it is Alt, or Cmd on macOS; the other keys are further
away and uncomfortable). This settles the agent's 2026-11-19 « left thumb's
second key »: NonConvert stays the left thumb's own key, and no second left
thumb key is a typing key, on any board, the ErgoDox included.

- The ErgoDox's four other left thumb keys (`LeftThumbUpperOuter`,
  `LeftThumbUpperInner`, `LeftThumbMiddle`, `LeftThumbLower`) are
  `idle_thumb_keys` in `analysis_model.json`: no thumb keys, left off every
  board by `keyboard()`, so a layout's characters there are unsupported. The
  KLA reader and writer still read and write them.
- On every board a layout's left thumb types on one key (`leftThumbKey` in
  `analysis_engine.js`): the left thumb key it types its space on, else the
  one it rests on (NonConvert, then the space bar) when it uses it, else the
  one it uses. `boardFor` takes its other left thumb keys off the board
  (missing keys, unsupported characters) and the optimizer offers no place
  there (`spareThumbKeys`). A left thumb SFB can no longer happen; the right
  thumb keeps Convert, KanaMode and AltGr.
- The layouts that need two left thumb keys besides the space (Cahi, Chia,
  Uhia, Ucieatron, SNTH's KLAnext file) stay out of the library for good.

Why: scoring a key the thumb cannot comfortably reach would reward layouts
nobody can type. Proof: of 17,226 layout × keyboard × corpus rows (783
layouts, eleven keyboards, both French corpora) only three ErgoDox layouts
moved (Nemolivier, then Don Quichotte): Maks Ex −25.74 → −24.16 and
−21.41 → −18.77, Adextre 12.67 → 12.19 and 13.16 → 13.11, Enne P 111 69
−75.33 → −75.47 and −78.52 → −78.66. `test-layout-analysis-engine.cjs`
section 17 (`left-thumb-one-key`) and `test-layout-optimizer.cjs` pin the
rule. Do not re-add a left thumb key as a typing key.

## Hotstring cascade parity: HCD-1, HCD-2, HCD-4, HCD-5 (2026-11-21)

Decided by the maintainer on 2026-11-21, from
`docs/audits/platform-parity/2026-11-11-hotstring-cascade/report.md`:

- HCD-1, an expired winner fires nothing. The matcher picks its winner by
  length then priority first, and only then asks that winner's expansion delay;
  an expired winner fires nothing and no shorter or lower rule whose delay still
  allows it fires in its place, on the three OS. Only the magic key's
  fallbacks (repeat, @-combo) remain. macOS changed: its typed path
  (`run_trigger_checks`) and its cascade (`pick_cascade_step`) filter the
  candidates on their group only and ask the delay of the winner
  (`delay_gate` of `try_auto_expand` / `try_terminator_expand`). Pinned by
  `packages/features/hotstrings/tests/common/unit/expired_winner.cases.json` on the three OS.
- HCD-2, a bare `:` or `;` ends a trigger on the three OS; the no-break space
  the Ergopti layout types before them is still looked past and replaced. Why:
  the user is responsible for the hotstrings they create. Windows
  (`hotstring_match` in `matcher/match.ahk`) and the shared engine
  (`select_match`) changed; macOS already did so.
  `test-hotstring-bare-colon-catalogue.cjs` proves on the shipped catalogues
  that no end-character rule rewrites text a bare colon follows: none holds a
  digit or a colon, and the only ones a URL scheme or a drive letter reaches
  (`r`, `ssh`, `vscode`) only re-case it, which a case-insensitive URL scheme
  or drive letter tolerates; a new such rule fails the gate until reviewed.
  Pinned by `packages/features/hotstrings/tests/common/unit/end_character.cases.json`.
- HCD-4, the personal `@` tags and combos wait the dynamic category's
  expansion delay on the three OS, as Linux did since `e64e7faa6`: Windows
  gives the registered tags and the fire-time combo `_DynamicHotstringDelay()`,
  macOS asks `dynamic_rule_within_delay("personal_info", ctx.elapsed)` at the
  magic key; an expired tag fires nothing.
- HCD-5, a personal tag follows the typed case, one field per letter, the way
  a word hotstring follows mot / Mot / MOT: a lower letter types its field as
  stored, an upper letter in capitals (`@abc` « aaa bbb ccc », `@aBc`
  « aaa BBB ccc », `@ABC` all capitals, `@Np` « NOM Prénom »). A letter alias
  is case-insensitive; a named tag (`@iban`, `@IBAN`) types its value as
  stored, since it names a field, not a letter. One rule:
  `packages/features/hotstrings/src/common/personal_info/tags.lua` `cased_value` and its
  Windows twin `PersonalInfoTagCasedValue`, replayed by
  `common/tests/corpus/personal_info/tag_case_vectors.json`. This replaces
  Linux's exact-case one-letter rules (Linux and Windows now register one rule
  per typed case) and the case folding of Windows and macOS.

## A key chord runs a program launch and the monitor Alt-Tab (2026-11-22)

Decided by the maintainer on 2026-11-22 (« implémente le asap alors »,
replacing the KCD-2 answer of 2026-11-21): Windows and Linux run
`run_program` and `alt_tab_monitor` from a key-combination chord, as macOS
does through Karabiner. Only the shared `CHORD_REFUSED_EVERYWHERE` list (the
one-shot Shift) stays out of a chord;
`tools/test/test-chord-refused-actions-single-source.cjs` fails on any other
refusal.

- A chord runs under the binding of the pair that owns it
  (`combination__<pair>`), the binding its tap uses, so both share one
  program parameter.
- Windows: `ProgramActions_BindingSupported` admits `combination__` bindings
  and the launch snapshot reads the chord from `[mod_combos.config.<pair>]`
  `combo` (`_ProgramActions_StoredAction`), so a pair's tap can run a program
  too. `AltTabMonitor` needs no key state of its own.
- Linux: the gesture manager's `binding_action(binding, expected)` answers
  the pair's chord when its tap runs another action; the program and window
  owners then take the chord's owner guard (`capture_chord`) and read the same
  `[mod_combos.config.<pair>]` table.
- The reason `platform_reason.chord_runs_no_program_or_monitor_switch` and the
  `chord_reason_<os>` fields of `actions.toml` are gone.

## Key combinations: one behavior on the three OS (2026-11-21)

Decided by the maintainer on 2026-11-21 (KCD-1 to KCD-8 of
`docs/audits/platform-parity/2026-11-17-key-combinations-bindings/report.md`).
No migration was kept: an old macOS `[mod_combos] enabled = false` now turns
off only the chords.

- KCD-1: « Copy tap → combo » under symmetry writes each order's own chord on
  the three OS, the shared `plan_chord_copy` rule; Windows
  `KeyCombinationChordCopyRows` follows it. Vectors:
  `packages/features/tap-hold/tests/common/unit/tap_hold/key_combination_chord_copy.json`.
- KCD-2: a program launch and the monitor Alt-Tab run in a chord on the
  three OS; superseded on 2026-11-22 (see « A key chord runs a program launch
  and the monitor Alt-Tab » above), the first answer grayed them on Windows
  and Linux.
- KCD-3: a refused `[mod_combos]` delay or a non-boolean `enabled` is
  reported and the declared value applies on Linux, as on Windows and macOS;
  the chords no longer all turn off.
- KCD-4: the Linux menu offers the one-shot Shift as a pair's tap; a chord
  still refuses it everywhere.
- KCD-5: under symmetry the macOS menu lists every ordered pair with its own
  tap and hold; only the chord row is shared, with the pair that owns it.
- KCD-6: `category_enabled.key_combinations` is the master switch on the
  three OS and `[mod_combos] enabled` covers only the chords.
- KCD-7: Linux admits a pair or a chord whose keys are on two keyboards. The
  engine combines the presses of different devices; each key is still
  released on the keyboard that pressed it, and the grab and privacy rules
  are unchanged.
- KCD-8: every menu lays out the pair rows the Windows way: one submenu per
  first key, then « First + Second : summary », the pair's own menu in the
  order tap, hold, chord. The summary names each assigned slot in that order,
  chord included, joined by « / », or « disabled » when none is (the
  maintainer confirmed the chord's name in the text on 2026-11-22, for example
  « Copier / Ctrl / Coller »):
  `packages/features/tap-hold/src/common/engine/combination_labels.lua` `summary` and Windows
  `KeyCombinationPairSummary`, both replaying
  `packages/features/tap-hold/tests/common/unit/tap_hold/key_combination_pair_rows.json`.

## The number-row XCTest cohort selects through the shared fixture (2026-11-21)

Decided by the maintainer on 2026-11-21: the renewed image of
`NumberRowSourceProbeTests.swift` prepared on 2026-11-19 (held candidate
685cec9b89) is accepted. The suite selects through
`KeyboardSourceSelectionFixture` and the launcher's headless role instead of
calling `TISSelectInputSource` in the XCTest process, which left HIToolbox's
current layout stale 3 times in about 5,900 steps. The pin of
`tools/diagnostics/macos/number-row/number_row_current_test_causal.py` moves with it:
`CURRENT_TEST_SHA` 769b8165...d9d64ca, `CURRENT_TEST_BLOB` 7b09f33223,
`CURRENT_ASSERTION_LINE` 339, the test row of
`fixtures/number-row-current-test/build-inputs.json.raw` and its
`ROSTER_SHA`. The review and its approval record are committed beside the
roster (`test-source-review.json.raw`, `test-source-approval.json.raw`). The
complete local build approval (all 145 inputs) was not part of the decision
and is not issued. Rejected: keeping the in-process selection and accepting
its rare stale restores.

Renewed by the maintainer on 2026-12-30: the shared tree's new name changed one
line of the suite, the corpus path (`_shared/tests/…` became `common/tests/…`,
056f3b2160). `CURRENT_TEST_BLOB` is 157fee6c27, `CURRENT_TEST_SHA`
844bdfae...7c9bd2; assertions, methods and the causal line are unchanged.

## The agent's open choices up to 2026-11-21 are validated as built (2026-11-21)

Decided by the maintainer on 2026-11-21, with no code change: each choice below
was implemented by an agent and stays as it is.

- Questions of the 2026-11-15 hand-off: the layout names keep the agent's
  casing (BEO, INTS, UCIEA, AHEI, MTGAP-T, CTGAP 3); dead keys keep their
  marker style (`key-legend-dead`: accent color and corner mark); split and
  ortholinear boards keep their ISO ticks. The identity gate's false positive
  on PDF root trailer keys was not part of this decision and stays open.
- The former « Agent decisions to review » list, as a whole: a transform whose
  field changed after its Ctrl+C restores the saved clipboard; one
  `sticky_altgr` covers AltGr and Kana and the shipped AltGr key keeps its Tab
  tap; the value limits of the
  [inventory](../../apps/ergoptia/docs/design/value-validation-inventory.md) (LLM temperature 0 to
  1.3, context length 80 to 4000, CapsWord idle timeout at most 3600 s, URLs
  at most 2048 characters, the updater interval's snap-to-preset rule,
  `tap_holds.sticky_timeout_ms` up to 2147483647 ms, each family's row
  decision); Kana keeps AltGr in a KLC when its key is Right Alt; the Ergopti
  Studio choices (one page per window, the menu row after « Keyboard layout »,
  the editor's tab bar, the key-color selector and its green-to-red scale,
  the Comparer's colors, folding and share wording, one fingering profile per
  keyboard model, downloads into the Downloads folder, the KLA JSON and
  Kalamine TOML exports, the source's `nav` layer as the one navigation
  source with `layers.toml` its compiled form); the GNOME extension's
  `org.ergopti.InputSource1` admitting any session-bus client and GTK 3
  Compose setting only `GTK_IM_MODULE` from the user installer; a pending
  system dead key staying the OS's state across a pause, with the pause and
  resume notices kept; every Windows notice through `NotifierSend`, silent
  unless it played the system sound before; GSD-1 (the macOS x1 swipe firing
  twice for a right-then-left touch) kept and HCD-3 (one field for the named
  personal tags on the three OS); no `input.latency` span on Windows and no
  cache for the Linux `migrations.toml` parse.
- « Configuration rows outside a reload »: question 1 option a with the
  locale on option b, question 2 option a (entry « An absent `[script]` row
  reads as its default on macOS and Linux, the locale excepted » below).
- The Optimizer's change penalty: « Libre » (weight 0) stays the preset
  chosen first, the presets stay « few changes » 3, « balanced » 1 and « free »
  0, with the slider up to 5 and « at most 6 changed characters » when the
  limit is switched on, a letter and its capital counting once
  (`score_weights.json` `change_penalty`).
- « An existing layout would do the job »: its gap stays in points (2, entry
  « The Optimiser's small gap stays 2 points » below), not in % of the run's
  gain, and the similarity display stays as built (weighted same-key share
  first, the unweighted share beside it, five alike layouts).
- The site placements of 2026-11-14 (fb510e1113, f555c231e5) are approved,
  except that the « Essayer » page (`/ergopti/utilisation`: online typing and
  text replacements) becomes a tab of Ergopti Studio; another agent implements
  that move.

## Closing an update's window does not stop the update (2026-11-21)

Decided by the agent on 2026-11-21, to review by the maintainer (UPD-05 in
`docs/audits/platform-parity/2026-11-21-update-windows/report.md`, the
maintainer asleep), with Windows as the reference: once the user consented to
an update (Update, Install), closing the window that shows its download only
hides it. The download goes on, the install follows, and only the window's
Cancel button stops it, on the three OS:

- Linux: the install is admitted by the offer's own consent
  (`updater/ui/update_check.lua` `admit_install`), never by the download
  window's document, which a close retires; an update whose window could not
  open installs too. `download_window/bridge.lua` no longer exports an install
  admission.
- macOS: the Sparkle download panel's close box hides it
  (`CatalogUpdateUserDriver` `downloadHidden`); the extraction, the ready
  prompt, or the menu's update row shows the update again. Closing the
  checking panel still cancels the check: nothing was consented yet.
- Windows: no window owns the install; this is the behavior the two others
  now follow. Its download window (UPD-07, `UpdateDownloadProgressWindow`)
  keeps the rule: its close box only closes it, its Cancel cancels.

No compatibility path was kept (the maintainer asked for clean breaks, Linux
has no users).

## A row that names a release installs it with no second prompt (2026-12-20)

Decided by the maintainer on 2026-12-20 (macOS field report, v1.2.1-dev.7):
« Mettre à jour vers vX » (`menu.about.update_now`) and the update-check
window's Update button are the decision. They start the install of that
release; only its progress and a truly needed quit confirmation may follow.
On macOS they send `ergoptiplus://updater/install/<channel>/<tag>`
(`UpdateLauncher.request_install`); the launcher's user driver answers
Sparkle's found update for exactly that version with Install
(`UpdateInstallConsent.decide`) and offers any other version with the normal
prompt, logging why. « Vérifier les mises à jour » and the new-release
notification keep the prompt. Windows (`_Updater_ActivateCachedRelease`) and
Linux (`update_check.download_offered`) already installed straight from the
row. Do not route a consented row back through a plain check.

## The magic key is a configured character (2026-11-21)

Decided by the maintainer on 2026-11-21 for Windows, macOS and Linux
(« touche ★ / touche magique »). It supersedes the modifiers + ★ save of
2026-11-20 (TODO BND-1, BND-2) and the conditional editor shortcut of
2026-10-02.

- The magic key is the character of `hotstrings.trigger_char`, set in a
  one-character input box, never a physical key position: the user-chosen
  physical key (`hotstrings.magic_key_source`, its capture and candidate
  list) and the Windows detection character (`magic_key_source_char`) are
  gone, and since 2026-11-22 so is the `replace` section (below).
- Its default follows the layout that types: « ù » on AZERTY, « ; » on
  QWERTY, the manifest default « ★ » elsewhere. One source:
  `packages/features/hotstrings/catalog/common/magic_key.json` (`layout_families`, probed on the
  base level of named keys), read by `packages/features/hotstrings/src/common/magic_key_rules.lua`
  and `packages/features/hotstrings/src/windows/data/magic_key.ahk`, replaying
  `packages/features/hotstrings/tests/common/unit/magic_key.cases.json`. Linux accepts any
  one character, as Windows and macOS do.
- Hotstring data (catalogues, extensions, personal files) always writes the
  real ★; each driver replaces it by the configured character at runtime.
- Every UI shows « ★ (configured character) », « ★ (ù) », never a bare ★
  for another character and never that character alone: menus, tooltips,
  previews, the hotstring editor. The locale keys listed in
  `literal_marker_keys` name the real ★ (the CapsWord delimiter, the ★ option,
  the key that types ★) and keep it. Studio shows layouts, not the magic key.
- Removed: modifiers + ★ → modifiers + S (`layout.ctrl_magic_save`,
  `shortcuts.keys.cmd_star`, `magic_key_save_core.lua`) and the hard-coded
  « Win+★ / Ctrl+★ opens the hotstring editor » (`shortcuts.keyboard.magic_editor`).
- Only a layout with a key that types ★ at its base level ships a default
  shortcut: Win+★ (`meta_star`, Super+★ on Linux) and Ctrl+★ on macOS
  (`secondary_star`) open the hotstrings editor. They are ordinary slots of
  the « with Win » / « with Ctrl » submenu, which the user may clear; a layout
  without such a key binds nothing. Policy: `packages/features/shortcuts/src/common/engine/star_slot_core.lua`
  and its AHK twin, replaying `star_slot_vectors.json`.
- The accented-letter shortcuts (é è ê à) gain the key that types ★ at its
  base level (`shortcuts.star`, off by default, letter « s »): a user who wants
  Ctrl+★ to act as Ctrl+S turns it on. macOS keeps the accented reason: its
  layout file owns the Command layer.
- No other shortcut defaults to an AI prediction or to the hotstring editor.

Completed by the maintainer on 2026-11-22 (QCM), on the three OS:

- The `replace` section (`hotstrings.magic_key.replace`, « Transformer la
  touche J en touche ★ ») is gone with its data: the Ergopti extension's
  `[extension.magic_key]` declaration and `magickeyreplace.toml`, the
  scanners' and the index builder's reading of it (a published manifest that
  still declares one is refused), the emulations' remap of that key and its
  tests. Nothing is remapped to ★: the magic key is only the configured
  character, and an emulated Ergopti+ layout types its own ★ on KeyC.
- No recommendation binds an AI prediction either: Win+Space / Super+Space
  (`meta_space`) and Ctrl+Space on macOS (`secondary_space`) recommend
  `none`, so the onboarding « recommended » setup no longer assigns them.
  `tools/test/test-defaults-single-source.cjs` fails on any default or
  recommendation, per OS included, that binds an `llm_*` action or the
  hotstring editor outside the ★ key's slots.

## The Backspace undo counts per host, not per perceived character (2026-11-19)

Decided by the maintainer on 2026-11-19: undoing an expansion keeps the
measured per-host Backspace count (`HSE_BackspaceSegments` with the family of
the focused control: Win32 Edit, RichEdit, Chromium; vectors in
`packages/features/hotstrings/tests/common/unit/backspace_step.cases.json`, see
`project-backspace-steps-per-host` in `text-input-and-config.md`), not the
perceived-character (grapheme) count `dev` had: one Backspace erases a
different span in each host, so a grapheme count leaves accents or emoji parts
behind in an Edit and erases too much in Chromium. A new host is measured into
the vector file before it gets its own count.

## Library licenses: Optimot and Dvorak-fr stay, credited (2026-11-19)

Decided by the maintainer on 2026-11-19: the Studio library keeps Optimot (from
optimot.fr's 1.8.0 Linux driver, CC BY-NC-SA) and Francis Leboutte's Dvorak-fr
(xkeyboard-config `symbols/fr`), each credited with its author and source. Only
the arrangement is re-encoded (keys, levels, dead-key compositions), never the
original files, as `packages/analysis/analyzer/docs/layout-analysers/report.md` records. Do not
drop either for its license again without a changed license or a request from
its author.

## The percent sign follows each language's convention (2026-11-19)

Decided by the maintainer on 2026-11-19: a percentage is written as its
language writes it: `12.3%` in English (no space, decimal point), `12,3 %` in
French (no-break space before the sign, decimal comma), and each other locale
its own convention. A shared formatter or locale string decides it, never one
format hard-coded for every language.

## The Python XKB converter keeps JIS and ABNT parity (2026-11-19)

Decided by the maintainer on 2026-11-19: `keylayout_to_xkb.py` keeps reading
`mac_keycodes.json` `extra_keys` (Yen, Ro, the keypad comma: macOS 93, 94 and 95) as optional keys, as the Lua converter does, and writes one only when a
layout types on it, so every shipped layout keeps its bytes. The Lua converter
is the one the Linux driver and the Studio exports run, and two converters
that place different keys would make `test-keylayout-canonical-parity.cjs`
meaningless for JIS and ABNT layouts; that gate checks both read the same keys
for every convention.

## Sequential mode is a request plan input on every OS (2026-11-19)

Decided by the maintainer on 2026-11-19 (PPT-03): `llm.generation.sequential_mode`
is read on Windows and Linux too, through the shared request plan, as macOS
reads it. `packages/services/ai/src/common/engine/request_plan/batching.lua` `plan(batch_profile,
requested, sequential_mode)` and its Windows twin `LLM_RequestPlanBatching`
return `concurrent`: whether the calls of one request may overlap (never for a
batch or a single call, never with the switch on). macOS dispatches on it,
Linux reads the switch through `ai/engine/settings/settings.lua`, Windows
through `LLM_Engine_SequentialMode` (`Features["llm"]["generation"]`), and the
shared `request_plan_batching_vectors.json` is replayed on the three drivers.
No backend overlaps calls today (every macOS `fetch_parallel` is its
`fetch_sequential`, the Windows WinHTTP client is single flight, a Linux
backend serves one request at a time), so the switch reorders no request on any
OS; a backend that starts overlapping calls must read `concurrent`, not its own
copy of the rule.

## Dead rolls and Windows personal switches are removed (2026-11-19)

Decided by the maintainer on 2026-11-19 (PPT-01, PPT-02): the
`hotstrings.rolls.chevron_greater` (`>%` to `>=`) and `chevron_less` (`<%` to
`<=`) rolls and the five built-in `shortcuts.personal.*` switches
(`laptop_broken_key`, `mouse_drag_window`, `mouse_tab_switching`,
`professional_environment`, `programmable_keyboard`) are gone from the feature
catalogue, the Ergopti `rolls.toml`, the locales, the examples and every
generated table. Config schema v23 (`migrations.toml`, step `v22_to_v23`,
corpus case `shipped_dead_rolls_and_personal_switches_removed`) deletes their
saved values on the three OS. The `[shortcuts.personal]` section itself stays:
it is the namespace a Windows `personal_shortcuts.ahk` fills at run time with
`RegisterPersonalFeature`, so a switch registered under another name keeps its
value. Do not restore the two rolls by section alone: macOS registers every
`rolls.toml` section that no stored value or manifest default switches off
(`registry_index.is_section_enabled`), so a section without its manifest row
would turn on by default there.

## Yubico Authenticator is a secure application (2026-11-19)

Decided by the maintainer on 2026-11-19 (SFC-04): the `yubikey_manager` row of
`packages/features/apps/catalog/common/secure_apps.json` names Yubico Authenticator on Windows and
macOS too, because it ships there and holds one-time codes. Windows lists its
process images: `authenticator.exe` (the Flutter build 6 and later, in
`C:\Program Files\Yubico\Yubico Authenticator\`) and `yubioath-desktop.exe`
(the Qt build 5); no `Yubico Authenticator.exe` exists. macOS lists the
display name `Yubico Authenticator`: the macOS rule matches display names
exactly, never bundle ids, so a bundle id there could not match. Google
Authenticator gets no Windows or macOS name (no desktop build) and KeePass no
macOS name (no native macOS build). `test-secure-apps-single-source.cjs` fails
when one of these identities is dropped; regressions `sfc-04` in the macOS
detector and the Windows adapter compliance suites.

## The layout menu: one menu, three sections (2026-11-19)

## The layout menu regrouped: emulation keeps its layers (2026-12-19)

Decided by the maintainer on 2026-12-19, superseding the sections of the entry
below where they differ (menu-layout-regroup-2026-12-19). The pause / resume
switch is a block of its own, between separators, and the layout manager with
its install rows is another. The emulation header holds what is emulated: the
layout to emulate, the Base/Shift and AltGr layers and the emulated rows, with
no separator between them. A separator, then « Réglages de toutes les
dispositions, système ou émulées » (`menu.layout.header_tuning`) holds what
acts on every layout: the number row, the game keys and the é è ê à shortcuts.
`tools/test/test-menu-no-duplicate-actions.cjs` pins that order.

## The layout menu: input sources, emulation, tuning (2026-11-19)

Decided by the maintainer on 2026-11-19. The tray root reads « 🎨 Ergopti
Studio… » then « 🌐 Dispositions et émulation » (`menu.layout.title`,
« Layouts and emulation »), on the three OS. The emulation overrides whatever
OS layout is installed and selected, and the shared layout settings are
emulation too, acting on the OS layout or on the emulated one (« les shared
settings c'est de l'émulation en fait, ça agit soit sur la dispo dans Windows
soit sur la dispo émulée. Donc inputs, émulation, puis tuning de dispo »). The
menu is ONE submenu; after Windows' switch and the scope's restore and clear,
it reads in this order on the three OS:

1. « Sources de saisie » (the approved `menu.layout.active_layouts` label): the
   OS layouts with the active one ticked and the switch to another, the pause /
   resume switch, Linux's Compose row (how GTK 3 composes the installed XKB
   layouts' sequences), « Installer ou retirer des dispositions… » (the layout
   manager, `menu.layout.manage`), the macOS `.bundle` rows and the Windows
   installer download. Each chooses, installs or feeds an OS layout.
2. « Émulation : remplace la disposition du système »
   (`menu.layout.header_emulation`, « Emulation: overrides the system
   layout »): « Disposition à émuler », the layout Ergopti+ types whatever OS
   layout is selected. The header says that it overrides that layout.
3. « Réglages de la disposition, système ou émulée »
   (`menu.layout.header_tuning`, « Layout tuning, system or emulated »): the
   base and AltGr layer rows (on by default, they choose the layers of the
   selected layout and do nothing under « None », decision of 2026-11-23;
   their labels say « of the selected layout »), « Rangées
   émulées » (the rows left to the OS layout while learning), the number row
   (`number_row_policy`, digits in direct access on the OS or emulated
   layout), the é è ê à shortcuts (Windows, Linux; they follow the key that
   types the letter in the active layout, and ★ since 2026-11-21). The former
   « Couches émulées » sub-header
   (`menu.layout.header_layers`) left: this header covers the two layer rows.
4. Last, past a separator and without a header, the rows that tune no layout:
   Linux's base layout (`base_layouts`, the physical qwerty / azerty family
   the finger map, metrics and heatmap describe; text capture follows the
   active XKB keymap whatever it says), the Karabiner virtual keyboard (macOS:
   the ISO / ANSI keyboard macOS sees for every remapped key, emulated or not,
   so it belongs to neither the emulation nor the tuning) and the menubar icon
   (macOS, the app's own icon).

Why one submenu: 15, 14 and 14 rows per OS; a split into emulation and
installed layouts would still need a third place for the tuning rows, add a
click to every action and push « Rangées émulées » four levels deep.

Duplicates removed: « Créer ou modifier une disposition… » (`open_layout_editor`)
opened Ergopti Studio, which the tray root's row opens (the layout manager's
« Layout editor » button still opens it on its editor tab, Windows included);
« Disposition personnalisée » (`custom_layouts`) listed on macOS and Linux the
registry layouts « Sources de saisie » lists with the same switch (the layout
manager still selects an installed one), and on Windows the emulated layout the
« Disposition à émuler » row already names.
`tools/test/test-menu-no-duplicate-actions.cjs` holds one row per action, the
root order and this section order (`LAYOUT_SECTIONS`). Action: a new layout row
goes into the section that answers its question (does it choose or install an
OS layout, choose the emulated layout, or adjust the active layout?), a row
that adjusts no layout goes last, and a row that opens Studio lives in the tray
root only.

## Layout score: graded costs (2026-11-21)

Decided by the maintainer on 2026-11-21 (« Barème proposé + réglable », the
scale active by default): the Studio's layout score moves from single
weights to graded costs, each a table of `score_weights.json` « grades ».

- An SFB costs by the rows its finger crosses: a two-row SFB (bottom to top)
  is worse than a one-row one (home to top).
- A skipgram is « un bigramme tapé avec la même main mais sur rangées
  différentes »: a same-hand bigram on two different fingers whose keys are
  on different rows. It is the `row_jump` metric, one metric for every row
  distance, graded by its fingers (adjacent > 1st and 3rd fingers >
  index and pinky, barely counted) times its rows (two > one); its weight is
  half the SFB weight (`sfb` 5, `row_jump` 2.5). One finger's move is an SFB,
  never a row jump, so nothing is counted twice. Order of badness: SFB 2 rows
  > SFB 1 row > adjacent fingers > 1st and 3rd fingers > index and pinky.
  > The cross-hand trigram reading of the first version was wrong and is gone;
  > the same-finger skipgram `sfs` keeps its single weight.
- The travel costs by finger: one key's move costs less with the index than
  with the pinky.
- Hand alternation keeps its weight and gets a switch (rewarded or not),
  on by default.
- Same-hand runs cost progressively (`hand_run`): each keystroke weighs the
  multiplier of the run it is in, an alternation ×1, three same-hand keys
  ×2, four ×3, and so on (one multiplier per length up to six keys, then a
  linear growth, all editable). « vacances » on Ergo-L, typed by the left hand
  alone, is the maintainer's example of a bad run.

The agent proposes the starting scale from Cyanophage, genkey, Oxeylyzer and
the Keyboard Layout Optimizer and ships it after the ranking-impact report
(`packages/analysis/analyzer/docs/layout-analysers/graded-costs-ranking.md`); every value is
editable in the Comparer's score settings and round-trips in its settings
file (version 3). `score_weights.json` is the one source; the flat grades
(`LAYOUT_ANALYSIS.flatGrades()`, `row_jump` and `hand_run` at 0) give the
former scores to the last bit. Action: a change of scale goes through
`score_weights.json`, `node tools/codegen/layouts/codegen-layout-analysis-data-js.cjs`
and a new run of `node tools/dev/measure/rank-graded-costs.cjs --all` for the report.

## Layout score: SFB travel and access weights (2026-11-19)

Decided by the maintainer on 2026-11-19: `sfb` is 5 and `sfb_distance` 0.26
(`score_weights.json`), so half of a 1 u SFB's cost is flat and half follows
its travel, weighted by finger (`same_finger_factor`); `altgr_usage` is 5 and
`dead_key_usage` 3, `modifier_usage` stays 0.5. Why: a long or pinky SFB is
worse than a short index one, which a flat weight cannot say, and a character
behind AltGr or a dead key costs more than the former weights said. These
defaults also choose the ways of typing, so the metrics of a layout that has
several ways to type a character move with them; the golden values were
recorded again.

`sfb_distance` 0.5 was applied first the same day, then replaced by 0.26:
0.5 made a 1 u index SFB cost 14.8 points per percentage point instead of
10, a pinky's Q to Z 39.6, and added the skipgrams' travel at half
(`SFS_DISTANCE_SHARE`), so every total dropped by 50 to 140 points
(Ergopti+ on Nemolivier 25.2 to −27.5). At 0.26 a 1 u index SFB costs 10.1
(5 + 0.26 × 19.6 mm), Q to Z 23.0, and a 1 u index skipgram 5.6 instead of
3 (Ergopti+ 25.2 to −2.9). Do not re-propose a flat SFB weight; tune these
two numbers instead.

## The ErgoDox model is complete, by KLA's convention (2026-11-19)

Decided by the maintainer on 2026-11-19 (« Complete the model »): the
`ergodox` board has every ErgoDox key, coded as KLA's ErgoDox QWERTY places
them (Minus and Equal on the inner number-row keys, Backquote, BracketLeft,
BracketRight and Quote below the letters), not as QMK's default keymap, and
the library's ErgoDox layouts may change their values. The keys with no
KeyboardEvent code are analysis-only codes (`board_only_keys`), never added to
`physical_keys.json`; a letter on a Shift key is its tapped character
(`LeftOuterBottom`, `RightOuterBottom`, QMK's mod-tap), Shift staying there
(the last two choices by the agent, to review). Why: most files follow KLA's
convention, so the reader and the board agree on one place per character,
and the drivers' registry keeps only keys a driver can bind. Do not move the
ErgoDox codes back to QMK's places or name these keys after F13–F24, Tab or
CapsLock; a new board's extra keys take board-only codes too
(`packages/analysis/analyzer/docs/layout-analysis.md`, « ErgoDox keys »).

## The Optimizer's small gap is 0.56 % of the mark (2026-11-24)

Decided by the maintainer on 2026-11-24, with the QWERTY index: the Optimizer
says an existing layout does the job of the one it found when the optimized
mark leads the best existing one by at most `similar_mark_gap` (0.56 %,
`analysis_model.json`) of that mark, no longer by 2 score points. 0.56 % is
the former 2 points (confirmed on 2026-11-19) on Don Quichotte with the
default settings: 2 points are 1.104 marks there, 0.56 % of Ergopti+'s
195.93 (0.57 % on Swann, 0.55 % on Nemolivier;
packages/analysis/optimizer/docs/layout-optimizer.md, « Existing layouts »). The similarity display
stays as built (maintainer, 2026-11-21).

## Thumb keys: rest, travel, letter pairs and thumb SFBs (2026-11-19)

Decided by the maintainer on 2026-11-19 (« attention on a position de repos
thumb mais après il y a travel distance aussi, et même SFB des pouces, par
exemple si e et espace sur le même pouce »):

- A thumb's rest keys (its home key and `thumb_rest_keys`) cost no travel;
  every other thumb key costs its distance from the nearest of them
  (`board.reach`).
- A character on a thumb key takes part in the pair and trigram metrics like
  a finger's key (rolls, hand changes, alternation, redirects). Only the
  space stays out, as before: the shared bar and the thumb key a layout types
  its space on (`board.outOfPairs`, set per layout by `boardFor`). A thumb
  pair is never a scissor, a lateral stretch or a row jump: the thumbs' keys
  lie below the fingers' rows.
- Two consecutive presses of two different keys of one thumb are a thumb SFB,
  with its travel (the thumbs' `same_finger_factor` is 1): a letter and the
  space on the same thumb (« e » then space, space then « e »), or two thumb
  letters of one thumb (the right one's, since 2026-11-21).
- The space's thumb: a layout that types it on a thumb key uses that key's
  thumb; the shared bar keeps the fingering's thumb (`Space` → `lt`, the
  left one; the right one on the Kinesis), the convention since 2026-11-14.

Why: a thumb letter's rolls and hand changes are real typing, and a thumb
pressing two keys in a row is as slow as any finger doing so. Proof kept by
the tests: the 660 library layouts without a character on a thumb key keep
every metric and score, bit for bit, on both French corpora and eleven
keyboards; `test-layout-analysis-engine.cjs` section 17 pins the rules on
tiny texts, and `test-layout-optimizer.cjs` checks the incremental objective
with letters on the Corne's thumbs. The left thumb types on one key since
2026-11-21 (« The left thumb types on one key »), so a thumb SFB is now the
right thumb's only.

## Windows layout DLLs come from CI and the website (2026-11-17)

Decided by the maintainer on 2026-11-17 (asked 2026-11-16): the layout DLLs must
be buildable from CI and from the website, which use the compiler-free
`kbd-dll` generator (`tools/kbd-dll.cjs`, x86/x64/ARM64/WOW64 images). The MSVC
builder `build_windows_keyboard_layout.ps1` stays strict: it requires the four
toolsets and refuses before compiling when one is missing, so a package never
lacks the ARM64 image the installer may copy. A PC without the ARM64 C++ tools
checks the CI-built package (`Ergopti_windows_layout.zip`) rather than adding a
partial local build.

## Hotstring short entry forms load everywhere (2026-11-12)

Decided by the maintainer on 2026-11-12 (HSE-002): a bare-key entry
(`par = { output = … }`) and the simple form (`"bbq" = "text"`, a word
hotstring with an end character, case-conform and final) load on every OS.
The shared `toml_codec/reader.lua` accepts them only in a section the
document's `[_meta] sections_order` lists, so `constants.toml`, the tap-hold
defaults and the tooltip configuration parse as before. Windows'
`HS_EntryPattern` (`core/text/engine/toml/loader.ahk`) also takes an inline-table
entry in any key order or with only `output`, each missing flag false.
Regression `hse-002-short-entry-forms`.

## A no-break space counts as a space inside a trigger (2026-11-12)

Decided by the maintainer on 2026-11-12 (HSE-003): a trigger with an inner
space fires when typed with U+00A0 or U+202F there, on every OS; a trigger
starting with a space (a word-boundary guard) keeps its own. macOS
(`add_with_space_variants`), the shared engine and Windows
(`HSE_NoBreakSpaceVariants`, cased and literal families) register the
variants. Regression `hse-003-nbsp-trigger`.

## A letter magic key follows the word's case (2026-11-12)

Decided by the maintainer on 2026-11-12 (HSE-004), following Windows: with a
letter as the magic key (`a`), `BTWA` expands to BY THE WAY and `BTWa`
fires nothing; the Title form keeps the key lowercase (`Btwa`). macOS
registers the UPPER variant with the uppercased key and resolves a
Shift+magic press against the uppercase star mappings (never the letter
repeat). Regression `hse-004-magic-key-case`.

## App Cloner clones of VS Code variants keep their own folders (2026-11-12)

Decided by the maintainer on 2026-11-12 (BAP-004): a VSCodium or VS Code
Insiders clone links its own settings and passes its own extensions folder,
not VS Code's. `packages/features/apps/catalog/common/app_cloner/families.json` vscode `user_folders`
names them per executable (`settings` under the platform's configuration
folder, `extensions` under `{home}`) and marks the replaced argument
`user_folder: "extensions"`; the change is additive, so the current AHK reader
keeps working. macOS (`clone_app.sh`, variant from the bundled CLI) and Linux
(`app_cloner_core.lua`) and Windows (`AppCloner_UserFolders`) read it.
Regressions `bap-004-vscode-variants`.

## The Linux Encryptor opens only .enc files by default (2026-11-12)

Decided by the maintainer on 2026-11-12 (BAP-008): Linux writes two Encryptor
desktop entries. The visible one opens the dedicated type of
`packages/features/apps/catalog/common/encryptor/format.json` `mime_type`
(`application/x-ergopti-encrypted`, declared on `*.enc` by a shared-mime-info
package) and is made its default opener with `xdg-mime`; a `NoDisplay=true`
entry declares `application/octet-stream` and is never made a default, so «
Open with » still offers it for any file, as Windows' Send To does.
Regression `bap-008-encryptor-entries`.

## A late macOS layer regeneration failure is notified (2026-11-12)

Decided by the maintainer on 2026-11-12 (LEH-003): the macOS navigation layer
editor still closes as soon as Karabiner accepts the regeneration; a
regeneration that fails later sends an error notification through
`infra.notifications` (the window title and `layer_editor.apply_failed`).
Windows and Linux apply synchronously before their window closes, so they
have no late failure. Regression `leh-003-late-regeneration-failure`.

## The App Cloner item to open is validated alike everywhere (2026-11-12)

Decided by the maintainer on 2026-11-12: the item a clone opens follows the
macOS `validateOpenArg`: a path, absolute or under « ~ » (expanded), must
exist; anything else needs « :// » or Teams' `msteams:/l/` and
`msteams:/calendar` forms, so « https:/x » and « localhost:3000 » are refused.
Linux follows it since BAP-005, Windows' `_AppCloner_InvalidOpenItem` too.

## A pause stops typing, not configuration (2026-11-12)

Decided by the maintainer on 2026-11-12 (EDD-1), then sharpened the same day
into a « real pause »: while the driver is paused, configuration stays fully
available and nothing that acts on typing is active.

- Allowed while paused, on every OS: every menu setting, adding and deleting
  hotstrings, every editor save, and installs (layouts, AI models through
  Ollama or MLX, apps). An editor window already open when the driver is
  paused keeps saving. A menu's whole-scope « restore recommended » and
  « clear », the Configuration menu's included, run while paused.
- Stopped while paused: everything that acts on typing or input, meaning
  hotstrings, layout emulation, tap-holds, layers and chords, shortcuts and
  gestures, and AI predictions with what serves them live (prediction
  streaming, warmups, the local inference server used for predictions, and
  the activation pause owner itself).
- A setting changed during a pause applies on resume, not before.
- Shortcut slots (decided by the maintainer on 2026-11-14): a script chord,
  a keyboard slot or the editor shortcut changed while paused is saved at once
  and takes effect only on resume; the chord that resumes stays the one active
  when the pause began, also when the driver reloads in between. macOS keeps
  the change waiting in `script_chord_state` until the resume settles; Linux
  `script_chords` and Windows answer presses from the chords live at pause
  time. Each carries them across a reload beside its pause record. Do not apply
  a paused chord change at once: moving the pause toggle would strand a paused
  driver.

macOS and Linux follow it through `edd1-paused-writes` regressions (the
LMH-003 layout manager gate reverted, the prompt editor's create and clone
saves, every scope owner's restore and clear). Windows follows since 2026-11-17: its editors, model page, AI
scope restore and hotstring order run while paused, and
`test_paused_handlers_never_silent.ahk` fails on a new silent pause gate in
the configuration surfaces, the AI menu's local server rows included (their
rescan waits for the resume). macOS and Linux follow for those rows since the
same day: the shared discovery controller keeps the verdicts across a pause
(`pause`, `resume`, `is_held`) and the shared row builder grays only an
`inert` view (`edd1-local-server-rows`). Pages that are not configuration
(changelog, update check) keep their own rules. Do not add a pause gate to a
configuration action; gate the typing runtime instead.

## One configuration layout on every OS for tap-holds (2026-11-11)

Decided by the maintainer on 2026-11-11, settling the 2026-11-10 entry below
and the overnight Linux `[mod_combos]` move: one home per manifest path on
every OS. `config.toml` holds every `[[features.*]]` row and the settings of
the same sections: `[tap_holds]` `enabled`, `lone_modifier_tap_max_ms` and
`sticky_timeout_ms`, and the whole `[mod_combos]` section (switch, timing,
symmetry and `[mod_combos.config.<first>_then_<second>]`), beside
`[category_enabled]` and `[shortcuts.key_combination_*]`. The shared
`tap_hold.toml` holds the keys and what only they read: `[tap_hold]`
`inherit_defaults`, the global delay `time_activation_seconds`,
`[tap_hold.keys.<id>]`, its `[_meta]` stamp, and the macOS-only `[karabiner]`
section (`packages/features/tap-hold/catalog/common/SCHEMA.md`).

- One migration step moves the old homes: `v21_to_v22` of
  `common/settings/data/config_schema/migrations.toml`, op `import_companion`, for
  macOS and Linux (Windows already kept these rows in `config.toml`). The
  boot names the driver's `tap_hold.toml` (macOS first carries an old
  `config_karabiner.toml` over into it); the engine copies the values into
  `config.toml` where it holds none, after its byte-exact backup, and the
  driver then deletes the moved values from `tap_hold.toml`, after a backup
  of that file. The config stamp makes it run once; a value left in
  `tap_hold.toml` by a crash between the two writes is never read and is
  warned as outdated.
- A cross-driver corpus (`packages/features/tap-hold/tests/common/unit/tap_hold_shared_file/`) holds
  the two files each driver writes; each suite pins its own and reads the
  others'. Do not move a manifest row back into `tap_hold.toml`.
- TCL-004, decided by the maintainer on 2026-11-12, « follow the position »: a
  thumb-key setting follows the key at the same place under the thumb. The
  shared file names the catalogue's positional PC id: the Mac `left_command`
  is `left_alt`, `right_command` is `alt_gr` and `right_option` is
  `right_ctrl`, after the order of `[tap_hold.catalog]`; the table is
  `packages/features/tap-hold/catalog/common/shared_file.toml` `[thumb_positions]`.
  `shared_file.lua` maps the Mac thumb ids to those ids on read and write, so
  Linux and Windows honor a key a Mac bound; a file still holding a Mac thumb
  id is read as its positional key by the three drivers (Windows:
  `tap_hold_loader.ahk` `_TapHoldPositionalKey`).

## The Linux decoder judges millimeters (2026-11-11)

Decided by the maintainer on 2026-11-11 (GSD-2): the Linux contact decoder
(`gestures/engine/mt_decoder.lua`) judges its finished-swipe minimum and the
pair-scroll travel (after which a landed pair is a scroll and a joining finger
a resting thumb) in millimeters through the touchpad's resolution, as the
incremental tracker already did, instead of 120 device units (10 mm at 12
units per mm, 4 mm at 30). The values are the shared timings registry's
`[gestures]` `decoder_swipe_minimum_mm` and `pair_scroll_travel_mm`, both
10.0 (the 12-units-per-mm figure kept: decided by the coordinator on
2026-11-11, to review by the maintainer), and `touchpad_fallback_units_per_mm`
= 12 for a pad that reports neither its resolution nor its axes (the
third-contact rule still needs the pad's own). `test-gesture-defaults-single-source.cjs`
pins the three values and fails on a gesture source declaring a
`*SWIPE_THRESHOLD`, `*UNITS_PER_MM` or `PAIR_SCROLL_TRAVEL*` literal. macOS
measures millimeters already; Windows receives finished swipes. Regressions
`gsd2-decoder-mm`.

## An answer that is not the release list is no connection (2026-11-11)

Decided by the maintainer on 2026-11-11 (UPD-1): a GitHub API answer with
HTTP 200 whose body does not open a JSON array (a proxy or captive-portal
page) is « no connection » on every driver, so the update check reads the
public Atom feed, as macOS did; a body that opens one but is malformed or cut
stays « parse failed » with no feed (the Linux hardware array vectors pin
that). The one rule is `updater.release_sources.opens_release_array` (BOM
stripped, then `[`), read by Linux `manager.lua` `accept_page` and macOS
`auto_check.lua` `read_response`, which now also admits a BOM.
A Linux 304 the check cannot answer from its cached page (none, or an ETag
association that does not match) is « no connection » with the feed too, and
the cached page is dropped so the next request is unconditional; macOS and
Windows already fell back there. Windows counterpart (maintainer): TODO
« Windows (the PC agent's) ». Regressions `upd1-captive-portal`.

## Linux stages are named per process and reaped at start (2026-11-11)

Decided by the maintainer on 2026-11-11 (CFD-1): the Linux TOML writer
(`common/core/text/engine/toml_codec/writer.lua`, native writer only) and `storage.json`
stage as `<file>.ergopti-<pid>-<start>.tmp`, `<start>` being the kernel start
tick of `/proc/<pid>/stat` (field 22) so a reused pid is never the owner
(`core/lifecycle/engine/stage_owner.lua`). A stage a kill or a power cut left therefore never
blocks a later write, and at start the daemon removes, in the folders of
`config.toml` and `storage.json` (`reap_settings`), every stage of this pattern whose owner is
gone (no process, a zombie, another start tick) and older than
`[adapters] stale_temp_age_ms`, as Windows `_TOML_ReapStaleTemps` does. A
file outside the pattern (an older build's `.tmp`, another program's) is
never touched and still refuses the exclusive creation of its own name. The
identity is read at load, before a test or caller can replace `io.open`;
`tests/helpers.lua` `stage_path` gives tests the same name. macOS needs no
change: it stages through stdio `"w"`, which overwrites a leftover `.tmp`.
Other Linux writers that stage `<file>.tmp` themselves (API entries, agent
learning, tap-hold, app categories) are outside the decision and unchanged.
Regressions `cfd1-stage-owner`.

## The Linux application identity is the WM class or app_id (2026-11-11)

Decided by the maintainer on 2026-11-11 (ADD-3): Linux names an application
by its WM class under X11 (the class string of `WM_CLASS`,
`x11_focus.window_class`, also in `clients()`) and by its app_id or class
under Wayland, so one exclusion list matches under both session types.
`/proc/<pid>/comm` is only the fallback (a window without `WM_CLASS`, or the
xdotool route without the native transport); the kernel cuts it to 15 bytes
(`TASK_COMM_LEN` 16 with its NUL), so `gnome-terminal-server` reads
`gnome-terminal-`. Saved lists (`metrics.disabled_apps`,
`llm.trigger.disabled_apps`, `llm.agent_disabled_apps`) are converted once at
boot by `core/lifecycle/engine/app_identity_migration.lua` through
`packages/features/apps/catalog/common/linux_app_identities.json` (`aliases` comm to class, `same`
for names that do not change); an unknown entry is kept and logged at INFO,
never dropped, and the `migrations.linux_app_identity` marker in
storage.json is written only after every list is persisted. The conversion
runs outside the shared config migration registry, whose closed op set the
Windows interpreter validates at boot and whose identity (the process name)
does not change (decided by the coordinator on 2026-11-11, to review by the
maintainer). macOS keeps bundle ids unchanged; Windows keeps process names.
Regressions `add3-app-identity`.

## A password manager is a secure field as a whole, from one list (2026-11-11)

Decided by the maintainer on 2026-11-11 (ADD-1): every application of
`packages/features/apps/catalog/common/secure_apps.json` (1Password, Bitwarden, KeePassXC, KeePass,
LastPass, Dashlane, RoboForm, Authy, the system keychains and authenticators)
is a secure field as a whole on the three drivers, so hotstrings, keymap
output, AI requests, clipboard borrowers and metrics stay inert there. The
file holds one row per application with its `windows` process names (no case),
`macos` display names (exact) and `linux` lowercase fragments of the WM class
or Wayland app_id (substring, so `org.keepassxc.KeePassXC` matches); the rule
is `packages/features/apps/src/common/engine/secure_apps.lua`. macOS `adapters/secure_field_detector.lua`
`isSecureApp` reads it; Linux reads it once in `infra/secure_apps.lua`, used by
`secure_field_detector.isSecureApp` and the metrics' `_SECURE_APPS` (still
behind the metrics secure filter for recording), and
`keystats.is_context_protected` returns true for a listed application
whatever the metrics filters say: that verdict is what the focus guard
publishes to the detector every text consumer reads. A missing or malformed
list raises (fail closed). `test-secure-apps-single-source.cjs` fails on a
driver-local list and on a Windows `SFD_SECURE_APPS` name missing from the
file. Windows (maintainer): read the file in `secure_field_detector.ahk` and
call `SFD_IsSecureApp` from `SFD_IsSecureField`; see TODO « Windows (the PC
agent's) ». Regressions `add1-secure-app`.

## A borrowed unowned Linux clipboard goes back unowned (2026-11-11)

Decided by the maintainer on 2026-11-11 (ADD-2): when a Linux borrower
(paste, selection read or transform, paste stage) finds a clipboard nobody
owns, it restores it unowned, as macOS clears its pasteboard, instead of
writing an owned empty string that clipboard managers record. The snapshot
carries `unowned = true` and `restore_snapshot` calls the backend's `clear`:
X11 `x11_selection_stamp.disown` (`XSetSelectionOwner(CLIPBOARD, None)`,
checked by reading the owner back), Wayland `wl-copy --clear`; a backend
with no `clear` refuses the borrow. Regressions `clipboard-unowned-empty`.
Windows needs no change: assigning an empty `ClipboardAll` runs
`EmptyClipboard`, which offers no format.

## Ctrl+AltGr is Ctrl and the logical key, AltGr suspended (2026-11-11)

Decided by the maintainer on 2026-11-11 (ILD-2): under the layout emulation,
Ctrl+AltGr+key sends Ctrl and the key's logical character (its Ctrl level),
with AltGr suspended, on every driver, as Linux already did (the shared
`layouts.keylayout_emulation.decide` resolves any Ctrl chord at the Ctrl level,
and `production_deps().emit_shortcut` leaves AltGr out of the chord). macOS,
where the right Option key is AltGr, now clears Option from a Ctrl+Option
shortcut (`modules/keymap/layout_emulation.lua` `key_down`); Cmd+Option keeps
Option, being macOS's own chord family (decided by the coordinator on
2026-11-11, to review by the maintainer). The shared vector
`ctrl_altgr_sends_ctrl_and_the_logical_key` (`emulation_vectors.json`) pins
the decision for the three drivers; regressions `ctrl-altgr-logical`. Settled
with it (SCD-2, SCD-3): Ctrl+Alt+é sends Ctrl+Alt and the logical key, as
ILD-1 sends every two-modifier chord, and a `ctrl_x` keyboard slot fires for
Ctrl+AltGr+x, AltGr being suspended there; Linux already does both. Windows
counterparts (maintainer): TODO « Windows (the PC agent's) ».

## No Linux keyboard slot runs through a pause (2026-11-11)

Decided by the maintainer on 2026-11-11 (SCD-1): on Linux a keyboard slot
(`[shortcuts.keyboard]`) bound to a `script_*` action is held back while the
driver is paused, in dry-run, or with Shortcuts off, like every other slot, as
Windows (slot hotkeys suspended) and macOS (every slot paused) already do; the
way back is the AltGr script chords and the menu. `keyboard_shortcuts.match`
holds every slot back under `only_script` and `consume` no longer exempts a
script action from the pause epoch or the live admission. What does run
through a pause (script chords, gestures, tap keys in dry-run,
`ScriptActions.allows`) is the shared `paused_actions` list of
`common/shortcuts/data/actions/script_chords.json`, read by
`ScriptActions.runs_while_paused`, not the `script_` prefix:
`script_save_reload` waits, `open_personal_shortcuts` runs. Regressions
`scd1-slot-paused`, `scd1-paused-actions`. Windows needs no change.

## Windows swipes step with the fingers through raw HID reports (2026-11-11)

Decided by the maintainer on 2026-11-11: Windows gets the incremental touchpad
gesture modes and step sizes of macOS and Linux (`gestures.modes`,
`gestures.sensitivities`, the `[gestures.modes]` / `[gestures.sensitivities]`
sections and the shared swipe-slot template), through a raw HID digitizer
reader the driver owns: `RegisterRawInputDevices` for usage page 0x0D, usage
0x05 (`gestures/adapters/raw_touchpad.ahk`, natives in
`platform/system/raw_input.ahk`), contact X/Y and contact count read with `HidP_*`
from the preparsed descriptor, travel turned into millimeters with the
descriptor's logical-to-physical scale, and the shared step and reversal rule
ported to AutoHotkey and pinned by `packages/features/gestures/tests/common/unit/incremental_steps.json`.
`platform_reason.gesture_modes_and_steps_need_finger_travel` is retired; the
two- and five-finger, diagonal and axis entries keep
`platform_reason.windows_touchpad_slots_are_three_and_four_fingers`.

- Ownership of a swipe: the Precision Touchpad settings keep sending each
  finished swipe's shortcut (`^#+F2`..`^#+F10`). A raw touch that stepped
  owns its swipe: its shortcut is swallowed whether it arrives before or after
  the last raw frame (within `[gestures] incremental_handoff_ms` of the lift).
  A touch that did not step lets the shortcut fire once; an incremental slot's
  shortcut waits for the touch's end, an x1 slot's fires at once. This is the
  Linux rule (`if not _incremental:finish() then dispatch`) made independent
  of the order Windows delivers the two.
- Only a slot the system routes to Ergopti's shortcut steps: an unmapped slot
  also runs Windows' own gesture. A descriptor without a physical size fires
  incremental slots once, as Linux does for a pad with no resolution.
- Do not write the PrecisionTouchPad registry to silence the shortcut of an
  incremental slot: the handoff owns the double-fire risk, and the registry
  mapping stays the discrete path for x1 slots and for pads the reader cannot
  measure.

## The config migration registry starts at v20, the schema of 1.0.9 (2026-11-11)

Decided by the maintainer on 2026-11-11: the old steps of
`common/settings/data/config_schema/migrations.toml` are squashed, which cuts most of
the registry every driver parses at boot and most of the config test time.
`oldest_version` is v20, what 1.0.9 (the latest public release) and every
1.0.10 pre-release wrote; only `v20_to_v21` remained at the squash. A file stamped below it,
including the v12 of 1.0.0 to 1.0.6 and the v16 of 1.0.7 and 1.0.8, is refused
cleanly on every driver: never written, the session read-only, one ERROR at
boot and the `config.read_only.older_schema` notice naming 1.0.9 as the bridge
(it still climbs v12 and v16). There is no silent partial upgrade. Do not bring
the squashed steps back; the next squash raises the floor only to the schema
of a public release that climbs every older public schema, and moves the
bridge and the compiled-upgrade pin with it.

## The Windows physical shortcut delivery stays refused (2026-11-11)

Decided by the maintainer on 2026-11-11: the production getter
`PhysicalShortcutDeliveryAvailable` (`packages/features/shortcuts/src/windows/engine/physical_delivery.ahk`,
the Windows `physical_delivery_available`) answers false until the maintainer
qualifies physical delivery on real hardware; only the maintainer turns it true.
The editor window and its WebView2 host this decision first built were removed
on 2026-12-01 (see "The physical shortcuts editor is removed"); only the delivery
and its collision owner stay, and they bind nothing while the getter is false.
Do not turn the getter true without the maintainer's hardware qualification
(TODO.md); `tests/unit/shortcuts/engine/test_physical_shortcut_delivery.ahk`
pins the refusal.

## A Windows layout registry change is captured at once (2026-11-11)

Decided by the maintainer on 2026-11-11: a change of the Windows keyboard-layout
registry must be seen immediately, not only at the one-second layout poll's
next capture. `layouts/engine/registry/watch.ahk` arms
`RegNotifyChangeKeyValue` (subtree, names and values) on `HKCU\Keyboard Layout`
and `KLS_LAYOUTS_KEY`, one auto-reset event each. AutoHotkey has one thread and
a thread-pool wait would call back on another, so the driver polls the events
with a zero timeout every `[adapters] layout_registry_watch_poll_ms` (100 ms),
arms a signaled key again, then runs `CheckKeyboardLayoutChange` at once. The
entry starts it after the poll's timer and `Ergopti_OnShutdown` stops it; a
second start throws and a refused start closes what it opened. The poll stays
the backstop: do not remove it, and do not lengthen the event poll to the
poll's second. macOS and Linux have no such registry; their own layout owners
are outside this decision.

## The Windows uninstall recycles the exact checked file (2026-11-11)

Decided by the maintainer on 2026-11-11 (finding 3 of
`docs/audits/windows-2026-10-28`): the portable uninstall worker
(`windows/vendor/ergopti_uninstall.ps1`) must recycle the very executable it
checked, not whatever holds its name once the pin is released (Windows cannot
recycle a pinned file). `Invoke-ErgoptiRemoval` reads the volume serial and
file index under the pin, keeps an attribute-only anchor handle open (it blocks
nothing and keeps the file index from being reused), renames the file to an
unguessable `.ergopti-uninstall-<guid>.exe` in the same directory, checks that
name's identity, recycles it, then requires the same identity among the
Recycle Bin's `$R` entries. A replacement before the rename gets its name back
and nothing is recycled; one inside the recycle fails the uninstall with an
error, never a success. Permanent deletion stays out of the contract. Windows
PowerShell 5.1 has no public identity reader and the bundled scripts may not
declare P/Invoke (`tools/ci/security/windows-exe-av-surface.json`), so the identity is
read through PowerShell's own `GetFileInformationByHandle` wrapper; do not
replace it with `Add-Type`. Linux and macOS remove their installed trees
through their own owners (`uninstall.sh`, `UninstallWorker.swift`); this
pinned-image race is specific to the portable Windows executable.

## The Windows personal editors are WebView only (2026-11-11)

Decided by the maintainer on 2026-11-11: on Windows the personal hotstrings
editor (`OpenPersonalEditor`) and the personal information editor
(`PersonalInformationEditor`) open only the shared WebView pages under
`common/ui/`, as macOS does. Their native AutoHotkey Gui fallbacks were
removed. When WebView2 cannot open the page, the editor shows the single
`webview.required` message (install the WebView2 Runtime) and logs the reason
at ERROR through the central logger; it never builds a native form. Do not
bring a native editor back for these two windows. Linux already opens both
through its WebKitGTK webview manager only.

## No WebView window has a native fallback (2026-11-21)

Decided by the maintainer on 2026-11-21 (« on voit ui non webview notamment
des providers llm. avant c'était un fallback si pas assez de ram mais on veut
les supprimer »): every Windows window that has a shared WebView page opens
that page only. The native AutoHotkey forms that stood in for it when
WebView2 was missing, below `WEBVIEW_MIN_RUNTIME_VERSION`, failed to create,
or when free RAM was under the former 1536 MiB threshold were removed: the
model browser ListView, the action picker ListBox and its program picker, the
folders single-field dialog, the update prompt's plain-text notes, the native
Versions window, the native update-check window, the diagnostics TreeView, the
profile prompt wizard, the hotstring settings window and the download failure
window. The RAM gate (`WebView_ShouldUseNativeFallback`) is gone with them.
A window asks `WebView_RequireAvailable` before it builds anything and calls
`WebView_RefuseUnavailable` when creation fails
(`core/ui/engine/webview/availability.ahk`): one localized message says to
update a runtime that is too old (`webview.runtime_too_old`) or to install or
repair WebView2 (`webview.required`), and the reason is logged at ERROR.
Native UI that is the only UI by design stays: tray menus, native message and
input boxes, file and folder pickers, the keyboard-slot ListBox, the bundled
apps' windows, the tooltips and the WPM widget, the API-test progress window
and the fatal pre-boot modal. The error window, which reports a crash, still
announces the error when WebView2 cannot open, in a native message box that
names the errors file (`_ErrorDialog_AnnounceWithoutWindow`, 2026-11-25): it
is not a window substitute, and a notification vanished with the error. macOS
(Hammerspoon `hs.webview`, always present) and Linux (WebKitGTK webview
manager, which names the missing component in a notice, and writes the
diagnostics report to an HTML file opened in the browser, when it is absent)
have no native duplicate of a WebView page. Do not bring a native
substitute back for a WebView window.

## A report opened in the browser is not a native substitute (2026-11-25)

Accepted by the maintainer as compatible with the 2026-11-21 decision above,
first for the Linux diagnostics, then extended to Windows on 2026-11-25 after a
Linux field report (Arch Linux, KDE Plasma 6) showed that the diagnostics
depended on the very component they diagnose: when the diagnostics window cannot open (Windows: WebView2 missing,
too old or refused; Linux: lgi or WebKitGTK 4.1 missing), the same approved,
redacted report is written as a self-contained HTML file (no script, no asset)
under the logs' `diagnostics/` folder and opened in the default browser, with
a paired start/success log line naming the file and a translated message
naming it (Windows: `HealthCheck_DeliverWithoutWindow`,
`diagnostics/ui/healthcheck/report.ahk`; Linux:
`diagnostics/ui/healthcheck/report.lua` `deliver_without_window`). A file the
browser opens is not a native duplicate of a WebView page: it has no controls
and no host. Only a report that cannot be written ends in the
`webview.required` refusal. macOS needs none: `hs.webview` ships with
Hammerspoon. Do not answer a missing diagnostics window with a refusal alone.

## Metrics rows store UTC and their recorded offset (2026-11-11)

Decided by the maintainer on 2026-11-11 (KMD-1): every raw `events_*` row
stores `ts` in UTC and `utc_offset_min`, the local UTC offset in force when it
was recorded (nullable column, last in each table, `schema.sql` and every
`events.*` catalogue statement); `date` stays the local day. Hour-of-day,
night wakes and a day read from `ts` use ts + offset, the local time the user
lived (`common/metrics/engine/local_time.lua`). Rows recorded before the column
have NULL: a Linux row then held UTC and is read with the reading device's
current offset, which the rebuild logs; a macOS or Windows row held local time.
Display follows the viewer's zone: no dashboard shows a raw instant today, so
a future one converts `ts` from UTC.

- Writers: Linux `sqlite_writer` stores the offset of each row's UTC instant
  (`_render_event`); macOS `sqlite_writer` converts today.log's local stamp
  with `local_time.from_local` (the system's choice in a fall-back hour). The
  purge tombstone's `metadata.utc` carries milliseconds and the Linux tombstone
  stamps `ts` in UTC.
- Migration: `common/metrics/engine/utc_offset_column.lua` adds the column to an
  older store and drops the purge triggers written before it, run on open
  before `purge_schema.sql` (Linux `_ensure_utc_offset_column`, macOS
  `_initialize_db`). `purge_schema.sql` compares a row with an offset (or an
  older Linux row) in UTC and an older macOS or Windows row with the
  tombstone's local time.
- Readers: Linux `ledger_rebuild.walk_device`, macOS
  `_publish_rebuilt_partitions` (log_manager).
- Windows (done in 650a49bdb2, 2026-11-11; rechecked 2026-11-16): the same
  column is added on open of an existing cache and the 16 purge triggers are
  dropped before `KLR_LoadPurgeSchema` (`keystats_reader_db.ahk`,
  `KLR_EnsureUtcOffsetColumn`, one savepoint, nothing when no table lacks it).
  Every `KeystatsQuery("events.*")` of `keystats_sql.ahk` and the network,
  topology, capture, ROI and clipboard writers pass `ts` in UTC and
  `utc_offset_min`; the
  tombstone of `keystats_maintenance.ahk` gives `utc` milliseconds and its own
  offset; `keystats_walker_events.ahk` reads ts + offset (an older Linux row
  with the current offset) for `KLW_IsNightWake`, the hour slot and the days
  of `KLW_WalkAppSwitch`, `KLW_WalkWindowSwitch` and `KLW_WalkSystemEvent`.

## A pair swipe decides from 3.0 mm on macOS and Linux (2026-11-11)

Decided by the maintainer on 2026-11-11 (GSD-3): a two-finger swipe, an
incremental one included, decides its direction from 3.0 mm of travel
(diagonal 5.0 mm) on Linux as on macOS; three fingers or more keep 1.5 mm.
The one value is the shared timings registry's `[gestures]`
`swipe_minimum_mm`, `pair_swipe_minimum_mm` and `pair_diagonal_minimum_mm`
(`common/core/timing/data/constants.toml`), read with `Timings.count` by macOS
`geometry.lua` and the Linux `incremental_tracker.lua`; the finger-count rule
is `gestures.direction.minimums_mm`. `test-gesture-defaults-single-source.cjs`
fails on a gesture source (any driver, Windows included) that declares a swipe
minimum locally. « Still user-adjustable » is read as the slot's own step
(`[gestures.sensitivities]`), which stays the user's: the minimum only gates
the direction (reading decided by the coordinator on 2026-11-11, to review by
the maintainer). Windows receives finished swipes, has no live minimum and no
literal to remove. The Linux decoder's own threshold and pair-scroll travel
moved to millimeters too (GSD-2, below).

## An unbound diagonal falls back to its dominant straight slot (2026-11-11)

Decided by the maintainer on 2026-11-11, reversing the coordinator's default of
the same day: on macOS and Linux a diagonal swipe (live or completed) whose
own slot is unbound runs the slot of its dominant straight direction
(`gestures.direction.dominant`, a tie is horizontal), and that slot's own
horizontal-axis fallback; a bound diagonal still wins inside the diagonal
band. Linux: `answering_slot` (manager), the decoder's `dominant` field and
the incremental tracker, which counts and fires along the straight direction;
macOS: `resolveSwipeSlot` returns the answering slot and its axis.
Regressions `diagonal-unbound-fallback`. Windows receives finished swipes
classified by the Precision Touchpad and has no diagonal slots.

## Linux awake_ms is keep-awake time (2026-11-11)

Decided by the maintainer on 2026-11-11 (KMD-3): Linux `awake_ms` is the time
of finished keep-awake sessions, as Windows (`KLR_RebuildAggregates`, the
`passive_period` kind `awake` rows) and macOS (`aggregator/events.lua`)
define it. `shortcuts/engine/keep_awake.lua` credits a session from its confirmed
inhibition to its native release through
`system_metrics.record_awake_session`, which adds the day's `awake_ms` and a
`passive_period` row; the sampler no longer credits unlocked uptime to any
field. Old Linux days held sampled uptime: `sqlite_writer.ensure_awake_definition`
clears this device's `agg_system_day.awake_ms` once (a rebuild from raw rows
gives the same 0) and records `meta.linux_awake_ms_definition` and the first
date it holds for, `meta.linux_awake_ms_since`, so the two periods are never
added (clearing rather than keeping the old values: decided by the
coordinator on 2026-11-11, to review by the maintainer).

## Non-typing metrics rows follow the excluded-app rule (2026-11-11)

Decided by the maintainer on 2026-11-11 (KMD-2): rows that do not come from
typing (connectivity, window topology, capture presence) are refused while an
excluded app is focused, on every OS, as Windows' `KL_AppendLog` refuses
every entry; a neutral app label is not used. Linux: `record_network_event`
and `record_topology_event` return on `is_unrecorded_app` (regressions
`linux-network-excluded-app`, `linux-topology-excluded-app`); macOS: the
topology, capture and network watchers take the whole `PrivacyContext`
verdict (`macos-network-private`, `macos-topology-private`).

## A settings change retires the AI request in flight (2026-11-11)

Decided by the maintainer on 2026-11-11 (AID-3): a change of the backend, the
API entry, its provider, model, endpoint or key while a prediction is in
flight retires that request on macOS and Linux, as Windows does; the next
request uses the new settings. The field list and the comparison are shared
(`packages/services/ai/src/common/engine/settings/request_settings.lua`); each driver snapshots its own
sources at dispatch (Linux `prediction_engine.predict`, macOS
`modules.llm.request_settings()`) and compares at every backend and
streaming callback: the macOS engine routes every request id read through
it, Linux checks it in `request_current` and before admitting a new
request. A retired request is dismissed (its transport canceled, its answer
never shown). The key is only compared, never logged.

## A token exchange answering 400 is a refused key (2026-11-11)

Decided by the maintainer on 2026-11-11 (AID-2): a token exchange (watsonx
IAM, Vertex OAuth) that answers HTTP 400 is never retried on any OS; the
request fails at once with the service's own message. The rule lives in the
shared classifier (`packages/services/ai/src/common/engine/policy/failure_class.lua`, phrase « the token
exchange answered http 400 », corpus `auth_failure_vectors.json`) and the
message in `api_token_exchange.read`'s refusal (error_description,
errorMessage, error.message, message, then error; one line, at most
`MAX_SERVICE_MESSAGE_BYTES`; corpus `api_token_exchange_vectors.json`).
Windows mirrors both corpora: `LLM_TokenExchange_Read` must append the same
message and `api_common.ahk`'s phrase list take the same phrase (or its
prediction classifier honor `key_refused`).

## The macOS quick retry spends the attempt budget (2026-11-11)

Decided by the maintainer on 2026-11-11 (AID-1): the quick retry of a failed
prediction variant on macOS (`api_ollama`, `api_mlx_fetch`, `api_remote`
`fetch_sequential`) is one of the `max_attempts` attempts, as on Windows and
Linux (`Inference.max_attempts`). One prediction at multiplier 2 sends at most
two requests, never four. The retry keeps its extra tokens and warmer
temperature; it is simply counted.

## Linux installed trees load a precompiled bytecode package (2026-11-11)

Decided by the maintainer on 2026-11-11, following
`apps/ergoptia/docs/design/linux-bytecode-package.md`: the installer and the updater compile
an installed tree with the target's own luajit into `<root>/.bytecode/` (a
bundle and a manifest naming `jit.version`, the architecture, the GC64 flag,
the physical root and each chunk's source SHA-256). Bytecode is trusted only
in an installed tree, launched through its physical path, and only when the
whole manifest matches the running luajit; a checkout never reads it. On any
mismatch the daemon loads every module from source and logs one warning, and
the next updater run recompiles; no boot mixes the two. The tree is derived:
excluded from the ownership receipt, admitted by name
(`OWNERSHIP_DERIVED_TREE`) and removed whole by uninstall. Do not ship
bytecode built on a CI runner.

## The AI menu lists no model; the model browser page selects (2026-10-27)

Decided by the maintainer on 2026-10-27 and built in e55038c902 on the three
drivers: the tray draws one button, the backend's emoji then the model, which
opens the model browser page; the Backend chooser, the model list, the API
entries, the provider Add rows and the custom-model dialog left the tray. Do
not bring tray model rows back. The menu vectors that described them
(backend, model header, hardware, catalogue, readout and complete-model frames,
and the Windows backend and model-health captions) were retired with no
consumer left on 2026-11-11.

## X11 same-group XKB notify renews the layout receipt (2026-11-11)

Decided by the maintainer on 2026-11-11: after an XKB new-keyboard notify that
keeps the group (Xorg switching the slave keyboard feeding the core
keyboard), the Linux driver re-reads the server keymap and, when it is
identical to the capture's map, renews the layout receipt instead of leaving
`KeyboardLayout.is_ready()` false. A keymap that really differs keeps the
receipt revoked. The renewal mints a fresh receipt through
`xkb_capture.inverse_retarget`; old plans are never revived.

## A restored API entry without its key asks for it again (2026-11-11)

Decided by the maintainer on 2026-11-11: deleting an API entry keeps
deleting its Keychain item (macOS) or secret-service item (Linux), even when
a retained backup still names it. An entry restored from such a backup is
listed, grayed, with `model_browser.hint_api_key_reenter` and an « API key… »
action that stores a new key. macOS tells the absent item apart through the
launcher's `itemNotFound` exit (69); Linux through secret-tool's silent exit 1
confirmed by `search`. A locked or refused read is never taken for an absent
key. Do not keep Keychain items alive for backups.

## Linux API key migration never blocks the daemon (2026-11-11)

Decided by the maintainer on 2026-11-11: the boot-time move of a plaintext API
key to the Linux keyring never blocks the daemon. The daemon starts at once;
`ai/engine/settings/api_key_migration.lua` runs the move in the background, each
secret-service call an owned child with a bounded deadline, and retries until
the keyring is unlocked (a D-Bus read of the default collection's `Locked`
property, which never prompts, gates each attempt; the retry is periodic and
bounded rather than an unlock signal). The plaintext key stays in
`api_keys.json` until the move succeeds; each attempt logs a paired start and
success or warning. Do not move a secret-service call back onto the boot
path or into a synchronous `ui/modal` hand-over there. macOS already keeps
every Keychain call async with a deadline; Windows DPAPI has no prompt.

## Physical shortcut delivery is on (2026-11-11)

Decided by the maintainer on 2026-11-11 (LIN-004): the production getter
`keyboard_shortcuts.physical_delivery_available` answers true on Linux and
macOS (both Lua drivers). Every safety refusal stays: each dispatch still
passes the source, collision and output-custody checks
(`physical_match`/`physical_admitted` on Linux, `physical_admission` on macOS,
`shortcuts.physical_availability`). Tests pin the true answer and drive each
refusal under an explicit false answer. Windows keeps its delivery refused
(decision above). The Mac field report validates the macOS side. The editor row
this decision also unlocked no longer exists (decision below).

## The physical shortcuts editor is removed (2026-12-01)

Decided by the maintainer on 2026-12-01 (final): the « Raccourcis physiques »
menu row and its window are removed on the three drivers: a shortcut with a
letter follows the keyboard layout. Gone: the menu row `physical_shortcuts_editor`
and its getters, the shared page `common/ui/physical_shortcuts/`, the shared
editor modules (`physical_editor`, `physical_editor_window`, `physical_editor_menu`,
`physical_editor_inventory`, `physical_entries`), the three drivers' window hosts
and the macOS/Linux scope `edit` pipeline that only the window called, the
`physical_shortcuts.*` strings in all 21 locales, the guided field-report steps
that told a tester to bind a slot in the window, and the macOS close diagnostic.
Kept, by the same decision: the physical remapping engine and every positional
feature (the number-row tap keys, the keys left of 1 and right of 0, two-modifier
shortcuts, tap-hold modifiers, space, enter, game keys).

Existing users keep their saved slots. A `physical_<mods>_<W3C code>` key already
in `[shortcuts.keyboard]` of `config.toml` (with its `gestures.action_parameters`)
is still read, delivered (macOS, Linux; Windows stays refused) and carried through
the shortcut scope's restore and clear. Nothing writes one any more: it is edited or
removed in `config.toml` by hand, and a malformed one is still reported by the
existing `ConfigOutdated` notice. Do not rebuild the window, and do not delete the engine
(`physical_slots`, `physical_availability`, `physical_conflicts`, the hooks and the
delivery owners) without a migration of the saved slots decided by the maintainer.
Left dead on purpose, to remove in a separate change: the position-capture ports
(`keyboard_hook.capture_position` on Linux, `KHCapturePosition` on Windows,
`physical_capture` on macOS), whose only consumer was the window. The macOS
navigation inventory of the remap bridge, left the same way, was removed on 2026-12-27.

## A superseded site deployment stays red (2026-11-11)

Decided by the coordinator on 2026-11-11, to review by the maintainer.

- A `main` push whose site deployment is overtaken by a newer push keeps
  failing with "target branch no longer names the admitted source"
  (`tools/ci/release/site-deploy-admission.cjs`, `SupersededSource`). The red job is
  true: that source was never deployed, and the newer push deploys its own.
- No admitted skip output is added: the closed publication chain of
  `test-ci-pipeline-wiring` forbids conditional jobs and steps, and a quiet
  skip (bc14746520, reverted) would let a real admission failure read green.
  Action: when a deploy fails with that message, check that the newer `main`
  push deployed, then ignore the red one.

## Linux PAC lists and the managed-Ollama data folder (2026-11-10)

- Linux evaluates the PAC itself: GIO (GNOME) keeps only the first entry of
  a PAC answer, so `PROXY a; DIRECT` never fell back when relay `a` was down.
  The driver runs the PAC it already downloads and walks the whole ordered
  list with the shared route timeout, as Windows and macOS do.
- The managed-Ollama installer accepts a group-writable parent folder only
  when the group is the user's own private group (same name and gid as the
  user, no other member), the Ubuntu umask 0002 layout; another shared group
  or a world-writable folder is still refused.

## Tap-hold settings, minimum tap, tap-to-click and Linux proof (2026-11-10)

- One home for the tap-hold settings on every OS. Settled on 2026-11-11 (the
  entry at the top of this page): the shared `tap_hold.toml` holds the keys,
  the global delay and the macOS-only Karabiner section; `config.toml` keeps
  every `[[features.*]]` row, the sticky delay, the lone-tap window and the
  modifier combinations (`mod_combos`).
- The minimum tap duration applies to every tap that waits for its release,
  the Linux rule, on the three drivers; Windows stops limiting it to LShift,
  LCtrl, RShift, CapsLock holding the layer and LAlt with a non-Backspace tap.
- Linux counts tap-to-click: features follow the most complete, most precise
  OS unless that is overkill. The daemon already decodes the touchpad without
  a grab; it counts the touches libinput would turn into a click, under the
  desktop's own tap setting.
- A Linux check the cloud cannot run on real hardware closes on a container
  proof: a headless session (Xvfb/X11, sway, KWin or GNOME headless), a Docker
  distro, a uinput fake or a `libinput record` replay. macOS checks close on
  the GitHub Actions macOS lane or the next field report.

## Layout emulation on the three OS (2026-11-06)

Every feature about the user's keyboard layout is the same on Windows, macOS
and Linux. The emulation is the first part: the user keeps any installed
system layout and Ergopti types the selected layout over it, with the same
options and menu rows as Windows (layers, rows, number-row ordering and edge
keys, dead keys, AltGr, the shortcut chords' Command level, the magic key).
macOS and Linux run one shared engine, `packages/layout/layouts/src/common/engine/composer/keylayout_emulation.lua`,
the twin of `packages/layout/layouts/src/windows/engine/keylayout/emulation.ahk`; the
three replay `common/tests/corpus/layouts/keylayout_vectors.json` (the
cross-OS oracle) and the Lua drivers `emulation_vectors.json` for the options.
The built-in Ergopti variants are emulated from their registry `.keylayout`
(`ergopti`, `ergopti_plus`) on macOS and Linux. Mechanisms: macOS rewrites the
keymap tap's key-down (`setUnicodeString`, the magic key's route; a Cmd/Ctrl
chord takes the input source's key code of the Command-level character),
Linux consumes the grabbed press and types in its place (the magic key's
route). Installing or switching the OS layout is a separate feature with its
own owner. The decisions of 2026-11-03 below that say macOS and Linux emulate
no layout, and « the layout row switches stay Windows-only », are superseded.

## Every commit carries the maintainer's identity (2026-11-06)

Every commit an agent creates, in this checkout or in a cloud session it
starts, is authored AND committed as `Adrien MOYAUX
<49562406+adrienm7@users.noreply.github.com>`, never as Claude or another tool
identity, whatever a harness hook or default asks. Set `git config user.name`
and `user.email` to that identity before the first commit, pass the rule to
every child session, and keep tool attribution out of messages (the strict
convention lint already rejects attribution trailers).

## System keyboard layout features are the same on every OS (2026-11-06)

Every feature about the user's system keyboard layout follows macOS on all
three OS. A driver start applies the layout of the live pause state (resume
layout running, pause layout paused; `PauseSwitchPolicy.startup_event` and its
AHK twin, pinned by the `startup` vectors of `pause_switch_vectors.json`), a
pause, a resume and a user quit switch as before, and a pause transition that
already ran since init (a restored pause) keeps its choice over the start.
Layout > « Input sources » (`active_layouts`) is declared for every driver: the
active layout ticked, a pick switching the system (macOS TIS, Windows
`KLS_Select` on the user's installed layouts, Linux GNOME gsettings, the KDE
Plasma keyboard daemon over D-Bus, or setxkbmap; other Wayland compositors show
`menu.layout.active_layouts_unsupported_desktop`). Installing Ergopti into the
system is on every OS, from the layout manager window since 2026-12-20 (below):
macOS and Linux for the user, and Windows through « Install for all users »,
the elevated registration of the DLLs built from the layout's source (the
release package download it replaced was `packages/layout/layouts/src/windows/engine/system_layout_install.ahk`). The Windows installer is
UNSIGNED by decision (2026-11-06), and the row's label says it; since 2026-11-07
(confirmed 2026-11-08, below) the row opens its download instead of running it. Its keyboard DLL is
generated from the registry `.keylayout` (`codegen-windows-keyboard-layout.cjs`,
written from kbd.h, no MSKLC; kalamine may be read for ideas, never copied)
and built in CI
(`packages/layout/generator/docs/windows-keyboard-layout.md`). Action: a new layout feature lands
on the three drivers or names its blocker in the row's reason; change the
Windows layout through the `.keylayout` and its generator, never the DLL.

## Dead keys: one lifecycle contract, macOS output for the magic key (2026-11-06)

Every OS follows the native macOS dead-key behavior. A continuation with no
composition types the dead key's terminator, then that key: Windows already
did, Linux gets it from explicit fallback lines both XKB converters write. An
expiry (the legacy Windows two-second wait) or Ergopti's pause cancels the
pending dead key: nothing is typed and nothing composes later; the Windows
registry engine resets its pending state from `Ergopti_OnSuspendEnter`. A
named control that completes a dead key is replayed with the modifiers the
capture recorded (OSW-001, extended to the legacy `DeadKey` path), never
stripped. On macOS and Linux the pending state belongs to the OS or the
receiving application, which Ergopti's pause does not reach; canceling it
would mean injecting a key, which is not done. The Ergopti+ magic key inside a
dead key types what macOS types (j, ξ, ʲ, ⱼ in the circumflex, Greek,
superscript and subscript states) on Windows and Linux too, pinned by shared
keystroke vectors.

## Open parity questions follow the most complete OS (2026-11-06)

Every Linux or macOS parity question left open in TODO (feature inventory,
end-to-end, one-shot Shift) is settled by one rule: the OS whose existing
implementation is the most complete defines the contract, and the others
follow it. Do not ask again per feature. Where a follower cannot reach the
contract with its native tools, it refuses loudly rather than degrade
silently (Linux clipboard borrowers refuse a clipboard holding formats the
text writers cannot restore, LCP-001), states the reason in the menu and
diagnostics, and keeps the full implementation as a TODO follow-up. An item
that needs real hardware goes under "To confirm on ...".

## An installed release whose restart was refused waits, it never fails (2026-11-06, MUR-001)

When the Versions install has installed a release (Linux) or armed the app swap
(macOS) and the restart is refused, the shared session
(`packages/services/updater/src/common/engine/release_install.lua`) holds it as `restart_pending`: the
page says it is installed and offers « Redémarrer maintenant »
(`complete_install_restart`), the About check row becomes « Redémarrer pour
terminer l'installation de {tag} », a window opened later is seeded with it,
and a new install is refused meanwhile. It is never reported failed or idle.
macOS bounds the hold by the swap worker's own wait
(`release_installer.SWAP_WAIT_SECONDS`, the `SWAP_WAIT_TICKS` the script
counts) and then reports `install_error_restart_expired`, since the worker
replaced nothing. Windows has no such state: a refused exit makes the updater
cancel its swap worker (`_Updater_FailSwapTransaction`), so its failure is
true and its reason set leaves out the two macOS swap-only reasons.

## A published owned runtime gets « Réparer le service » (2026-11-06, MRT-004)

An already published macOS owned runtime whose service needs recovery
(`runtime_job_not_loaded`, or a first install that ended
`files-published-service-cleanup-pending`) is to get its own localized repair
action, not the install row: `--owned-install-first` refuses an existing
`Runtime` by design. Built 2026-11-11 as the helper role `--owned-repair-service`
(launcher `--request-owned-runtime-repair`): it adopts only an exact owned
Core or VirtualHIDDevice plist and keeps the first-start `core.json` absence
fence unchanged (a present system `core.json` refuses and is never moved),
decided by the coordinator overnight, to review by the maintainer. It ships
with the next runtime build. Windows and Linux run no installed privileged
remap service, so they have no counterpart.

## The layout menu keeps layers and rows apart (2026-11-03)

The Windows Keyboard layout menu read as a duplicate: the Base/Shift and AltGr
emulation rows, then the four `layout.emulate_*_row` switches. Both axes stay,
because they answer different questions (which Ergopti layers the emulation
types, and on which keyboard rows). The layer rows sat under the header
« Couches émulées » (`menu.layout.header_layers`), and since 2026-11-19 open
the layout tuning section (« The layout menu: input sources, emulation,
tuning »); the row switches moved into
the submenu « Rangées émulées (apprentissage progressif) »
(`menu.layout.emulated_rows`, `layout_emulated_rows_group` in `menu.toml`),
since switching rows on one by one is how a user learns the layout gradually.
macOS and Linux emulate the layout too since 2026-11-06 (see « Layout
emulation on the three OS ») and draw the same rows.

## Windows boot: autocorrection registers after ready (2026-12-12)

The Windows boot registers the autocorrection (every language pack's
autocorrection section with the elision guards and the « … » rule, and the
common families) after ready, like the emoji and symbol sections, accepting
about a second without autocorrection after each load or reload. Its sequence
blocks stay reserved at the boot position (`_HS_DeferAutocorrection`), so the
finished table equals an inline load; a live rebuild registers it inline. The
layout, distances, SFB and roll reductions, the magic key's text expansion,
the dynamic hotstrings, the repeat key and the personal files stay before ready:
users type them from the first key. macOS and Linux keep their synchronous
load: the whole Lua catalogue, autocorrection included, cost about 110 ms in the
2026-11-11 performance audits (Lua CPU in a container), against 0.3-0.6 s for
the Windows autocorrection alone, and macOS sorts its registry once, so a late
batch would pay a second sort.

## Windows boot: keyboard before tray, early tray click queued (2026-11-03)

The Windows boot registers the layout, shortcuts, tap-holds, hotstrings and the
prefix watcher first, and builds the configured tray root only then, still
before readiness: the first keystroke never waits for the menu build. A tray
clicked before input is ready is queued and opened once it is, because an open
native menu stops the auto-execute thread and three boots of 3 November waited
24, 26 and 446 s on one. The startup smoke's shell receipt asserts this order.

## Restore holds its stage by handle (2026-11-01)

The audit's "restore staging substitution" is fixed on Windows, after two rejected
designs: a raw copy lost streams and metadata, and a pinned `CopyFileW` still wrote
through a replaced ancestor. `FSCopyReplaceAtomic` resolves one pathname, the anchor
folder. Every folder below opens relative to its parent without delete sharing, the
stage opens relative to its folder sharing nothing, `BackupRead`/`BackupWrite` copy
what `CopyFileW` copied (content, named streams, extended attributes) by handle, and
the rename goes through the stage's handle into the folder handle. No native helper
is needed: ntdll and kernel32 cover it. `test_config_restore_custody.ahk` runs a
separate process against it and, as a control, against the old pipeline.

macOS and Linux have the same hole and cannot close it: POSIX renames by name and
denies a same-user process nothing. The shared `owner.restore` reads each file back
and reports a substituted one as a failure, naming the pre-restore backup. A foreign
file can still reach the destination there, but never as a success.

## N-gram keys are token encoding 2 (2026-11-01)

A key is a run of markers from `common/metrics/data/keystats_tokens.json`, the escape `[[`
for a typed `[`, and single characters, so `[BS]` no longer reads as both a Backspace
and four typed characters. The long spellings won (`[PAGEUP]`, `[PAGEDOWN]`,
`[DELETE]`); `[PGUP]`, `[PGDN]` and `[DEL]` stay aliases because raw events keep them.
Change the JSON, run `tools/codegen/metrics/codegen-keystats-tokens.cjs`, and replay
`token_encoding_vectors.json`.

Stored data moves once, and raw events are never rewritten. Windows (cache format 16)
and macOS (aggregate revision 3) rebuild every key from the raw events, which were
never ambiguous, keeping the old image as `*.pre-ngram-encoding-2.bak`. Linux has no
replay, so `ensure_token_encoding` writes a `VACUUM INTO` backup, then rewrites its keys
and records the version in one transaction. Its keys are read with the family's token
count; a key with two readings of that length takes the earliest marker, so such a
row can be wrong on Linux only.

## The Windows proxy override takes every relay of the grammar (2026-11-01)

https relays, socks5 relays and credentials in the address are accepted on Windows
instead of refused. Each PowerShell channel (managed worker, updater staging,
artifact engine, Ollama archive) hops through a loopback listener in its own
process; the daemon reads the real relay from `HTTPS_PROXY`. The system curl
serves loopback requests only, so no override reaches it. A credential lives in
a DPAPI envelope in config.toml (the whole relay, sealed once at start when found
clear) and in the private environment of a network worker, never in the driver's
own environment, a log, command line, receipt or request file;
`test-windows-proxy-override-e2e.cjs` proves each form. macOS and Linux keep the
relay in clear in their settings store: their route decisions read it synchronously,
the Keychain answers asynchronously through the signed launcher, and secret-tool
hands the keyboard to the desktop. Moving it means caching the secret at start
there, and the macOS prelude still writes the relay into shell text.

## Perplexity speaks the Agent API (2026-11-01)

Perplexity left Sonar chat completions for the Agent API on the three drivers:
format `perplexity_agent`, `POST <base_url>/agent`, base
`https://api.perplexity.ai/v1`, default model `perplexity/sonar`. Its image input
takes a URL, so it serves every text use and no screenshot. `GET /v1/models`
declares no authentication, so the save-time ping proves the address, not the key;
the Test action sends a real request. The shapes come from the docs and were only
run against the fake of `tools/test/lib/fake-network.cjs`: no key existed for a
live call. No retirement date is recorded, none being confirmed by Perplexity.

## DashScope keeps `dashscope-intl`, a workspace domain is optional (2026-11-01)

The default address stays the shared `dashscope-intl.aliyuncs.com`. Alibaba calls
it legacy but available and recommends workspace-dedicated domains, so the
provider's `optional_address` block in `api_providers.json` adds one optional
field to the add-entry form on the three drivers. Empty keeps the catalogue's
address; a value must end with `.maas.aliyuncs.com`. Such a domain takes only a
key of its workspace. `llm/api_url_template` (Lua, AHK port) owns the rule and
`api_url_template_vectors.json` pins it.

## Windows keeps the system curl (2026-11-01)

The Windows driver runs `System32\curl.exe` and does not pin its own copy, the
SYS class of the owned-runtimes registry. `HTTP_CheckCurlAtStart`
(`windows/core/network/adapters/http_client.ahk`) names its absence or a version below
`HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION` in words. Do not propose a pinned curl again
unless that check stops being enough.

The dialog belongs to the AI (2026-11-01): `HTTP_ScheduleCurlCheck` runs at boot
when the AI is on and when it gets turned on, and with the AI off nothing opens.

## French sticky modifiers are « rémanents » (2026-10-31)

The French sticky-modifier labels say « rémanent »: `📌 Maj rémanente`,
`📌 Ctrl rémanent`, `📌 Option rémanente`, a chord `📌 Cmd + Maj rémanents`, and
the delay strings say « modificateur rémanent ». Other Latin-script locales keep
their own wording. Since 2026-11-03 each `sg_actions.sticky_<mods>` value is a
template (`📌 {1} rémanents`) whose `{1}` the modifiers fill from the key name
table on the platform that shows it (`packages/features/actions/src/common/engine/actions/sticky_label.lua`,
Win and Alt on Windows); keep the gender and number agreement in the template.
The French rows of
`common/tests/corpus/menus/script_action_original_catalogue_projection.json`
pin the labels.

## Dutch rolls are "Rolbewegingen" (2026-10-31)

Dutch names the rolls category "Rolbewegingen" (`category.rolls`,
`hs_config.cat_rolls`, and the `nl` description of the registry's
`ergopti/hotstrings/rolls.toml`): "Rollen" means "roles". The locale
completeness gate fails if Dutch falls back to the English "Rolls", which is no
longer allowlisted.

## The local servers "none" row is one sentence (2026-10-31)

When a finished sweep found no local AI server, the menu row says
`menu.llm.local_servers.none_detected` (« Aucun serveur local détecté ») and
lists no server; the names stay in the local servers panel and the "other
address" submenu. The row of a running sweep (`searching`) keeps the list. The
shared `packages/services/ai/src/common/engine/local_servers/menu.lua` owns the rule; the Windows twin
follows through the PC handoff.

## config.toml `[script]` wins at start on macOS and Linux, without migration (2026-10-31)

A `config.toml` `[script]` row (`locale`, `log_level`, `show_error_dialog`) wins
over the native store (hs.settings, storage.json) at start, as on Windows:
`common/settings/engine/scope/script_config_authority.lua` writes it into the native alias
(`infra/script_scope.lua` `adopt_configured`) before the error window, the log
level and i18n read it. There is no migration or adoption marker (sole user,
clean state): nothing is copied between the stores. Only a shipped locale code
is adopted. What an absent row means is settled by the entry below (2026-11-21).

## An absent `[script]` row reads as its default on macOS and Linux, the locale excepted (2026-11-21)

Decided by the agent on 2026-11-21 and validated by the maintainer the same
day (TODO « Configuration rows outside a reload », question 1, option a;
« Configuration rows outside a reload are validated » above). A `[script]`
row that a restored or hand-edited `config.toml` lacks (`log_level`,
`show_error_dialog`, `reading_font`, `reading_spacing`) clears its native alias
day (TODO « Configuration rows outside a reload », question 1, option a). A
`[script]` row that a restored or hand-edited `config.toml` lacks
(`log_level`, `show_error_dialog`, `reading_font`, `reading_spacing`) clears
its native alias
at the next start, so its owner reads the manifest default, as Windows reads an
absent row from its only store. Every menu or wizard change writes the row
through the sparse operation, held or not (`rewrite_configured`, Linux
`edit_setting`), so the next start reads the same choice; a change to the
neutral value of an absent row writes nothing. Reasoning: one source of truth
(the file), no stale native value surviving a restore, no fallback.

The locale follows the same rule since the maintainer settled its neutral
value on 2026-11-21 (« The locale's neutral value is the absent row » above):
the former exception (`NATIVE_KEPT_WHEN_ABSENT`) is gone from
`script_config_authority.lua`.

Question 2 (an external edit of `config.toml` while Linux runs), decided by the
agent on 2026-11-21 and validated by the maintainer the same day: option a,
today's behavior.
The Linux watcher rescans the hotstrings on any `.toml` change and every other
row waits for a reload, as on macOS (whose watchers drop config.toml) and
Windows (no watcher). Reasoning: no OS re-reads the whole file live, a full
live re-read would need a cross-owner transaction on all three drivers, and
ignoring config.toml on Linux would remove a working hotstring path for no
parity gain. Nothing changed in code; no platform row is needed, as the menu
rows are the same on every OS.

## Decisions without code of 2026-10-31

- **Published release notes** that carry agent session lines are rewritten
  once by the coordinator; `build_changelog.py` already strips them from new
  notes.
- **The `WH_KEYBOARD_LL` probe** (`windows/.../input_probe.ahk`) stays in the
  release exe, flagged or not by a corporate proxy.
- **Windows builds the timer-delay ceiling and key-chord policies** that macOS
  and Linux replay (`common/tests/corpus/timer/delay_ceiling_vectors.json`,
  `packages/features/tap-hold/tests/common/unit/tap_hold/key_combination_chords.json`); the work is in
  the PC handoff.
- **`dev` history is kept as it is**: the October 22 commits whose message
  belongs to another change are not rewritten.
- **Item 109 (branded debug GUI) and a real `Comments` field in the exe's
  version resource** go to the PC agent (handoff).
- **L115 is closed**: the provider error envelope guard did not reproduce
  under WSL LuaJIT (6 of 6 runs pass); reopen only on a new failing run.

## Every owned-runtime row is decided (2026-10-31)

The maintainer accepted every row's proposal of the owned-runtimes inventory.
The rows live in `common/core/network/data/owned_runtimes.json` (decision
PIN/SYS/OPT/DELETE/NA, status done/follow_up); where a proposal named two ways,
the first is decided and the second kept as `alternative`. WebView2 stays the
Evergreen system runtime (2026-10-27). Edit the JSON, then run
`node tools/codegen/network/codegen-owned-runtimes.cjs`; never hand-edit the generated
tables of `apps/ergoptia/docs/design/owned-runtimes.md`. Do not re-raise per-row choices.

## One shared config template for the three drivers (2026-10-31, PAR-73)

The default `config.toml` of the three drivers is generated once, in
`common/_generated/config_template.toml`: a shared key appears once, a
driver-only key or a default the drivers disagree on is written
`platform.<driver>.<key>`, and each driver's table order is
`[platform.<driver>] sections`. The `{windows,macos,linux}/_generated/config_template.toml`
files stay committed as byte-exact projections
(`tools/lib/features/config-template-projection.cjs`, proved by
`test-config-template-shared.cjs`) because the .deb/.rpm, the macOS .app and
the AHK smoke test ship or seed them. No driver reads a template at run time:
the effective defaults come from the features manifest. Change them only
through `npm run build:manifest`.

## Shared local-server ports are told apart by response fingerprint (2026-10-31)

vLLM shares 8000 with oMLX and TabbyAPI 5000 with text-generation-webui. Each
row of a shared default address declares `fingerprint { model_field, equals }`
in `packages/services/ai/catalog/common/local_servers.json`, matched against the `owned_by` of
`GET /v1/models` (`vllm`, `tabbyAPI`, `omlx`, `user`).
`packages/services/ai/src/common/engine/local_servers/fingerprint.lua` and the shared discovery
controller keep one row per answering address: the fingerprinted row, else the
address's default row (first in `server_order`), which is also kept on 401/403.
A generic entry at a shared address belongs to the default row only. A merged
row per port and order-only affinity were rejected; add a new port collision
as a new fingerprinted row.

## A clone run reads the published layout registry unless the clone changed it (2026-10-31)

A source run (developer mode or any run from a checkout) reads the published
layout registry like a release, from its channel's branch with the same cache
and ETag, unless `git status --porcelain --untracked-files=all` lists changes
under the clone's `packages/layout/layouts/catalog/common` (index.json and the layout files
count, untracked included); then it shows the clone's folder without HTTP. A
git failure shows the clone's folder and logs an ERROR: the clone is the code
being run, and the published registry would hide a local edit. The decision is
shared (`Catalogue.registry_source` and `registry_changes_args` in
`packages/layout/layouts/src/common/engine/composer/catalogue.lua`); the Windows port is in the PC handoff.

## Decisions moved out of TODO by its 2026-10-31 shrink

- **Every web-view page has a toggle action (2026-10-27).** Ten actions of the
  shared catalogue (`common/shortcuts/data/actions/actions.toml`, group "UI"):
  `open_metrics_typing`, `open_metrics_apps`, `open_hotstrings_editor`,
  `open_paths_editor`, `open_hotstrings_settings`, `open_layout_manager`,
  `open_layer_editor`, `open_model_browser`, `open_changelog`,
  `open_healthcheck`. Closed or hidden: open and focus; covered by another
  window: bring to front, never close; frontmost: close through the page's own
  close. Owners: macOS `core/ui/ui/window_toggle.lua`, Linux `core/ui/ui/webview_manager.lua`
  `toggle()`, Windows `GestureToggleOrFocusUI`. Not toggles, on purpose:
  onboarding (a shortcut would abandon a half-finished setup), the download
  window (owned by a running download), the release notes (a pane) and the
  contextual dialogs. A model-browser rework keeps macOS `ui/model_browser`
  `window()`/`close()` and the `set_opener("model_browser", …)` line of
  `menu_llm/models_selector.lua`.
- **Windows app categories follow macOS and Linux with no migration
  (2026-10-30).** The shared TOML writer is the reference, the installed-record
  corpus follows Lua, and `metrics\app_categories.json` is no longer read.
- **Cloud providers not added (2026-10-30)**, reasons in their commits: GitHub
  Models, Lambda, 01.AI, Aleph Alpha, Liquid AI, Writer, Tencent Hunyuan,
  BytePlus ModelArk, Cloudflare AI Gateway.
- **Local servers left out of `local_servers.json`**: AnythingLLM always needs a
  key and takes a workspace slug as the model; Msty documents no port or
  dialect. Foundry Local (Windows) and `mlx_lm.server` (macOS) belong to those
  drivers, not to the shared list.
- **Superseded 2026-11-06 (layout emulation on the three OS):** the layout row
  switches stay Windows-only. `layout.emulate_*_row` mixes
  Ergopti rows with the OS layout, which has no `.keylayout` source on macOS or
  Linux; an Ergopti bundle source types digits on both levels, so its rows stay
  greyed on macOS. The number-row options work everywhere by rebuilding the one
  generated `.keylayout` (`packages/layout/editor/docs/layout-option-emulation.md`).
- **Forced number-row output is not owed by a hook (item 107).** macOS and Linux
  apply the number-row ordering and edge keys by rebuilding the layout, so the
  Linux hook's input+XI2+writer join is deliberately unreachable
  (`apps/ergoptia/docs/design/linux-number-row-runtime.md`).

## Earlier decisions (moved from TODO, 2026-10-31)

- **Delta updates (item 22)**: withdrawn by the maintainer; full signed downloads stay below 20 MB.
  Full signed, checksummed downloads keep one install and rollback path, without delta-base
  selection, patch rebuild or extra fallbacks. Reconsider only if release size or measured
  repeated-download cost grows.
- **Report a bug has no review screen**: the report is reviewable on GitHub (October 21).
- **Not defects after native review**: L48, L83 and the release-notes CR handling on Windows; L30,
  L85, L88 and L18 on macOS.
- **Configuration file style (October 20)**: `config.toml` keeps the 5/3 blank-line style everywhere
  (templates and the Windows writer); `windows/_generated/config_template.toml` changes only
  through `npm run build:manifest`; the release list and its ETag persist across restarts.
- **Credentialed redirects** are not followed, by design (L42).
- **Unsigned stable Windows releases** are authorized until SignPath signing is integrated (item
  132).
- **The AHK suite watchdog** is not raised to make a run finish; shard the suite instead.
- **Obsolete configuration scalars** are preserved until explicit cleanup; ordinary saves refuse a
  colliding subtree (ADR-009).
- **Unicode general categories and graphemes** are out of scope for the metrics character classes
  (L137); there is no Lua 5.4 AT-SPI backend, the FFI needs LuaJIT (L67).
- **A stored layout or number-row choice is never rewritten** by a layout change: where it cannot
  apply it stays ticked, grayed and suffixed « — non appliqué », and applies again by itself.
- **Moving the Karabiner lease token out of the rule text** is impossible: Karabiner compares
  variables only to fixed values. Fewer recovery deploys need fewer lease failures first.
- **Do not deduplicate the macOS Swift launcher XCTest classes between E2E and Build.** The managed
  native E2E cells run the SDK, logger and daily-log cohorts on macOS 15 (Apple silicon and Intel);
  Build's full Swift run repeats them on macOS 26 (`macos-latest`). Skipping them in Build saves
  about 42 s of 364 s of test time (measured 2026-10-20, run 39388400901) and nothing on the
  critical path, and drops their only macOS 26 coverage. Job, lot and step names state each cell's
  macOS version, read from `HOSTS` in `tools/ci/verdicts/macos-stage-roles.cjs`.
- **Windows unit shards are grouped by test category, not by duration.** A new test file with no
  category fails a gate; a minute more of wall time buys a CI whose red job says what broke.
- **Ergopti's own Karabiner follows Ergopti running, not a menu switch (2026-10-31, ADR 011).** While
  Ergopti runs and is not paused it always uses its own Karabiner runtime and closes a running user
  Karabiner-Elements; paused or quit, it stops its runtime and restarts the user's Karabiner only if it
  closed it (a persisted marker, so a crash or forced quit still restores it). No Tap-Hold or other
  feature switch takes part; the default-on consent row « close other Karabiner apps while Ergopti is
  running » stays. The shared-mode merge into the user's `karabiner.json` is retired.
- **Maintainer workflow**: partial work is delivered into dev after the feasible container or CI
  work, with native or device gaps documented here rather than holding a branch.

## Defaults and recommended values (2 November 2026)

A manifest row is a feature or a setting. A feature changes the keyboard or the behavior: its default is neutral (off, none) and its recommended value is the Ergopti setup, so an empty config leaves the keyboard alone. A setting says how a feature works once active (prediction style and count, indentation, delays, the password and address bar filters): its recommended value equals its default. An option missing from the file takes its manifest default, not `false`. "Restore recommended" puts back every recommended value, adjusted settings included: the user wants to revert their trials. Each row declares its `family`; `test-feature-family-rule.cjs` and the generator enforce the rule, exceptions justified in the manifest (`rule_exception`, `restore_exempt_reason`).

## Built-in hotstring sections wait their declared delay (3 November 2026)

A built-in section waits, in order: the user's own delay (the override file, then
on Windows the section's `time_activation_seconds` in config.toml), else the
`time_activation_seconds` its manifest row declares, else its category file's
`[_meta]` delay, else the 0.75 s base. The base is only for sections that
declare nothing (the user's personal files, rows without a delay). Every driver
reads it through `hotstrings.languages.section_default_delay` or its AHK twin
`HotstringsSectionDefaultDelay`. "Restore recommended" keeps writing the
recommended value where the inheritance differs, so today it writes no delay.
A category file's `[_meta]` delay names the delay its declared sections wait,
which the category rows of the delay menus show; a CI check pins the two equal.

## One recommended gesture set, in the macOS direction (3 November 2026)

The recommended gestures are the same on every OS, in the macOS direction where
the content follows the fingers: three fingers left / right = next / previous
tab, up / down = new / close tab; four fingers left / right = next / previous
desktop (`space_next` / `space_prev` on macOS), up / down = next / previous
window of the active app; `tap_3` = `left_click_toggle`, `tap_4` =
`alt_tab_monitor`; on macOS five fingers up / down = `mission_control` /
`app_expose` (the macOS order), so both overviews survive turning the system's
four-finger gestures off. The three-finger horizontal swipes scale with the
distance (mode "incremental"; on Windows through the raw touchpad reader since
2026-11-11, see the first entry), and the four-finger swipes stay one step per
swipe everywhere. Switching the tab swipes to x1 was refused on 2026-12-03:
the incremental mode itself is what must behave. Every incremental swipe (two
to five fingers, every direction) runs its first action at the swipe minimum
(1.5 mm, `incremental_first_step_mm`), each further one after its direction
family's step (the manifest's `gestures.sensitivities` defaults: 25 mm
horizontal and diagonal, 20 vertical, sized on the 13-inch MacBook Air's
trackpad in that section's header), and reverses only
after half a step; a normal 10 to 20 mm swipe runs one action, a long sweep
two to four. Config v25 moves the shipped steps (3.5, and 25 for the
three-finger vertical swipes) to the family's; the matrices
`test_incremental_direction_matrix` (macOS, Linux, Windows) and
`test-gesture-defaults-single-source.cjs` pin it. Linux
keeps the 2026-10-24 rule for its swipes, which stay "none": the touchpad is
read without a grab, so the desktop acts on the same swipes (a double action);
its five-finger swipe stays "none" too (no Mission Control equivalent). macOS
cannot take the system gestures over, so its Gestures « Infos… » dialog tells
the user to turn the four-finger swipes and Look up off first. The set lives in
the features manifest (`recommended_per_platform`) and
`test-gesture-defaults-single-source.cjs` pins it.

## Never a double action on macOS; menu rows stay short (3 November 2026)

While a three-or-more-finger macOS gesture is on (Spaces, Mission Control, App
Exposé, Look up, the three-finger swipes or drag), the Ergopti slots it covers
are grayed in the Gestures menu with a suffix of about 20 characters
(« — pris par macOS ») and the engine does not fire them; turning the macOS
gesture off brings them back without a reload (`gestures/conflicts.lua`
rechecks the Trackpad and Dock preferences within `system_prefs_recheck_ms` of
a visit to System Settings, and every `system_prefs_idle_recheck_ms` for a
change made elsewhere, off the touch path, and never writes them). The long explanation goes in
« Infos… », never in a row: every menu row stays short so the menu does not
stretch.

Extended by the maintainer on 19 December 2026 (field report, macOS 26),
reversing « two-finger touches never block a slot »: the two-finger gestures
are macOS's too. Every two-finger swipe slot, diagonals included, is always
taken (`always = true` in `conflicts.lua`): a moving pair is the native scroll
on both axes, macOS has no switch to turn it off, and the engine never
swallows a pair's scroll. `tap_2` is taken while it is the secondary click:
`TrackpadRightClick` on (unwritten means on) and Tap to click on (`Clicking`
or the current-host `com.apple.mouse.tapBehavior`, unwritten means off). A
stored binding is kept, grayed and never fired.

## The Gestures clear restores the Windows touchpad (3 November 2026)

« Tout effacer (comportement du système) » in Gestures, and the global clear
that composes it, also put the Precision Touchpad registry back on Windows: the
values backed up before Ergopti's first gesture configuration, or, without a
backup, the Windows factory defaults declared in
`precision_touchpad_registry.toml`. The separate Configuration row « Restaurer
les gestes du pavé tactile Windows » is gone. The Windows factory defaults stay
the real Windows values; they are not Ergopti's recommended gestures.

## Linux fires the horizontal axis gesture slots (6 November 2026)

`swipe_3_horiz`, `swipe_4_horiz` and `swipe_5_horiz` stay offered on Linux and
now fire (LIN-009 / LG-001): they are not hidden. An axis slot is the binding
of both horizontal directions of its finger count. A straight left or right
swipe whose own direction slot is unbound runs the axis slot's action; a bound
`swipe_N_left` / `swipe_N_right` always wins, so one gesture never runs two
actions. Diagonals, vertical swipes, taps and two fingers have no axis slot.
The decoder's shared direction thresholds apply unchanged, and Linux fires once
per completed gesture (no incremental repeat: modes and sensitivities stay
macOS only). `packages/features/gestures/src/linux/engine/manager.lua` (`dispatch_gesture`) owns the
rule and `test_gesture_axis_slots.lua` pins it from evdev frames. The macOS
engine does not read the axis slots yet (it resolves only direction slots);
bringing it onto the same rule is a separate TODO item, not a reason to change
the Linux rule.

## AI predictions run only while the user does nothing (6 November 2026)

A prediction is requested only through the typing pause (the existing debounce)
and shown only if the user stayed idle until the answer arrived. Any activity
cancels the debounce, the request in flight (its late answer, retries and
pacing timer are dropped) and hides the tooltip at once: a non-zero pointer
move, a click, a wheel or touchpad scroll, a trackpad gesture, an application
or window switch, or a key the tooltip does not own. The keys that act on a
shown prediction (accept, select, cycle) and bare modifiers do not count;
zero-distance motion and Ergopti's own synthetic events do not count. No
setting, no minimum-display grace window and no pointer travel threshold (the
Windows 100 px threshold is retired). Activity is not navigation: the AI
context survives a move or a key, while a click keeps its own reset. Owners:
macOS `prediction_engine.revoke_for_activity` (O(1) in the keymap mouse and
keyDown taps) and the keymap utils app/window watchers; Windows
`LLM_Bridge_OnUserActivity` from the pointer watcher, `_OnPrefixKeyDown` and
the AltGr foreground WinEvent hook; Linux `prediction_engine.note_user_activity`
from `on_pointer_event`, `on_consume` and the existing focus poll.

## Date hotstrings are bare on every OS (6 November 2026)

The dynamic date hotstrings are `td★`, `dt★` and `date★`, without an `@`, on
Windows, macOS and Linux. Windows registers them without the AHK `?` flag, so
the shared word-start rule (`HSE_IsWordChar`, as `word_boundary_allows` in the
Lua engine) applies: they never fire inside a larger word. The `@td★` / `@dt★` /
`@date★` spelling is retired; `@` stays the prefix of personal-information
tags only.

## The +33 phone form drops only a leading 0 (6 November 2026)

The international phone hotstring (`+33` followed by the first digits) types
`+33` plus the stored number with a leading national `0` removed, on every OS.
A number that does not start with `0` keeps all its digits; Windows no longer
cuts whatever digit comes first (`_DynHS_InternationalPhone`).

## A refused credential is never retried (6 November 2026)

A failed AI prediction call is not retried when the credential was refused:
HTTP 401/403, a missing key, or a provider "invalid key" message (Gemini
answers 400 "API key not valid"). The request also sends no further variant;
it ends. Every other failure keeps the shared retry policy (extra tokens,
higher temperature). One verdict serves the drivers: `llm/failure_class.lua`
for macOS and Linux, `LLM_ApiCommon_IsAuthenticationFailure` for Windows, both
replaying `packages/services/ai/tests/common/unit/auth_failure_vectors.json`.

rule and `test_gesture_axis_slots.lua` pins it from evdev frames. macOS applies the same rule
(`resolveSwipeSlot` in `packages/features/gestures/src/macos/engine/engine.lua`, on the commit and
live paths; `test_gesture_axis_slots.lua`). Windows has no axis slots: the OS
recognizes its gestures. No `swipe_N_vert` slot exists on any OS.

## Crash reports are redacted before persistence on macOS too (2026-11-06)

macOS local crash reports pass the whole encoded document through the logger
redactor before opening the file, and a redactor that cannot answer refuses the
report (no raw fallback), as Linux does. Windows keeps its documented full local
detail.

## An accepted deferred connector honors pause and AI-off (2026-11-06)

Windows runs an accepted agent connector on a fresh timer thread; it is refused
when the script is paused or the AI is off by the time it starts, like ordinary
accepted text. macOS and Linux run the connector on the acceptance itself.

## The Linux WPM widget does not need the tray (2026-11-06)

The floating WPM widget is drawn without --tray, as on Windows and macOS: the
daemon pumps the widget's own GLib context instead of leaving it to the tray's
pump. WPM pointer-hide and color precedence align on Windows (mouse after the
last keystroke hides unless a preview is up; AI, then hotstring, then
autocorrection); the Lua trackers still owe that change.

## The WPM readout sits in the Windows notification area too (6 November 2026)

Aligned on macOS and Linux: Windows shows the live typing speed as a second
notification-area icon with the number painted on the source color, shown
while typing (`metrics/ui/wpm/tray_readout.ahk`, `tray/adapters/notify_icon.ahk`). The
`metrics_menu.wpm_menubar` / `menubar_colors` rows and the two
`metrics.wpm_menubar_*` keys are declared on `ahk`;
`platform_reason.wpm_readout_needs_a_menubar` is retired. Windows alone decides
whether a new icon starts in the overflow; the user pins it.

## Output types instead of pasting over a borrowed clipboard (6 November 2026)

When another family borrows the clipboard (a selection read, a plain paste, an
Apps or Search capture), macOS TextSender and keymap output do not snapshot it:
they type the text as keystrokes, as Windows' `SendInstant` does when the
shared clipboard owner is busy. Output is neither dropped nor delayed
(`clipboard/borrowers.lua`, MCP-002).

## The one-shot Shift timeout is a user setting on every OS (6 November 2026)

Aligned on macOS: `sticky_timeout_ms` (2000 ms registry default) is editable on
Windows (`_TH_CommitOneShotTimeoutMs`) and Linux (`set_one_shot_timeout_ms`),
each with a tray row, in `config.toml` `[tap_holds]` on every OS since config
schema v22; only a positive whole number of milliseconds is admitted, no zero
or unlimited.

## CapsWord setting changes reach the running session (6 November 2026)

Aligned on macOS: a delimiter, pointer or idle-delay change acknowledged by the
CapsWord menu applies to the session already running from its next event; a
new delay counts from the last keystroke and 0 stops the idle check. A hand
edit of `config.toml` still waits for the next activation. Linux owner:
`modules/shortcuts/manager.caps_word_policy_published`, called by
`caps_word_auto_off` after each acknowledged write.

## The CapsWord star delimiter is the literal ★ (6 November 2026)

Aligned on the policy every OS already applies (Windows documents it): the
CapsWord ★ delimiter is the built-in literal ★, not the renamed magic key, and
its menu caption says ★ on Windows, macOS and Linux.

## CapsWord variants follow one contract (6 November 2026)

The catalogue action toggles on every OS (macOS used to re-request ACTIVE).
The keys that always ended it became settings on 2026-12-23 (last entry of this
file). A modifier pressed alone is no keystroke for the idle delay (macOS and
Linux; Windows follows).

## The magic-key repeat has the magic key's activation window (6 November 2026)

Aligned on macOS: the repeat fallback fires only within the magic key
category's delay (`magickey`, 0 = always) measured from the repeated letter,
complex-key widening included, on every OS. Linux gates it in Main's
character callback (`RepeatKey.WINDOW_CATEGORY`), Windows through the
dispatcher's time gate (`HSE_RepeatWindowSeconds`). An expired registered
candidate must not mask the repeat (macOS and Linux); Windows still lets it.

## One-shot Shift is a generic action on every OS (6 November 2026)

Aligned on Windows (`one_shot_shift`) and macOS (`sticky_shift`): the one-shot
Shift is a catalogue action any origin can run (gesture, keyboard slot, tap),
with the shared results, magic-key and title rules; system StickyKeys is not
its equivalent. Key-combination chords keep refusing it on every OS.

## Every one-shot modifier exists on every OS (13 November 2026)

Every `sticky_*` action (single modifiers, combined chords such as Ctrl+Shift
or Win+Ctrl, Hyper) runs on Windows, macOS and Linux; system Sticky Keys is not
their equivalent. Linux arms them in the tap-hold engine
(`tap_hold_engine.lua` `arm_sticky`, through `keyboard_hook.arm_action_sticky`):
the next key that is not a modifier goes down wrapped, once, each modifier
toggling on its own as on macOS. Their timeout is the one-shot Shift's,
`[tap_holds] sticky_timeout_ms`, where 0 means no time limit
(`packages/features/tap-hold/src/common/engine/one_shot_timeout.lua`, AHK `TapHoldValidOneShotTimeoutMs`).

## An immediate Backspace restores the trigger on every OS (6 November 2026)

Aligned on Linux: a Backspace pressed right after a literal expansion erases
it and types the trigger back, outside the matcher. Anything else first
(another key, a click, a focus change) voids it, and Ctrl/Cmd/Option+Backspace
stay the application's. Owners: Linux `_undoable` in `ergopti_hotstrings.lua`,
macOS `Expander.undo_on_backspace`; Windows is still to build.

## The metrics dashboard reads the live store and offers reset, export, purge (6 November 2026)

The metrics dashboards (typing and applications) are not read-only windows: they
read the live data correctly while a write may be in progress, and they offer
explicit user actions. The same behavior holds on Windows (AHK v2), macOS
(Hammerspoon Lua) and Linux (LuaJIT).

**Stores and journal.** Linux and macOS keep `db.sqlite` (`common/metrics/data/db/schema.sql`
and the writers: `PRAGMA journal_mode = DELETE`, `synchronous = FULL`). It is a
rollback-journal store; no driver uses a WAL, and none may switch to one without
a new decision. The "hot journal" is `db.sqlite-journal`, left by a write
interrupted before its COMMIT. Windows has no database the dashboard opens: the
single writer appends to the per-device `data.sql` ledger, and the reader replays
it into a private image (`keystats_reader_db.ahk`). Its hot journal is the
ledger's trailing open transaction or a NUL hole from an interrupted append.

**Reading rules.**

1. One writer owns each store (the keystats flush); the dashboard never writes
   to it, never deletes or rolls back a journal, never opens it with create flags.
2. Linux: `sqlite3 -readonly` with `.timeout`; macOS: `OPEN_READONLY` with
   `PRAGMA busy_timeout`. The wait is `keystats.sqlite_read_busy_timeout_ms`
   (500, below the 1000 ms deadline of one SQLite child) and covers only the
   writer's COMMIT lock. Without it a read during a flush was refused at once.
3. A hot journal is never waited for: a read-only connection cannot recover it
   (SQLite answers "attempt to write a readonly database"); the next writer open
   recovers it. The read is refused, the refusal is logged with its cause, and the
   dashboard keeps its last good projection. A failed pass never publishes a
   partial one.
4. Windows: a ledger ending inside an open transaction or a NUL hole keeps the
   last-good projection and logs the error; the reader's image is private.

**User actions.** Export (a copy of the stored data) and purge (delete the
stored data) go through the single owning writer, never through a second process
opening the store, and each asks for confirmation naming what is deleted. They
are decided but not built: they follow once the writer-side protocol (flush
settled, then act, then receipt) is written for each driver (see TODO). The
session reset that stood beside them was removed on 2026-12-20 (« No collection
pause or session reset in the Metrics menu »).

Pinned by `test_keystats_sqlite_read_concurrency.lua` (Linux, real `sqlite3`: held
lock, hot journal) and `test_sqlite_reader_busy_wait.lua` (macOS).

## Metrics purge applies to every device (2026-11-06)

The dashboard's « Purger » removes the data on every device. The owning writer appends a dated tombstone row to its
append-only ledger, and each device applies it while replaying, so a sibling device never re-imports purged rows.

## One layout editor for every layer (2026-11-06)

The layout generator's editor unifies the navigation layer editor (`common/ui/layer_editor`), the layout composer
(`common/ui/layout_composer`) and the layout manager window into one shared model and page. No second layout
editor is written; the navigation layer becomes one layer of the Ergopti TOML source.

## A dead, unpublished Ollama daemon never blocks the pause (2026-11-06)

When the owned Ollama serve process has exited and never published its port (no READY
frame), the pause treats it as stopped and proceeds, logging why through the central
logger. A process exit without the RETIRED frame still never retires a _published_
daemon: only the unpublished, physically exited case is released. The rule lives in the
shared lifecycle (`managed_ollama_daemon_receipt.release_unpublished`, called by
`managed_ollama_daemon_lifecycle` `terminate`), so every driver using it behaves the same.

Pinned by `test_managed_ollama_daemon_protocol.lua` (`daemon-dead-unpublished-release`).

## A lossy hotstring overrides rewrite is refused (2026-11-07)

The safety check that refuses to rewrite a hotstring overrides file holding
content no override owns (a root key, an unknown table or leaf, a foreign table
array) wins over every migration that would rewrite it. On Windows the boot step
`HotstringsOverridesBoot` therefore refuses to rewrite legacy absolute delays as
offsets when `_HotstringsOverrideSourceIsRepresentable` refuses the source: it
returns false, logs « Cannot rewrite overrides without losing source data » and
that the rewrite is retried at the next start, leaves every byte of the file
unchanged, and the session runs on the adopted delays. A migration never drops
user bytes to finish; the user's cleanup or edit does. Action: a test of a
migration whose source holds unrelated content expects this explicit refusal,
not a settled rewrite. Pinned by `test_common_autocorrection_migration.ahk`
(`common-autocorrection-split`, native initialization).

## The Windows keyboard DLL folders are genuinely per-driver (2026-11-07, confirmed 2026-11-08)

Proposed by the coordinator on 2026-11-07, confirmed by the maintainer on 2026-11-08.
`packages/layout/layouts/_generated/windows/native` (the keyboard DLL sources generated from the
.keylayout) and `windows/vendor/keyboard_layout` (its elevated installer) exist
on Windows only: macOS and Linux install the .keylayout and XKB files
themselves and build no DLL. `test-driver-tree-parity.cjs` records them by
raising `BASELINE_UNION` 63 → 65 with a dated note. Action: no counterpart
folder is created on macOS or Linux, and these files are not moved into another
folder to dodge the count.

## The Windows layout installer ships outside the exe (2026-11-07, confirmed 2026-11-08)

Proposed by the coordinator on 2026-11-07, confirmed by the maintainer on 2026-11-08.
The elevated keyboard layout installer and its P/Invoke
(`windows/vendor/keyboard_layout/*.ps1`) and the keyboard DLL builds never ship
in `ErgoptiPlus.exe`: the exclude group `system-layout-installer` of
`tools/build/windows/windows_bundle_manifest.json` keeps them out, and no antivirus
ceiling of `tools/ci/security/windows-exe-av-surface.json` is raised for them. They ship
only as `Ergopti_windows_layout.zip` (`release_asset` of
`packages/layout/layouts/src/common/data/windows_system_layout.json`), an asset of every release
(`ci-release.yml` preflight and notes, pinned by
`test-release-notes-assets-are-uploaded.cjs`). Layout > « Download the Ergopti
system layout installer » (`layout_system_install`, the layout manager's
« Install for all users » since 2026-12-20) says whether the layout is
installed and opens that asset of the running release; the driver never starts
an elevated process for it. Action: install or update the layout through the
release asset; do not move the scripts back into the bundle or raise a ceiling
to do so.

## Dev prereleases are named after the next patch (2026-11-08)

A dev prerelease is `vX.Y.Z-dev.N`: `X.Y.Z` is the patch after the last stable
tag, whatever the subjects since it, and `N` counts the prereleases of its own
core: a stable release restarts it at 1 (maintainer, 2026-11-23; the 1.0.10
tags keep the counter that began under the bridge). The patch, not the bump `main`
would compute, because semver must order every dev tag after the previous one:
a predicted major or minor core could not come back down when `main` releases a
lower version (`Release-As`), and the updaters would keep offering the older
build. The `v0.0.0-dev.N` tags before 2026-11-08 are the same series; the dev
channel of `packages/services/updater/catalog/common/channels.json` matches any core since
`v0.0.0-dev.169`, the bridge release that installed builds, which only know the
old rule, still pick up; `ci.yml` keeps the `0.0.0` core for every counter up to 169 while no modern core has a tag, so a failed bridge run is
published by the next request under the same legacy name. Action: never delete `v0.0.0-dev.169`; compute the dev
tag in `ci.yml` (pinned by `test-ci-release-reruns.cjs`), and read the series
with the general `-dev.N` pattern everywhere a dev tag is listed.

## A push to dev publishes a prerelease only on request (2026-11-08)

Every push to `dev` runs every lane, but `ci.yml` publishes a dev prerelease
only when a commit since the last dev tag carries a line of its own
`Dev-Prerelease: yes` (`git commit --allow-empty -m 'chore(release): request a
dev prerelease' --trailer 'Dev-Prerelease: yes'`); the maintainer did not want
one release per commit. The publication path stays push-only (the persisted
plan, the qualification policies and the changelog all bind to `push`), so the
request is a trailer, not a `workflow_dispatch` input. Any other value fails
the plan, except a version (next decision); `main` ignores the line. The request carries until a dev tag exists,
so a red or canceled requested run is published by the next push. Action: ask
for a prerelease before the complete field report, which installs one
(`collect-macos-field-report.sh --installed`); keep the opt-in pinned by
`test-ci-release-reruns.cjs`.

## A dev prerelease can name a higher version (2026-12-24)

The maintainer wanted a prerelease called 2.0.0, which the "next patch" rule
could never number. `Dev-Prerelease: 2.0.0` requests one: the tag is
`v2.0.0-dev.1`, and later `yes` requests stay on the highest core the series
reached (`v2.0.0-dev.2`) until a stable release reaches it (after `v2.0.0`:
`v2.0.1-dev.1`). The version is `MAJOR.MINOR.PATCH`, strictly greater than the
last stable tag and never lower than the newest dev core; anything else fails
the plan until a newer commit names a valid one. `Release-As` stays `main`'s
only. Consequence: people on the dev channel then run `2.0.0-dev.N`, so a
stable 1.2.x hotfix published later is older to all three updaters and never
reaches them (the `major_dev_*` vectors of `channel_vectors.json`). Action: name
a version only when `main` will release at least it, and publish a dev
prerelease beside any hotfix of the former series.

## The field report tests the branch; --installed adds Karabiner (2026-11-08)

By default `collect-macos-field-report.sh` runs on the developer app of the
clone, so any tester checks the branch with no release and no certificate. The
owned Karabiner runtime installs only under the stable CI certificate (its root
daemon serves raw keystrokes only to that signed app), so the steps
`field_run.json` marks `signed_app` are left out of that run. `--installed`
runs every step, those included, on the newest signed dev prerelease. Action:
keep the root daemon's signature check; mark any new step that needs the owned
runtime installed `signed_app`, never weaken the check for test runs.

## A second launch restarts the running app on every OS (2026-11-11)

Opening ErgoptiPlus while it runs restarts it, as Windows' `#SingleInstance
Force` does (MLC-003). macOS: the second launcher asks the running one to quit,
which defers that quit until its runtime ran the menu Quit's controlled exit
(MLC-002), waits for the sole-launcher lock within `[ui]
user_quit_deadline_ms` plus `quit_handshake_margin_ms`, then takes it and boots
(`main.swift` `acquireSoleLauncherOwnership`). Linux: `install/launch.sh` sends
SIGTERM, the daemon's controlled exit, to the instance lock's holders and waits
for the lock within the same bound (`_generated/launch_timings.sh`); under
systemd a relaunch from the application menu restarts the unit. Only the login
autostart (`--session-start`) leaves a running instance alone. A renamed or
relocated copy counts as a second launch on every OS (maintainer, 2026-12-22):
macOS finds the running copy by its bundle identifier, Linux by the lock's
holders, Windows by its session file (project-ahk-a-renamed-copy-asks-the-mutex-owner).
App Cloner clones are separate applications: a clone of the application and the
original never close each other. They share one keyboard, so the second is refused
and says why (`second_launch.*`). A launch that does not start never ends
silently. Action: keep the restart pinned by `testASecondLauncherAsksTheRunningOneToQuitAndTakesOver` and
`test_second_launch_restarts_the_running_daemon`.

## Only the menu's Quit row may ask first, off by default (2026-12-22, agent decision)

`script.confirm_quit` (« Demander avant de quitter », Configuration menu) makes
the Quit row ask before quitting on the three drivers. Off by default, by
analogy with the 2026-12-20 decision that a row naming its action needs no second
prompt; to review by the maintainer. The script_quit shortcut and gesture, a
logoff, a shutdown, an update, a reload and a second launch never ask. Action: a
new way out of the application calls the driver's own quit, never
`quit_confirmation`; a click during the Windows start goes through
`QuitConfirmation_FromTray` like the drawn row.

## Agent decisions of 2026-11-11 to 2026-11-13 validated as they are (2026-11-13)

Structured import keeps action/state names and modifier tokens; the editor
page compiles and the host never recompiles; macOS ANSI swaps are declared per
layout; Unicode names are inlined in the app and lazy on the site; KMD-3 Linux
`awake_ms`; the MRT-004 `core.json` fence; the resting-thumb bounds (tighten
from the next Mac report); a custom logs folder named `ergopti_plus` is renamed
to `Ergopti`; a superseded site deployment stays red; macOS marks a keyless API
entry when its key is read; the navigation-owner DLL fingerprint derived by the
migration (byte identity confirmed on the PC on 2026-11-16).

## Ergopti Studio, site and corpus decisions (2026-11-14 to 2026-11-16)

- **Names.** « Ergopti » is the project, « Disposition Ergopti » the layout,
  « Ergopti+ » the software (name kept everywhere), « Ergopti Studio » the
  layout editor; its window title is exactly « Ergopti Studio », without the
  brand prefix (`apps.manifest.json` `window_title.product_names`).
- **Exports in the app.** The app windows keep a strict content policy (no
  `'unsafe-eval'`), so the hosts build XKB and KLC with the native Lua export
  step (`composer/export_step.lua`, `lua_export`): macOS and Linux in process,
  Windows through the pinned, restricted Lua 5.4 exe (`lua_host`, which also runs the word engine).
  fengari stays the site's runner.
- **One format of record.** The Ergopti TOML source is saved and compiled to
  XKB, KLC and `.keylayout`; the export section has one « Format » drop-down and
  one « Download » button; a KbdEdit `.kbe` is refused (its body is encrypted,
  and decompiling KbdEdit breaks the clean-room rule).
- **Studio page.** No hero, sidebar or footer on `/studio`; the Comparer's
  default ticks follow the keyboard; display names come from
  `layout_library.json`; one shared legend formatter (centered legends, bare
  dead-key accents); « Essayer » is one input bar; « New » offers every library
  layout; « Download the Windows installer » gives the DLLs and one generic NSIS
  stub (pinned makensis v3.10-2).
- **Benchmarks** frame the live Comparer: the Ergo-L PDF reports and the KLAnext
  screenshots are deleted, one source of truth.
- **Layout library.** Each arrangement is re-encoded as Ergopti TOML (what each
  key types), never another tool's file copied verbatim, with its author and
  source credited. Basis recorded on 2026-11-14 (not legal advice): a key
  arrangement is a functionality, and SAS Institute v World Programming (CJEU
  C-406/10, 2012) holds functionality and data formats outside copyright.
- **Corpora.** Only texts with a clearly compatible, recorded license ship, each
  in `packages/analysis/corpus/catalog/common/register.json` with source, license and attribution shown in
  the UI. Deleted by decision: romans.txt, Python for Everybody, Projet GLM,
  Auxlang_X, the unverified KLAnext-style texts, the Johnix mail and « prog »
  files, `packages/analysis/corpus/frequences_lettres/`. Leipzig ships under CC BY 4.0.
- **Analysis model.** Digit6 is typed by the right index, the space bar by the
  left thumb; default weights as justified in the analyzer study; ideal finger
  load 6.5 / 11.5 / 15.5 / 16.5 % per hand with index ≥ middle ≥ ring ≥ pinky
  enforced on edited loads; every sourced value has an « i » popover; every
  other analyzer shows its official score and the score under the user's
  fingering.
- **Comparer ranking and texts (2026-11-17).** A layout that cannot type the
  space, a letter a–z or a letter A–Z (each case on its own) is incomplete:
  flagged with what it lacks and ranked after every complete layout (engine
  `rankOrder`, model `required_characters`); accents, digits and symbols only
  take the `unsupported` penalty, so English layouts rank normally on French.
  « Text typed » chooses the keys typed, the final text (after hotstrings and
  AI), or the final text with « + » layouts on the keys typed, ranked as
  « <name>+ »; only « My typing » (keystats payload schema 2, `final`) has two
  texts, a built-in corpus has one (packages/analysis/analyzer/docs/layout-analysis.md).
- **Personal info.** `pattern_max_length` is retired on the three OS
  (2026-11-16): Windows registers the single-letter combos only and resolves
  longer ones at fire time, as macOS and Linux do; a config that still holds the
  key reports it once as unused.

## Tooltip safety hide and typing-speed bursts (2026-11-16, TWD-1, TWD-2)

TWD-1: a hotstring preview with no delay hides after the shared `[timing]
safety_timeout_sec` on the three OS, a no-delay row of a macOS timed stack too
(`test-tooltip-style-single-source.cjs` requires the three readers). TWD-2: the
typing-speed widget shows only while text is typed and hides as soon as the
burst ends (a shortcut, a function, navigation or media key, a shortcut
modifier tapped alone, a focus change, the idle delay, or any pointer input the
driver did not post itself); Shift, AltGr and Shift+AltGr (macOS: both Option
keys) are level modifiers and never end it. One rule: `[typing_burst]` of
`common/metrics/data/wpm_widget/constants.toml`, keys named by
`KeyboardEvent.code` through `physical_keys.json`.

## A glyph per hotstring category in the previews (2026-11-19)

The preview tints sit at one lightness, so a color-blind reader cannot tell
the categories apart by tint. The maintainer chose a small glyph per category,
not a text label: ✓ autocorrection, ✦ magic key and text expansion, ✎ the
user's own hotstrings, • any other category. Each category declares `glyph`
and `glyph_name_key` in its `[_meta]`; `defaults.toml [glyphs]` holds the
personal and shared defaults, resolved by
`packages/features/hotstrings/src/common/category_glyph.lua` (AHK port `category_glyph.ahk`,
both pinned by `category_glyph.cases.json`) on the tint's rungs. The same
day the maintainer asked for the glyph on the left and visibly apart from the
output (« les glyphes doivent être plutôt à gauche [...] avec une bordure »):
it is the row's first cell, in a 1 px framed badge before the output, the
trigger label alone at the right (`badge_geometry`, `[layout] glyph_badge_*`,
`[colors] glyph_badge_white` at 4.5:1 on every tint, dimmed with its row). The
screen-reader notice names the category first; `hotstrings.preview_category_glyphs`
(default on, three OS) hides the badge and its gap.

Decided by the agent on 2026-11-20, to review by the maintainer: the framed
badge became a filled chip on the three OS. The frame cost Windows two child
controls per row (the frame and the glyph inside it), and each control costs
about 1 to 1.5 ms of build time. The chip is one Text control filled in the
glyph gray with the glyph in the row's own tint, still the row's first cell,
still in one column, still nothing with the switch off. It is square: rounding
it needed a window region per control, measured at about as much again.
Build time of one preview row on Windows, glyph on minus switch off, three
back-to-back rounds of 300 builds: framed badge about 2.9 ms (2.4 to 3.2),
chip about 1.7 ms (1.1 to 2.2); the switch-off row itself is unchanged
(5 to 9 ms with the machine's load). The remaining cost is the one control.
A new glyph must come from a block that
Segoe UI Symbol, the macOS system fonts and DejaVu Sans all draw (Dingbats,
Geometric Shapes, General Punctuation).

## Wikisource, Norvig, Tatoeba and chat corpora (2026-11-21)

- **Wikisource: yes, as CC BY-SA 4.0.** French Wikisource texts ship under
  Wikisource's page license, the stricter reading of a public-domain
  transcription, crediting the author and « Wikisource contributors », the
  register note naming the pages and revisions read. Only works the
  Project Gutenberg corpora lack, in the public domain in the US (published
  before 1931) and the EU (author dead more than 70 years). They go through
  `tools/build/imports/import-corpus-texts.cjs` (`wikisource_texts`), which pins the
  extracted text, not the parser's HTML (it carries render ids).
- **Norvig's counts and Tatoeba's full exports: both imported** as count
  tables through `tools/build/imports/import-count-tables.cjs`. Norvig's
  `count_1w.txt` ships although norvig.com states no license for its data
  (derived from Google's Web 1T, LDC2006T13): the register says so and credits
  Norvig and Brants and Franz. Tatoeba's exports (CC BY 2.0 FR) credit
  « Tatoeba contributors » together, with a link to the export that names each
  sentence's author; Tatoeba rewrites them weekly, so their archives are kept
  to rebuild a table. Do not reopen either license question.
- **Chat corpus: free license, no personal data.** Never Enron or any corpus
  holding personal data. Taskmaster-1's written self-dialogs (CC BY 4.0,
  role-play by crowd workers, no worker ids) ship as an English count table;
  a French chat corpus is still open in TODO.md.

## The field report saves locally; only --push publishes it (2026-11-24)

The three collectors (`tools/dev/field-report/collect-macos-field-report.sh`,
`collect-linux-field-report.sh`, `collect-windows-field-report.ps1`) save the
redacted report folder and touch nothing in git by default: no stash, no field
branch, no update from the base, no commit, no push. Only the maintainer can
push, so only `--push` (`-Push` on Windows) runs the field-branch flow. Action:
write `--push` in every command the maintainer is told to run; a person without
push rights attaches the saved folder to an issue. Pinned by the three
field-report contract tests.

## « Detailed log » replaces the log-level selector (2026-11-24)

The Debug menu of the three OS shows one switch, « Journal détaillé »
(`menu.debug.detailed_log`), at the top of the Logs section beside « Afficher
une fenêtre à chaque erreur », then a separator and the rows that open a log.
Unchecked is INFO (the default), ticked is DEBUG. The stored key stays
`script.log_level` with its eight declared values and no migration: a
hand-edited TRACE or DONE reads checked, WARNING or ERROR unchecked, and a click
then writes DEBUG or INFO. The rule lives in
`common/core/logger/engine/level_setting.lua` and the Windows logger, held
by the `detailed_log` logger parity vectors. Do not bring back a level picker
in the menu; `config.toml` remains the place for any other level. Asked the
same day: the readable bug report closes its warnings group with « Detailed
log: off — turn on Debug › Detailed log and reproduce for more detail » while
the switch is off, from the snapshot's `developer.detailed_log` that each
driver fills from the same rule.

## Agent decisions reviewed on 2026-11-24

The maintainer answered the open agent decisions on 2026-11-24.

Kept as the agents decided:

- Linux packages name the maintainer's GitHub commit address (`maintainer_email`
  in `common/core/text/data/app_metadata.json`) and send users to the issue
  tracker; no personal address is published. The macOS category stays
  `public.app-category.utilities`.
- The feature form keeps ErgoptiPlus version, Driver and Operating system,
  prefilled and optional.
- `row_jump` weighs 2.5, half the SFB weight (`sfb` 5).
- Tab, Caps Lock, Enter and the right Control are offered to the optimizer only
  when its start layout already types there.
- The Linux install ancestry walk is reused for
  `[llm] install_ancestry_reuse_ms` = 1 ms.

Changed by the maintainer (each a `[CODE]` item in TODO.md until done):

- The SendEvent/SendInput comparison and the keyboard hook order recording run
  inside « Lancer le field report », after a notice asking not to type.
- The ErgoDox's left 2-unit outer thumb key types the letter of the layouts
  that put one there (Einbinder Orthogonal, Yp Hina Fu); the maintainer reads
  it as the key that is Alt on Windows and the left Command on macOS.
- The Disposition Ergopti pages get a layout select beside the version select,
  Ergopti first.
- The AAA audit adds HTML_CodeSniffer (pinned npm package) beside axe-core.
- CoMeRe's per-corpus licenses are checked for a free, pseudonymized French
  chat corpus; Tatoeba stays the French conversational register meanwhile.
- The identity gate's false positive on PDF trailers is fixed.

Deferred: 100 % line coverage and 100 % killed mutants as red CI gates are a
far-future backlog (TODO.md, last section); the per-file coverage ratchets
kept on 2026-11-24 only stop a file from dropping.

## Maintainer answers of 2026-11-25

The maintainer answered the agent decisions pending on 2026-11-25.

- **Linux hotstrings without an accessibility field verdict:** keep the « window » mode described in
  `packages/services/metrics/src/linux/engine/focus_guard.lua` (INVARIANTS 6), including switching `org.a11y.Status IsEnabled` on and
  the tray row for a lasting reason (without the red dot since 2026-12-14,
  see « Degraded but working hotstrings draw no status dot »).
- **macOS unreadable AX focus, as Linux.** Asked whether macOS should get the
  Linux window mode when `AXFocusedUIElement` cannot be read, the maintainer
  answered « Oui, comme Linux ». The probe
  (`hotstrings/engine/expander/utils.lua`) then keeps the window classified
  and concludes the mode `window` (reason `focus_unreadable`), unless the
  application is a password manager (`packages/features/apps/catalog/common/secure_apps.json`), the
  title marks a private window (`metrics/engine/view/private_window.lua`), an
  ignored-window rule matches, or a password field was the last field read
  (`password_field_latched`). `is_secure_field` still answers nil there, so
  only plain hotstrings pass, through `window_mode_admits`; metrics, the AI
  (keys, context, preview, dispatch through
  `ai/engine/prediction/app_filter.lua`) and the receipt-bound actions keep
  needing a field verdict. A window mode held for
  `privacy.text_automation_notice_after_ms` shows a grayed reason row
  (`hotstrings_menu` list `hotstrings_focus_unchecked`), never a
  notification. Its red dot on the Hotstrings title is superseded by
  « Degraded but working hotstrings draw no status dot » (2026-12-14). Do not withhold every
  hotstring again on an unread focus, and do not open the AI there.
- **Repeat and magic keys in the Studio's analysis: build it as designed, the
  analysis first** (choice 1 of the pending item). A layout's own repeat,
  skip-repeat and magic keys (output-context rules of at most two characters,
  `packages/layout/format/docs/magic-and-repeat-keys.md`) are analyzed as context-dependent
  ways of typing, then emulated by the three drivers from one shared data
  source; they stay apart from Ergopti+'s ★, a hotstring trigger. Action:
  `contextOutput` and `common/tests/corpus/layouts/magic_vectors.json` define
  what such a key types for the analysis and every driver; a driver change
  replays those vectors, and no layout key takes ★ or ✦ as its label.
- **44 px targets (WCAG 2.5.5) everywhere.** The maintainer chose a 44 by
  44 px minimum for every control over raising each window as it is next
  reworked. Mechanism: one zero-specificity rule in
  `apps/ergoptia/src/common/ui/theme.css` (token `--theme-target-min`) for
  the app windows and the Studio frames, and the token `--target` of
  `apps/site/src/web/lib/design/base.css` for the site. A
  `min-*-size` wins over a page's own height, so a page that wants a smaller
  control must write its own minimum, which the `target-size-enhanced` rows of
  the two accessibility ratchets refuse. A native checkbox or radio button
  keeps its size and its label takes the 44 px (drawn at 44 px, the mark
  itself grows into a giant square); an inline link inside a sentence keeps
  its line height, as WCAG exempts it. The fixed window sizes of
  `apps.manifest.json` were raised where the bigger controls added a
  scrollbar (download window, changelog, hotstring editor), and the Windows
  literals that mirror them followed. `test-app-windows-accessibility-ratchet`
  and `test-site-accessibility-ratchet` refuse a stylesheet that drops the
  rule or sets the token below `MINIMUM_PX` of `tools/test/lib/target-size.cjs`.
- **Magic and repeat keys:** build them as designed in `packages/layout/format/docs/magic-and-repeat-keys.md`, the Studio analysis
  first, then the emulation by the three drivers.
- **Recent log lines in the bug report:** keep the closed policy; each new failure shape gets a recognized code,
  no raw log line in the report, the clipboard or the link.
- **Pareto tab defaults:** keep them as shipped.
- **Trace sample text:** keep the fixed sample sentence in the page's language.
- **Analyzer fidelity per corpus kind.** `fidelity` in
  `packages/analysis/analyzer/catalog/common/analyser_models.json` is one value per corpus
  a scorer reads: `text` (a text corpus, which ships its own counts through
  `textTables`) and `tables` (n-gram tables alone: word lists, count tables,
  blends, « Ma frappe »). genkey is `exact` on texts and `close` on tables;
  Oxeylyzer stays `close` on both (its trigrams still come from the chain).
  A score names the fidelity of the tables it read
  (`LAYOUT_ANALYSER_SCORES.fidelity`), and « Autres analyseurs » shows it
  under each analyzer's name; the codegen refuses a single value. A new
  scorer or rerun states both values in `packages/analysis/analyzer/docs/analyser-scores.md`.

## A Linux key never waits for the accessibility focus (2026-11-25)

Reverted on 2026-11-26 before the v1.0.10 release: a control that becomes a
password field on the same accessible object sends no focus event, so a key
reading the last receipt typed into it (secure focus e2e). Re-landed on
2026-12-21: the focus worker also subscribes to
`object:property-change:accessible-role` and treats a role change of the
focused control as a focus event (unknown at once, then a fresh receipt). The
receipt carries only the control's role, its focus and its frame's activation,
each now an event. Completed on 2026-12-24: Chromium (Brave, Discord) sends no
role event when a page turns the focused field into a password field, so the
worker, never the key path, asks the held field its role again on each caret
move it reads and at most once per receipt lease. The cost accepted is the one
key typed before the worker hears of a silent change. The original text
follows.

Maintainer decision (Arch, KDE Plasma Wayland field report: Brave and Discord
answer a fresh AT-SPI query in about 20 ms, and each key waited for one):
the focus guard's key checks read the last receipt the focus worker already
sent (`atspi_focus_watch.snapshot()`, kept current by the worker's own focus
events and heartbeats), never `barrier()`. The password-manager list, the
private-window filter (checked in RAM against the joined application and
title) and the password-field latch (a field once seen as a password stays
closed until the worker reports another field) still apply. The cost
accepted: a key typed in the instant between an application moving its own
focus and the worker's event reaching the daemon is judged on the previous
field. Only the focus refresh and an expansion's output boundary in the field
mode still wait for a fresh answer. Action: do not put a focus query back on
the key path; `test_focus_guard_input_latency.lua` refuses one. macOS
(`km_utils.is_secure_field`, a cached verdict) and Windows (UIA in a worker,
cached per focus generation) had no per-key wait.

## A layout install keeps the driver running (2026-11-25)

Maintainer decision (Arch, KDE Plasma Wayland field report: installing
Ergopti from the layout manager restarted the daemon, « Reload requested by
the paths editor », and closed the window the user was in): an install,
update or removal reloads only what it changes, so the layout manager window
stays open and shows the result. Linux
(`packages/layout/layouts/src/linux/ui/layout_manager/change.lua`, for the window and the tray's
window-less Ergopti rows): the emulation reloads when the layout is the
emulated one, a layout shipping a hotstring extension reloads the hotstring
catalogue in process (the daemon state's `reload_layout_extensions`, which
discovers the extension roots again), and the tray is rebuilt. macOS discovers
its packs once per boot: it reloads Hammerspoon only when the packs found on
disk differ from the boot's catalogue (`extension_packs.changed_since_boot`),
else applies the change in place; an Ergopti layout's pack is the shipped one,
so its install never reloads. Windows still reloads in `_LayMgrWeb_After` (AHK
hotstrings and the emulation are built at load); it is a TODO.md item.
A web view process that ends with Ergopti's own restart or shutdown logs at
INFO, not ERROR (`updater/engine/restarter.lua` `own_stop_requested`).
Action: do not restart a driver for a layout operation that a reload in place
can carry.

## One daily log; « Export the logs (zip) » for testers (2026-11-25)

Maintainer decision (QCM, « too many log files; testers must send dozens »):
the daily `ErgoptiPlus_YYYY-MM-DD.log` is the only log. The topical
sub-files (`ErgoptiPlus_<topic>.log`, routed by the former
`common/core/logger/data/sub_files.toml`) are gone on the three drivers and
the macOS native worker: every line they held was a copy of a daily-log line.
Each retention sweep deletes the exact old names of `[logs.files]
retired_topical_logs` in `app_dirs.toml` (a regular file directly in the logs
folder, never a link, a folder or another name), so an upgraded install loses
them at its first start. `ErgoptiPlus_errors_YYYY-MM-DD.log` stays: the
health check's recent issues, the error dialog and « Open today's errors
file » read it. `karabiner_kc.log` (macOS metrics folder) is the Karabiner
key-count ledger, not a log, and stays.

Debug › « Exporter les logs (zip) » (`export_logs`, the three OS) writes one
`Ergopti-logs_<date>_<time>.zip` to the Downloads folder (the Desktop without
one), reveals it in the file manager, copies its path to the clipboard and
says so in a translated notification; a failure says so too. It holds the
daily logs and errors mirrors of the last `[archive] days` (3) days, the
pre-logger files (`bootstrap.log`; on macOS `launcher.log`, the fatal report,
the reload breadcrumb and the boot journal) and `crash_reports/*.json`, each
copied through the `[scrub]` rules of `common/core/logger/data/log_export.toml`,
the runtime port of `tools/dev/field-report/field-log-scrub.py`.
Action: ask testers for that one zip (TODO-tests-\*.md); do not bring back a
topical file or a second scrub rule set — add a rule and its vector in
`log_export.toml` and `common/tests/corpus/logger/log_export_vectors.json`,
which `test-log-export-contract.cjs` also runs through the Python scrubber.

## HTML_CodeSniffer counts hidden screens and SVG labels (2026-12-01)

The maintainer chose to count what the HTML_CodeSniffer ratchet had left out
(TODO « What HTML_CodeSniffer's ratchet counts », option 2). An error on an
element the page does not render (inside a `hidden` screen, a closed dialog or
a folded panel) now counts under its code suffixed `.Unrendered`, until
another state of the same window and color scheme renders the element
(`settleUnrendered` in `tools/test/lib/htmlcs.cjs`): the state that shows it
judges it. A hidden screen therefore needs a fixture state that shows it
(`tools/test/browser/app-windows-fixtures/`, the hotstring editor's
« duplicate trigger » shows the confirmation's warning heading); a screen
no state renders fails the ratchet. SVG text is no longer judged by the tool
(it compared the CSS color with the parents' backgrounds, never the sibling
shapes the glyphs are painted over): every rendered SVG label is measured on
the pixels (`scanSvgText`: the page shot with and without its labels, 7:1, or
4.5:1 for large text, against every pixel the glyphs cover) and counts under
`.SvgPixels`. A label in an `inert` subtree (the page behind a modal dialog)
is an inactive component and is not measured. Action: a new heat map, chart
or key board labels its text with a color that reads at 7:1 on what it is
drawn over (the typing heat maps pick a black or white ink per key,
`readable_key_paint`); do not bring the tool's own verdict on SVG text back.

## Maintainer answers of 2026-12-01

Answers to the decisions the agents had taken and left « to review »; each stands as applied.

- **Hotstring triggers in the analysis** model the cascade and the priority tiers (kept behind a measured cost);
  « one keystroke is one character » stays.
- **macOS auto-click and screen-text ports** are a pure port under `platform/system/` plus an `hs.*` adapter.
- **Auto-click scales** cover every ratio between the display scales 100, 125, 150, 175, 200, 250 and 300 %: a library
  image records the display scale it was captured at (`capture_scale`) and is matched at the exact ratio with the
  screen it runs on; an image without it keeps the fixed list. Windows defaults to 125 %, which is why.
- **HTML_CodeSniffer** counts hidden screens and SVG labels (see its own section).
- **A layout's magic tables** are independent of keys, and a magic rule may type a text; a repeat or magic key may
  carry its own character; a typed text is bounded by `types_max` (256), one registry value.
- **Windows reinstalls the keyboard hooks** while idle, as a guard against Windows removing a slow hook in silence.
- **The Linux AppImage replaces its own file** from the release asset (verified digest and signature, `<file>.old`
  kept, rollback if the new file does not report).
- **macOS configuration folder** is `~/.config/ergopti` by default, moved once from the old default only when the user
  kept the default path; a custom `ConfigDirPath` is never touched.
- **The « Raccourcis physiques » editor is removed**; shortcuts with a letter follow the layout.
- Kept as they were: keycraft's non-ASCII keys typed, every distinct Ergo-L family version, the developer reload with
  no hold, the bug-link budget (4,000 / 5,000 bytes), the Studio's tabs, AltGr's ErgoDox key read as a mod-tap, the
  details of « Exporter les logs (zip) », one behavior test per invariant, the tray help reworded in the labels.
- **The PDF text reader is a mutation target at 100 %**: the module reads a PDF in one named stage per rule
  (lexer, value parser, CMap, glyph widths, resources, pen, text formatting), each published on the returned
  object, so the harness reaches every mutant; that shape keeps the target in `npm run test:mutation`.
- **The corpus file reader is a mutation target at 100 %**: the harness drives it from a page fixture (document,
  storages, events, appended scripts, a DOMParser stub and a real ZIP built with zlib), so each refusal keeps its
  own code and the picker's groups are read value by value. Reading an office entry slices its **compressed** size
  and walks the central directory through its own view: no `.docx` or `.odt` loaded before, and a lying archive
  cannot walk the rest of the file. The central directory keeps the compressed size at **+20** and the uncompressed
  one at **+24**, as Word, LibreOffice and every spec-following writer do: the harness fixture had the two fields
  swapped, so it agreed with a reader that sliced +24 and only a gate reading a written file could tell —
  `npm run test:corpus-office-files` builds a real `.docx` and `.odt` on disk, asserts the two sizes differ, and
  reads them end to end.

## 2026-12-06 — The optimizer search is measured before it is a Stryker target

`packages/analysis/optimizer/src/common/optimizer_core.js` is 1 573 lines and 1 564 mutants, and its search state is a random
walk: `--mutate` scored **80.43 %**, then **85.29 %**, **85.87 %**, **86.96 %**, **87.21 %** and **90.41 %** as six
waves of tests went in (the problem, the constraints, the change cost, the five methods, one pinned iteration trace
per method, every exported constant, the kind matrix, every option refusal, and one crowded problem whose problem
and five results are pinned whole). The last wave alone took 50 mutants. That is real coverage but not 100, and a
target under the global threshold would turn `npm run test:mutation` red for everyone. The tests therefore live in
their own gate, `npm run test:layout-optimizer-search` (81 checks, ~0,5 s on a stub engine), and the module stays
**out** of `stryker.config.mjs` and of `TARGETS` in the harness until the 150 remaining survivors are gone: they sit
in the search internals (tabu tenure, genetic crossover under a change limit, hill-climbing scans, the cache limit,
`progress()`), which need per-branch fixtures rather than a new problem, plus a few guards that are equivalent as
written (`typeof s === 'string' &&` in `isLetter`, `if (from !== targetSlot.index)`) and must be refactored away
rather than tested. Never delete the suite to make the count look better: kill the mutants or refactor.

The wave after that refactored the module instead of testing around it: `isLetter`/`isDigit` and the punctuation test
drop their redundant `typeof` guards, `qwertyCodes` maps every base cell, `module.exports` keeps only its `typeof`
guard, `arrange` writes each dead place's own state, `slotsOf` copies the permutation instead of a sized array, the
cache bound became a `cacheLimit` setting, the dead-state tie sort uses `localeCompare`, and the tabu candidate list
and the hill-climb scan are built in `begin()` instead of lazily. With the gate as Stryker's command runner the file
instrumented to **1 518 mutants** and 89 survived (**94.1 %**): the five strategies, the change penalty and the cache
are now pinned walk by walk (every arrangement a search scores, hashed, not only the one it lands on). The 89 left
are the `problem()`/`allowed()` cell guards, the change cost's way tables, the tabu tenure clamps and the boundary
comparisons whose equality the generators never reach (the genetic chances, `IMPROVEMENT_EPSILON`, the clock's exact
budget). Those need one more fixture wave each; wiring still waits for 100. Measure a range with
`npx stryker run <config> --timeoutMS 8000 --mutate <file:from-to>`, since the long loops time out at the default 30 s.

## The hotstring taxonomy of 2026-12-04

The bundled hotstrings are split by meaning, each section one menu checkbox on
the three drivers (`[hotstrings.<group>.<id>] enabled`). Since 2026-12-08 the
retired keys (`names`, `abbreviations`, `technical_terms`, `accents`,
`errors`, `minus`, `typographic_apostrophe`, `text_expansion`,
`text_expansion_auto`) fan out to every section their entries moved into
through config step `v26_to_v27` of the shared `migrations.toml`, on all three
drivers; a choice already stored for a successor wins, and the retired key is
then deleted. Neutral autocorrection: `brands_consumer`,
`brands_dev`, `acronyms_tech`, `acronyms_general` on; `brands_risky`, `media`,
`data_science`, `typesetting` off. Neutral ★: `text_expansion_brands` on (the
brand's own casing), `text_expansion_git` off. French autocorrection:
`circumflex`, `diaeresis`, `ligature_oe`, `proper_names`, `acronyms`,
`elision`, `typos`, `symbol_spacing`, `inversion_hyphen`, `imperative_hyphen`
on; `circumflex_ambiguous`, `foreign_words` off. French ★:
`abbreviations_everyday`, `abbreviations_work`, `ordinals`,
`text_expansion_emojis` on; `abbreviations_tech`, `places` off. The `english`
pack recommends `misspellings` only; `contractions` and `abbreviations` are off. A section's on/off is its
manifest row's `recommended`; the Lua drivers spell the section
`hotstrings.modules.<group>.<section>` and read that row through the dynamic
default's `recommended_from` (shared `publication/defaults.lua`, Windows
`ManifestDynamicRecommendation`). Every section ships disabled by default.
Action: a new section is data (its TOML section, manifest row, label in 21
locales); the Windows driver registers what the file's `sections_order`
declares (`HotstringsRegisterDeclaredSections`).

Rules of thumb kept from the review: a word that is also a French or common
English word fires on its end character as a whole word, never as an
auto-expanding prefix (« haïr » vs « hair », « theatre », « cocaine »); « y a »
is never rewritten; an imperative with its pronoun is one written-out trigger
(« posetoi »), never a generic « -moi » suffix (« émoi »); « Loïs » ships no
rule (« Lois », laws, opens sentences); « RAG » is ★ only. Proper names are
case-conformed and non-final, so « Dubai » that opens a sentence gives
« Dubaï » and the cascade may continue from it, except a name some other rule
could fire on. `catalogue_regression.cases.json` pins the corrected misfires.

## Typed with the Ergopti+ shortcuts: settled scope (2026-12-09)

The Studio's « Typed with the Ergopti+ shortcuts » (Comparer, editor's analysis panel, Optimizer; one module,
`shortcut_typing/shortcut_option.js`) keeps these limits; do not reopen them without new evidence.

- **The choice counts one keystroke as one character** (maintainer, 2026-12-01). One stream serves every layout: a
  choice per layout would run the 1.5 to 2 s transform once per compared layout and rank layouts on different keys.
  What a layout saves is measured on it: its own presses (`coverage.presses`, modifiers and dead keys included) of
  the text typed as written, less those of the keys typed, less one Backspace per undo (`layoutSaving`). A layout
  that cannot type its magic key character gets no saving, only `trigger_not_typeable`.
- **The dynamic hotstrings are not modeled**: dates, personal information and its prefixes, and programmable rules
  compute their output when they fire, so no catalogue holds a text to find in a corpus.
- **The expansion delays are not modeled**: a corpus has no key timings. Planned triggers are typed at once, and a
  hotstring the text typed as written fires is undone with Backspace (the worst case).
- **The Optimizer types the magic key with the start layout's character for the whole run**: its search reads fixed
  tables, and the page says which character.

## System folders are named « Ergopti » (2026-12-14)

The maintainer decided that every folder Ergopti creates is named « Ergopti ». On macOS the owned runtime moves from
`/Library/Application Support/ErgoptiPlus/{Runtime,RemapRuntime,…}` to one `/Library/Application Support/Ergopti/Runtime`
folder, installed by the runtime upgrade (administrator prompt), which also removes the old `ErgoptiPlus` folder and
its abandoned `.runtime-installer-<UUID>` stages. Every path constant and the installed-source identity proof name
the new location from one source. Action: the path is compiled into the runtime products, so the move ships with the
next runtime build and pin (TODO.md « Remaining code work », macOS); do not rename only the Lua side.

## The WPM readout stays real time, never on the input path (2026-12-14)

The maintainer keeps the notification-area / menubar WPM readout and its `metrics.wpm_menubar_visible` setting, updated
in real time. What must change is where its update runs: on Windows the icon and tooltip go through
Shell_NotifyIcon, a synchronous round trip to Explorer, from the script thread (one tick took 1277 ms in the
maintainer's log and was named by a keyboard hook stall). Action: publish the icon from a separate thread or a
non-blocking mechanism, coalesced to the latest value (no queue growth), with under about 250 ms of visible latency;
prove that a deliberately slow Explorer reply no longer shows up as a `keyboard_hook_stall`. Do not remove the
readout or retire its setting to fix latency.

## Accented-key shortcuts follow the layout until a letter is picked (2026-12-14)

Decided by the maintainer on 2026-12-14. The emulated Ergopti layout defines the
letter every modifier combination of its accented keys sends, except the four
typing layers (base, Shift, AltGr, Shift+AltGr): è → Z, ê → X, é → C, à → V
and ★ → S (the 2026-11-21 ★ decision kept). Ctrl, Alt, Win, Ctrl+Shift,
Ctrl+Win, left Ctrl+left Alt and every other non-typing set send the same
modifiers with that letter. The one source is
`packages/layout/layouts/src/common/data/ergopti_shortcut_letters.json`, read by the Windows and
Linux emulations; the four accented letters equal the Command level of the
Ergopti `.keylayout` files macOS types natively
(`tools/test/test-ergopti-shortcut-letters.cjs`), and ★ is the deviation: the
Ergopti+ `.keylayout` keeps j there, so macOS sends Cmd+J until its bundle
changes.

`[shortcuts.<id>] letter` has no default: unset (empty) means the layout
decides, its own letter under the emulation and nothing on an OS layout (the
chord keeps the accented key). A picked letter overrides the layout on every
layout, emulated or not. The separate `enabled` switch is gone; « Restaurer les
valeurs conseillées » unsets the letters. Config v28 migrates the old shape with
the `delete_when` op: `enabled = true` keeps its letter as the override,
`enabled = false` drops the letter the template wrote. A picked letter is a
shortcut: the Shortcuts master off unsets it at run time (Windows master gates,
Linux emulation and OS-layout path), the layout's own letters staying.

On Windows the emulation's AltGr is the real AltGr key (`SC138 & <key>`, never
LCtrl+RAlt), so the left Ctrl+Alt pair stays an ordinary modifier set and
reaches applications as Ctrl+Alt+letter. macOS keeps the shortcuts its
`.keylayout` Command level defines and offers no picker
(`platform_reason.accented_shortcuts_need_a_layout_file_on_macos`).

Action: the Windows OS-layout chords come from `AccentedShortcutChordPrefixes()`
(all modifier subsets minus the typing layers, Ctrl+Alt as the left pair
`<^<!` so AltGr dead keys keep working); never list them by hand. The menu's
first row is « Par défaut (disposition) », with the emulated letter when there
is one.

## The owned runtime is named after the application (2026-12-16)

This supersedes « System folders are named Ergopti » (2026-12-14) for the owned runtime. The maintainer decided that the macOS owned Karabiner runtime belongs to the application, not to the brand: its
root-owned system folder is `/Library/Application Support/Ergoptia/` (manifest/products.json `app.file_stem`, derived by
`tools/codegen/app/codegen-app-dirs.cjs`, no literal in `app_dirs.toml`), its release is `remap-runtime-v16.3.0-ergoptia.N`
(`tools/build/remap-runtime/artifact/remap_runtime_publish.py` reads the slug from the products manifest) and its identifiers sit in the
application's namespace: `fr.ergopti.ergoptia.remap.{core,console,cli}`, `fr.ergopti.ergoptia.runtime.{core,vhid}` and
`fr.ergopti.ergoptia.remap-guardian`. The reverse-DNS root stays `fr.ergopti` (the owned domain ergopti.fr) and the
layout-owned ids (`fr.ergopti.Focus*`, `fr.ergopti.InputSource*`) do not move; the per-user configuration home is the
application's folder too (`~/Library/Application Support/Ergoptia/karabiner`). Action: the first install's administrator
shell retires every former runtime (the 1.1.x `com.ergoptiplus` jobs and `ErgoptiPlus` folder, the dev
`fr.ergopti.runtime.*` jobs and `Ergopti` folder) so the user meets one administrator prompt and one grant session with
the application rename; never spell the runtime's folder or version suffix by hand.

## The remapping engine is installed only on the user's click (2026-12-19)

The maintainer decided that no launch offers the macOS owned remapping engine (Karabiner runtime) by itself: an
employee without administrator rights met its administrator prompt at the first start, and a person who does not want
it was asked again at every start. The Tap-Holds menu stays grayed with its « Installer » row
(`tap_hold_owned_install_rows`) until the runtime works, and that row is the only door to the install; it also
explains an earlier attempt from the install journal, with « Retry » and the log path. A runtime that was never
installed (`runtime_not_installed`, `virtual_hid_absent`) raises no launch notice either; a broken installed one still
raises the one block notice. Action: never schedule the install dialog from `runtime_owner_ports.automatic_observer`
or any other start path. Windows and Linux install no privileged remap service, so they have no counterpart.

Revised on 2026-12-24 for 2.0, whose users must install a new component whatever its engine is called: a component an
EARLIER version installed and this one refuses (a former folder, or a failed identity proof) is told at the first
start, in one message that also announces the Accessibility request, with one button for the update
(`keyboard/engine/runtime/component_update.lua`). « Later » is remembered for the pinned version; a canceled prompt
or a failed install is offered again by the next start. A Mac that never had the component still meets no offer at
launch.

## macOS script chords read the right Option key the system receives (2026-12-19)

The maintainer decided that the macOS script-management chords (Suspend, Reload, Quit, the Delete slot) are the right
Option key then the slot's key, as AltGr on Windows and Linux. Without Karabiner's rules the chord used to be the
physical right Command key, so the tray read « Cmd droit + Entrée ». The eventtap now reads the event's output
modifier, never the physical key: the advised Karabiner remap sends right Option from the physical right Command key,
and its sentinels run the chord then. The chord is a sequence (right Option pressed, then the slot's key, nothing
between), so a symbol typed with right Option then Return stays text. Action: never name or accept right Command for a
script chord; `script_control.chord_holder` is always `right_option`.

## Layouts are installed from the layout manager window, not the tray (2026-12-20)

The maintainer decided that the tray's per-platform install rows go: the macOS `.bundle` rows (`layout_bundle`), the
Linux Ergopti rows (`layout_user_install`) and the Windows system layout download (`layout_system_install`). The
layout manager window offers, per layout, install for this user, install for all users, uninstall and add to the
system's input sources; each host declares in `capabilities` (`common/layouts/engine/manager_bridge.lua`) which
layouts it can act on, and the page grays the rest with a `layout_manager.reason_*` key. Install for all users, per OS
(maintainer, 2026-12-20 ~10:15 Paris): macOS installs per user only (`~/Library/Keyboard Layouts`) and grays the
system row with its reason; Linux runs the system XKB installer through pkexec, failing fast with a localized error
when pkexec is absent or the authentication is canceled, and keeps the per-user install; Windows registers the
layout's DLL through the Studio path (`KbdRegister_Install`, one UAC prompt), which also adds it to the input sources,
in place of the release package download. The Ergoptia app no longer ships the prebuilt `.bundle`: nothing in it
reads one, and the release keeps publishing `Ergopti_macOS.zip`. Action: add an install action to the window's
capabilities, never a tray row; never add an elevated path the maintainer did not approve.

## Release notes are written in English (2026-12-20)

The maintainer saw French in the v1.2.1-dev.4 and v1.2.1-dev.5 release bodies: the fast prerelease notice and the
`notes` line passed to `prerelease-fast.yml`. Every release text is English, like the code and the commits; only the
French UI labels a changelog entry quotes stay French. The notice is English and `tools/ci/release/fast-prerelease-plan.sh`
refuses a notes line with a French letter or quote. The two published bodies were left as they are, by the
maintainer's choice. Action: write every release title, notes line and body in English.

## Several actions on one binding are a workflow (2026-12-20)

The maintainer decided that a binding (shortcut slot, gesture, tap-hold key) runs one action: several actions in a row
are a user workflow, built in « Workflows personnalisés… » and bound with `run_workflow`, never a sequence stored on
the binding. A tray row is one action (`menu_command`, a `menu_item` reference `<menu_key>/<row>` with `:on|off|toggle`
or `=<value>`) and one workflow step (`menu_command`, fields `item`, `switch`, `value`). Both run the row through the
tray's own handler (the published row on macOS and Linux, the reload-replay identity on Windows), never a copy of its
logic. Action: never add an action list to a binding; extend the workflow steps instead, and name a tray row by its
manifest reference, never by its label or its position.

A row drawn once per entry takes « @<entry> » after the row (maintainer, 2026-12-23): the stable key its provider marks
it with (`menu/engine/rows/row_entries.lua`, `row_entries.ahk`), an id or a file name, never a label. An entry that is gone
refuses with « entry_gone ». Rows whose entry has no such key stay out, as do the letter pickers and the
native-content rows (reasons in `packages/features/actions/catalog/README.md`).

## The WPM widget sits beside the Dock, never over it (2026-12-20)

The maintainer saw the macOS graph widget run over the right end of a centered
bottom Dock (v1.2.1-dev.7): it was sized from the whole bottom band and pinned
to the screen edge. Its default place is now the strip right of a bottom Dock,
exactly the Dock's height (top and bottom on the Dock's, within 1 pt), as wide
as its mode at that height but at most `[dock].max_gap_fraction` of the strip
(`wpm_widget_model.dock_placement`, the Dock frame from
`packages/services/metrics/src/macos/adapters/dock_frame.lua` through Accessibility). A side,
auto-hidden or other-screen Dock, or a strip under `[dock].min_width`, falls
back to the visible frame's corner at the canon size. Windows and Linux know no
Dock frame and their taskbar or panel spans the screen with the tray and clock
at its right end, so the pill sits in the work area's corner above it, never
sized to the band. Action: never size or place the widget from the bottom band
alone; give it the Dock's own frame or the corner.

## The remote-contract mirrors are dropped before D8 (2026-12-20)

Asked whether `static/` and `src/` may go before the D8 window (two stable releases or 60 days), the maintainer
answered « Tout supprimer maintenant »: the layout registry mirrors at `src/shared/layouts/registry` and
`static/layouts/registry` are removed, and `static/ergopti/linux` moves without a mirror. Installed v1.2.0 and
v1.2.1-dev apps lose the remote layout catalogue until they update, and the Linux `curl` command pasted before the move
stops working. `static/ergopti/linux` left on 2026-12-21 (plan section 9.8 part 3): its version folders to
`packages/layout/layouts/catalog/platforms/linux` (`ergopti.linux`), its XKB generator to
`packages/layout/generator/src/linux/xkb_generation` and its installer to
`apps/ergoptia/src/linux/layouts/adapters/xkb_installation`, which the site's command now fetches; a command pasted
against an older tag or commit keeps working, only the branch URL changed. `manifest/paths.json` lists the removed
paths as `dropped` in their contract, which
`tools/test/test-remote-mirrors.cjs` accepts in place of a mirror; the registry's current path stays frozen. Action:
keep a mirror for any later move of a contract folder unless the maintainer drops it again, and never list a path as
`dropped` without that decision.

## No collection pause or session reset in the Metrics menu (2026-12-20)

The maintainer removed the « Collecte des données » section of the Metrics menu, its « Suspendre la collecte » row
(`metrics_suspend`) and its « Réinitialiser la session » row (`metrics_reset_session`), on Windows, macOS and Linux,
with the pause state, the session reset and their engine functions behind them. Pausing is the same as turning
Métriques off; the private-browsing, secure-field and system-authentication filters already exclude sensitive input;
and Ergotype covers fresh typing measurements. The driver pause (Suspend) still stops capture through
`KL_CaptureHeld` on Windows, the script pause on macOS and `set_script_paused` on Linux. Pinned by
`tools/test/test-metrics-collection-controls.cjs`. Action: do not re-add a user collection pause or a session reset;
point a user who wants either to the Métriques switch or to Ergotype.

## Native menus get the Windows 11 finish, not a custom menu (2026-12-21)

The maintainer chose the native finish for the Windows menus over a « liquid glass » look: every popup menu of the
process (`#32768`) gets small rounded corners and a theme-colored border on Windows 11, and the menus follow the
system's dark mode (`tray/adapters/menu_style.ahk`). An acrylic or Mica backdrop on a native menu needs in-process
hooks on the theme colors and on GDI text (GDI drops alpha), and a custom Gui or WebView2 menu would rebuild the
dispatcher, the deferred submenus and the menu loop's hook accounting, lose the native screen-reader menu roles, and
a WebView tray could be refused (`project-webview-windows-refuse-never-substitute`). macOS needs nothing (NSMenu is
already rounded, translucent and dark-aware); Linux cannot (the shell draws dbusmenu in its theme). Action: do not
propose a translucent or custom tray menu again without a new request from the maintainer.

## Competitors are tracked per module (2026-12-21)

The maintainer chose one `competitors.json` per module (apps/<app>, packages/<group>/<pkg>, and apps/ergoptia for
tap-hold and remapping) over one global list, with the format « data file plus notes »: sourced facts with a URL and
the date checked, what they do better, what we took (branch or commit) and the deliberate differences, validated by
`manifest/competitors.schema.json`. A product spanning modules keeps its shared facts (platforms, license, price,
links) in one owner entry; the others reference it with `product_ref`. Each README's Competitors section is generated
from the file (`npm run gen:competitors-readme`), the site comparison tables read the files through
`tools/lib/site/competitors/competitors.cjs`, and `tools/test/test-competitors.cjs` refuses a missing file, a schema break or a
diverging fact. Links are checked offline for form; `npm run check:competitor-links` fetches them on demand. Action:
add a studied competitor or a taken idea to the module's file, never to a memory page or a site-only data file.
Our own answers are computed, never typed (2026-12-29): the `ergopti` list ties each column to user features or
project facts, and `own-side.cjs` answers yes, partly (with the systems) or no for the published systems.

## The source reorganization is a priority and does not wait for v1.3 (2026-12-22)

The orchestrator had proposed to finish moving the app's features into packages after v1.3, because about ten branches
were editing those files. The maintainer answered to do it as soon as possible and to mark it as a priority in
`TODO.md`. Action: move the modules no branch touches at once, and each other module as soon as its branches have
landed; do not postpone the moves to a release.

## The first preview is drawn at once (2026-12-22)

The preview bubble used to wait 30 ms (`preview_render_throttle_ms`) before every draw. The maintainer chose to draw
the first one at once on Windows, macOS and Linux and to keep the wait only between two draws, so fast typing still
does not flicker. This replaces the earlier choice to wait before each draw. Action: do not add a delay before a first
preview.

## Typography while typing is offered during onboarding and off by default (2026-12-22)

Apostrophe, quotes, no-break spaces, ellipsis and dashes are converted as the user types only once they turn it on. The
first-run wizard offers it in one click with an example, on Windows, macOS and Linux (`docs/design/typography.md`).
Code typed outside an editor may change in 0.5 to 2.3 % of its lines: accepted for an optional feature, provided the
setting says so, which its menu label and the wizard page do. Action: do not enable it for new users without that
answer, and keep that sentence when the texts are rewritten. The same day the maintainer asked for the rules of all 21
interface languages: the wizard starts from the ones of its own language.

## The app keeps every analysis corpus offline (2026-12-22)

Shipping only French, English and code would save about 2.2 MB in a zip package. The maintainer kept all 61 corpora, so
that every language works without a network. Action: shrink them by lossless packing only; do not propose downloading
them on demand again.

## Website: blue accent, one idea per block, contact without an address (2026-12-22)

The maintainer chose the blue accent, kept the finger colors that start from it, and approved the plain model of the
home and text expansion pages for every other page: one idea per block, little text, details on their own pages. Visits
are counted by GoatCounter, without cookies, on the public site only. The legal pages give the publisher's name, no
postal address, telephone or e-mail: contact goes through GitHub issues, its private form and the Discord channel.
They stay a draft until the maintainer has read them. Action: never publish a personal address found in Git or in a
screenshot.

## Shortcuts, updates and macOS choices (2026-12-22)

- The hotstring search opens when left Ctrl and left Shift are released together; a double Shift was refused.
- The update choice has two modes, « Me prévenir » and « Ne pas vérifier »: never an automatic installation, and no
  help bubble on the rows. The Quit question starts on No.
- The embedded macOS engine is renamed, and the macOS floor rises to 12.3, only after v1.3.
- The garbage collector stays paused for the whole macOS boot: a faster start is worth about 35 MB more memory.
- A job GitHub never started is run again up to three times, half an hour apart, with a token limited to that; a job
  that ran and failed never is (once until 2026-12-23, when half the Apple silicon jobs were refused).
  Since 2026-12-26 a job whose checkout failed counts as never started: a network cut of GitHub, before anything
  of ours ran, had held a prerelease back.
- Nothing waits for macOS 26 on Apple silicon, on dev, a prerelease or a release (2026-12-24). To publish, macOS 15 on
  both processors is required, and a missing one is tried again; Build runs on macOS 26 Intel.
- The recommended set protects English for every language and layout: « Je tape aussi en anglais » starts ticked in the
  wizard (2026-12-23). Principle: prefer a targeted repair to turning a useful rule off whenever the wrong form is no
  word; turn a rule off only when both readings are real words (« même » and « meme », « RIB » and « rib »). So the
  Ergopti rolls `p'` → « ct », `nt'` → « n't », `hc` → « wh » and `qa` → « qua » stay on, and the generated section
  `rolls.english_words` keeps « ship's », « president's » or « Qatar » as typed.
- « Même » is corrected again in a French sentence (asked for 2.0.0, 2026-12-23): protecting English costs a French writer
  only where nothing says the sentence is French. A missing correction is a smaller harm than a wrong one in English.
- Known limits of that protection, agreed: `,'` → « j' » breaks `'Yes,' he said` and `q'` → « qu' » breaks « P's and
  Q's », two rolls French cannot lose; seven possessives give a real word (« trap's », « strip's », « tap's », « pap's »,
  « reap's », « cant's », « wont's »); « François » keeps its cedilla, which is right in English too.
- « Google », « SSH », « OK » and « TypeScript » keep their correction: they are right in English too. The reasons are in
  `tools/data/wordlists/sources.json`; English is named only there and in the recommended value.

## English misspellings are recommended on (2026-12-23)

The common English misspellings (`english_autocorrection.misspellings`: recieve → receive) are ticked in the recommended
settings, for every language and layout: none is a French word or a correct English one, so they cost nothing to someone
who writes only French. English contractions and abbreviations stay off. Action: an entry enters that list only if
`tools/test/test-hotstring-english-misspellings.cjs` accepts it; never weaken that gate to fit a word in.

## Website: justified paragraphs, legal pages online (2026-12-23)

- Running text is justified on wide screens, for its look; titles, phones and columns under 28 rem stay aligned to the
  start. The maintainer chose it over the start alignment that was advised. The reading setting that aligns all text to
  the start keeps WCAG 1.4.8: never remove it.
- The legal pages are approved. They promise no delay for an answer. Action: add none.

## The shared folder ends as `common`, after v1.3 (2026-12-22)

The app's trees move into `apps/ergoptia/src/` now, and the shared one keeps the name `common` there. The maintainer
chose `common`, without an underscore, as its final name, in one atomic rename after v1.3 that covers the packages too
(`docs/plans/restructure-by-product.md`, section 9.8, and `TODO.md`). Action: never write a resolver that accepts both
names, and do not rename the checkout's folder alone.

## The import-cycle baseline was corrected upward once (2026-12-23)

Moving a feature into its package hid its import cycles from the code quality ratchet, which could not follow a Lua
name through a module mount: 105 files left the count without one cycle being broken. The maintainer accepted one
correction to the true count (213 to 318 files). Action: this is not a precedent. The baseline only shrinks from here,
and `tools/test/test-code-quality-ratchet.cjs` fails when a mount hides a cycle.

## One repository, and packages published from it (2026-12-23)

The maintainer weighed one repository per package against the single one, and keeps the single one. A rule of the app
changes on three systems and the site in one tested commit, and the stars, issues and security alerts stay in one
place. Being found is the packages' job: the useful ones go to npm from here, a first wave of five with 2.0.0 (« The first
packages on npm »). Action: do not
propose a split again unless a package has contributors or users of its own who do not know Ergopti.

## The first packages on npm (2026-12-23)

- keyviz, tap-hold, hotstrings-web, layouts and analyzer go together with 2.0.0, the release first planned as 1.3; the
  npm organization `ergopti` exists since 2026-12-23. A package is prepared when its `package.json` has a
  `publishConfig`; the gate `test-package-tarballs.cjs` then installs it as a stranger would and runs its README example.
- Prepared since, and private until the maintainer publishes them: keyboard-web, emulator, optimizer, layout-optimot,
  metrics, updater, ergotype-engine, format, generator, corpus (its open tables), i18n, ai, editor, hotstrings,
  hotstrings-catalog, touch-keyboard (Unicode emoji data) and dictionary (CC BY-SA 4.0 word lists). On PyPI, only the
  Linux converter, `ergopti`; the other Python parts are repository scripts. The modules left are the drivers' own code.
- The dictionary publishes three addresses, those the authors of AGID wrote in the notice its license imposes. The
  maintainer allowed them on 2026-12-27, in that file alone. Action: any other address in a package needs their yes.
- npm shows the address of the publishing account to everyone: the maintainer's private one must not be on it.
- npm accepts a trusted publisher only on a package that exists, so the maintainer publishes each first version from
  their own account; the workflow publishes every later one.
- The analyzer goes without the layout library: most of its layouts belong to others, many with no license stated.
  Action: `publishConfig.classicScripts.data.keep` names what its data holds; add no layout there without its license.
- `@ergopti/layouts` keeps bépo (CC BY-SA 3.0) and Ergo-L (WTFPL), named in the license field and the README.
- The maintainer states that they write the correction lists by hand. Some sections were built since with the help of
  other data. Compared with their sources on 2026-12-26: `forgotten_accents` and `forgotten_accents_shared` hold only
  word forms of Lexique (CC BY-SA 4.0); the 1,164 Typst names are all in codex 0.2.0 (Apache 2.0); 256 of the 313
  emoji codes are names of gemoji (MIT). Each license lets the packages ship them with its credit. Action: a section
  built from data of others gets its entry in `packages/features/hotstrings/src/node/section_licenses.json` and its
  text in the `NOTICE.txt` beside it; the packages' `license` field follows.

## Drawn keyboards: the Mac one, no Esc and F row, CapsWord kept (2026-12-23)

- The site draws Apple's compact ISO keyboard for every visitor, and the app does on macOS: it is the maintainer's own.
  One function answers, `platformGeometry` of `@ergopti/keyviz`. A width is never written from memory:
  `tests/common/unit/reference_widths.js` names its source.
- The Esc and F1 to F12 row is hidden by default on every drawn keyboard. A checkbox brings it back, and it shows by
  itself when a layer uses it. Action: never lose a setting silently; say it is on that row.
- CapsWord stays on the layer key then CapsLock, so the recommended navigation layer leaves CapsLock free. No
  recommended setting may hide another (`tools/test/test-recommended-settings-agree.cjs`).

## CapsWord ends on any contact, and on any key that does not continue the word (2026-12-23)

A new finger or pen on a touchpad or touch screen, the mouse, and every key that does not continue the word end CapsWord
at once on the three systems, whether or not the gestures are on. A finger already resting when it starts and a contact
the device names a palm do not. The real Caps Lock is never concerned.

- The key that comes out decides, never the physical one: a tap-hold, a pair, a layer or a remap is judged by its
  output, and a modifier or a hold alone waits for the complete chord.
- Deletions keep CapsWord by default (Backspace, forward Delete, by word or by line): correcting the word is part of
  typing it.
- Each kind is a checkbox: five of key in `[shortcuts.caps_word.keys]`, six of pointer in
  `[shortcuts.caps_word.pointer]`. The rule is `packages/features/keyboard/src/common/engine/caps_word_auto_off.lua`, replayed by every
  driver from `caps_word/auto_off_vectors.json`.
- On the Mac the pair with Caps Lock decides alone, « none » included. The one-time migration writes the pair only where
  the key really gave CapsWord.

Action: Windows keeps one Raw Input registration per device type and per process. Read a digitizer through
`platform/system/raw_input_hub.ahk`, never with a second registration, or one reader cuts the other off.

## Optimot is a download, never in an installer (2026-12-23)

Optimot 1.8.1 is a registry layout, its author's own macOS file unmodified. Its license (CC BY-NC-SA 4.0) refuses
commercial use, so the maintainer chose to offer it « en téléchargement dans l'application ». Action: a layout under
such a license has `distribution = "download"` in its `meta.toml`; the index builder requires it, the installers,
the site's emulation data and `@ergopti/layouts` leave the file out, and the layout manager names the author and the license
before the download. The Lab's analysis data is another matter: it holds our re-encoded, credited Optimot arrangement
since the decision of 2026-11-19.

## The site's French addresses nobody (2026-12-23)

The French of the website (pages, Learn, comparisons, package pages, legal pages) says neither « vous » nor « tu », and
no imperative, in whole sentences that flow read aloud, never telegraphic: « Taper « rdv » fait apparaître « rendez-vous ». » « Tap-hold » stays the word, explained at its
first use on a page. A quotation is translated, marked « traduit de l'anglais », its original listed at the end of the
page. The code reference and the changelogs of the package pages stay in English, marked as such. The app's own texts
are not concerned. The privacy, contact and licenses pages keep « vous », on purpose: where a page speaks of a person's
rights, naming that person is clearer. Action: write a French text of the site by
[TRANSLATING.md](../../apps/site/src/web/content/learn/TRANSLATING.md), which holds the voice, the typography and one
word per idea; `tools/lib/text/french-voice.cjs` is the check.

## Learn is one collection of articles, and shows no date (2026-12-29)

The blog of the site (34 texts with a publication date) and its articles (45 without) are one collection, listed by
subject on `/learn`: the maintainer found the difference useless, and most of these texts need no regular update. No page
of Learn shows a date, « updated on » included, nor gives one in its structured data or its social tags. The dates of a
review and of a source stay in the files. The former addresses forward (`FORMER_POSTS` in `siteNavigation.js`).

Action: add no second collection and no date there; a text that depends on its time names it (« in December 2026 »).
`test-site-learn-one-collection.cjs`, the content check and the SEO gate (`article-date`) refuse the rest.

## A key can do something else on one keyboard, not on Windows (2026-12-23)

- Any key of a chosen keyboard runs any catalogue action, so that a small second keyboard serves as a shortcut pad.
  Linux and macOS have it; the Windows menu says plainly why it cannot. Measured on Windows Server 2022 and 2025
  (by a probe script that was never committed, so the measure cannot be run again): a key the low-level hook swallows never reaches Raw Input, the
  only thing that names the keyboard, and one it holds back reaches it only after the hook answered. No wait joins the
  two. A kernel driver, a library injected into every application and a guess from the last keyboard used are refused.
- Two keyboards of one model are one entry. The keyboard's setting replaces the whole key, never a mix of fields.
- Out of 2.0: a whole layout, hotstrings and gestures per keyboard.

Action: never promise it on Windows without a new system interface, and never key an entry on a port or a serial number.

## The metrics vault is always on (2026-12-24)

- Whoever has statistics on has a vault: no option turns encryption on or off, and no menu line speaks of it. The menu
  keeps what a person can use: a new recovery code, the transfer to a new computer, the import, the copy folder, and a
  reminder until the code has been noted.
- An update from any former version seals what is already written, in clear or in version 1, and recording goes on.
- Linux without a system key store goes on recording in clear behind a visible warning, and seals as soon as a store is
  there: losing statistics is the one thing that is never acceptable.
- One exception (orchestrator, 2026-12-24): whoever had turned encryption on before never ends up in clear. The update
  sets `metrics.never_clear` for them; while the vault cannot open, the former encryption goes on, and without its key
  the rows wait in memory.
- The same rule holds wherever the vault cannot open: a Keychain or a DPAPI key that refuses, a folder another computer
  sealed. A row no key opens leaves the totals and the day's journal whole for the others, and counts once a key is added.
- No dialog opens by itself: a recovery code must not appear on a screen being shared. A notification and the menu say
  that one is to be noted.
- One rule cuts the ledger's rows on the three systems (`packages/services/metrics/catalog/common/ledger_rows.json`),
  with a bound on the bytes a keystroke may cost.

Action: add no switch for encryption, and never drop, stop or refuse a recording because it cannot be sealed yet.

## A rewritten ledger replaces nothing before it is read back whole (2026-12-24)

`data.sql` is the only copy of the statistics on macOS and Windows; on Linux it is a projection of the SQLite store. A
rewrite builds the new file beside it and moves it only after three proofs: the bytes to publish are flushed to disk, a
flush made before a late write counts for nothing, and the whole file compared with the old one statement by statement
gives the same bytes or an envelope that opens to exactly the text it replaces. Any refusal leaves the old file and the
pass runs again. The check is never persisted: a power cut is what it guards against.

Action: a new conversion goes through `packages/services/metrics/src/common/journal/ledger_rewrite.lua` (macOS),
`src/windows/engine/privacy/text_migration.ahk` or `src/linux/engine/journal/ledger_publication.lua`, and its test cuts the
pass after every step.

## No trusted launcher for the updater's diagnostics (2026-12-24)

The maintainer chose to retire the « original23 » collector of the October 2026 Windows audit (item 36) rather than build
a signed native program to start it. No CI had ever run it, its 23 tests are in the driver's suite, and its source seal
cost one more commit for each batch that touched the updater, the settings or the test harness. Action: propose no new
seal of driver sources and no launcher for a diagnostic script; keep the updater's PowerShell named by its whole System32
path, which `test_staging_transport.ahk` checks.

## Four open questions closed for 2.0.0 (2026-12-24)

Closed by the coordination of 2.0.0; the maintainer can reopen any of them.

- A tray setting says its effect in its own label. No help window, tooltip or second row is added.
- One `SendInput` stays in the compiled Windows script. Replaced on 2026-12-29: nothing called it, it was removed.
- The Linux package keeps the files the updaters of v1.0.9 and older look for. They leave in a release after 2.0.0.
- A `layout.game_chat_vision` table that macOS 1.1.3 split is not rebuilt: its entry is ignored with a warning.

Action: add no `SendInput` call, and remove the Linux probes only in a release after 2.0.0.

## A purge erases the typed text from data.sql too (2026-12-26)

The dashboard's Purge also erases the typed text from the history file `data.sql`, by one contract on the three systems.
The dated tombstone is made durable first, then the file is rewritten beside itself with the heading, the newest
tombstone and every row later than it (the comparison of `purge_schema.sql`), flushed and atomically replaced. A stop in
between loses nothing and is finished at the next start. Each device rewrites only its own file, also after replaying a
sibling's tombstone. No copy or temporary with the old text stays, also after a failure. Whoever keeps a position in the
file must see it replaced and replay without importing a row twice. A refused rewrite is told to the user as a purge not
finished and retried at the next start; it never reports success.
The other files that can bring the text back follow the same rule, before `data.sql`: on Windows `today.log`, its sealed
rows (`today.log.sealed`) and an unfinished encryption rewrite, which starts again on the new file. The daily copy is
written again. The backup files the user saved before the purge stay: they are the user's own files.

Action: change the rule in `packages/services/metrics/src/common/maintenance.lua` (`ledger_survivors`) and its
vectors `common/tests/corpus/keystats/purge_rewrite_vectors.json`; on Linux the store is the authority and the file is
regenerated from it, so a line the store does not hold never survives a rewrite.

## A space after the magic key, off on computers and on on phones (2026-12-27)

The maintainer asked for an option that types a space after the magic key ★ expanded a hotstring: very useful on a phone,
less on a computer, where it is offered too. So `hotstrings.magic_key_space_enabled` starts off on Windows, macOS and Linux
(`recommended` is off as well, so no preset turns it on) and the phone keyboard's own setting starts on.

Action: keep one rule for every system in `automatic_space.cases.json`; do not turn it on for computers.

## Hide begins the phone bar, the layout name ends it (2026-12-29)

The maintainer swapped the two ends of the phone bar: the button that hides the keyboard stands at the far left and the
« Ergopti ▾ » layout chooser at the far right, on Android (`KeyboardView.drawBar`, both reserved with `end()` before the
other buttons, mirrored for a keyboard at the left hand) and on iOS (`TipsBar`, `BarChoices.buttons`). The key row does
not change. The edge of the keys under the hide button is lent to them on the left now (`meantKey`, `lentWidth`).

Action: keep both ends reserved first so the buttons between them give way on a narrow bar; never move them back.

## Four answers for 2.0: hotkeys, learned words, copies, iOS (2026-12-29)

- **The Windows hotkeys are created by the script,** not written under `#HotIf`: a key struck before the first statement
  left the driver without any. Tests must go red without it.
- **The computers learn the words typed, by default,** as the phone does.
- **The history of copies on the computers is part of 2.0.** The engine stays one shared module until the Rust core.
- **Dates, CapsWord, typography while typing and personal information on iOS come after 2.0,** from the Rust core.

Action: do not write these iOS rules in Swift, and do not ship learned words or the history switched off.

## 2.0 keeps native code; 3.0 moves the engines to one Rust core (2026-12-27)

2.0 ships every feature decided with each system's own language (AutoHotkey, Hammerspoon Lua, LuaJIT, Java, Swift) and
never waits for the migration. The aim after it: one language instead of five, no AutoHotkey, Hammerspoon or Karabiner
version to follow, and a bug fixed once. Nothing is duplicated meanwhile: data, defaults, texts and rule tables have one
source, system folders hold adapters only, and no new engine logic is written in a system language. Every feature exists
on every system, or `phone_parity.toml` says why it cannot.

- The core holds pure logic; hooks, menus, windows, permissions, sent keys, storage and encryption stay in adapters. Every
  exported function catches a panic, each call on the key path has a time budget, and a copy is deleted only once the
  Rust module passes every shared case file on that system.
- The shape does not change: `src/common` for what is shared, one `src/<os>` folder for each system, as Rust modules later.
- 3.0 replaces the shells system by system, on measures: Windows (hook, sent keys, tray) and Linux (evdev, uinput) first,
  each after a small prototype. Karabiner stays on macOS until a real Mac measures a replacement as fast and safe. The
  settings windows stay the shared web pages. Android keeps a thin Java entry, iOS a thin Swift one: Kotlin runs at the
  speed of Java, so it brings nothing here.
- Lots of the mutation campaign on engines that move are landed as they are, not chased to their last mutant: their tests
  become shared cases, and the core is measured once.

Action: put no engine migration in a 2.0 item; the list is « After 2.0 » in TODO.md.

## The first site's look is gone, and may not come back (2026-12-29)

The maintainer clicked « Lab » and met the old style: « all of that must go: the CSS, the images, the assets ». Every
keyboard has one look, the site's: keyviz's « classic » look, its blue-gray board and the rainbow heat scale are deleted.
The windows of the applications draw the same boards, so they follow. A picture only a README shows lives in `docs/media`,
never in the published site.

Action: add no second look to keyviz; `test-site-unused-files.cjs` refuses a file of the site nothing uses,
`test-site-design.cjs` a color outside the tokens.

## The computers have one word engine, learn at first and wait for their words (2026-12-29)

The maintainer answered three questions about the correction and the completion of Windows, macOS and Linux:

- The older dictionaries of the computers are removed as soon as the Windows word engine host is delivered, without
  waiting for trials on real machines.
- While the words of a language download, the computer corrects nothing and the menu says that they are coming.
- The words typed are learned at first, like on the phone, never those of a password field, with a switch in the menu
  (`hotstrings.dictionary.learn`).

Action: never bring back a second engine to fill the wait; keep the secure-field refusal ahead of what learns.

## Shared first: one Rust core, data generated, adapters only (2026-12-27)

The maintainer decided (18:55 to 19:44 Paris): nothing is written twice. A system folder (`src/windows`, `src/macos`,
`src/linux`, `src/android`, `src/ios`, the same in `packages/*/src`) holds only that system's adapters; data is one
catalogue generated into each system; every engine is ONE Rust crate, `ergopti_core`, to live in
packages/core/ergopti-core, called by JNI (Android), a static library (iOS), the one Windows DLL (`DllCall`), a Lua C
module (macOS) and LuaJIT FFI (Linux), and WebAssembly (site). Settled with him by the coordination: the word engine is
the core's next migration after the sums (the Lua and AutoHotkey ports in progress keep their shared cases and are then
replaced); one Windows DLL, not two; where the phones' sums differ, the more useful Swift rule wins, written into the
shared cases; each library's size is measured, then held by a ratchet that only goes down. Why Rust, with the figures,
and the rejected Lua-everywhere and generated-ports options: `docs/plans/shared-core.md`. Action: follow skill
`shared-first`; never start a new port of an engine into a system language; never type a default, list, text or rule in
a system folder.

## A tap-hold delay is rounded to a whole millisecond (2026-12-30)

Question 110, settled by the coordination. A `time_activation_seconds` with a fraction of a millisecond (`0.3005`) is
applied as 301 ms on Windows, macOS and Linux, and the file keeps the number as written; refusing it was the other
option. The rule is in `SCHEMA.md` of the tap-hold catalogue. Action: round where the delay is read for the engine,
never in the file.
