# Mutation lot: web-packages

Behaviors the site and the pages share, Windows keyboard DLL generator, Android build. Branch `mutation/web-packages`. Tests: JavaScript. Rules: [README.md](README.md).

## Result

27 December, 06:40 (Paris time). Branch `mutation/web-packages-tests`, `dev` `97bbb845ee` not merged since `0e16aa8071`. Every file is at 100 % of the mutants that an input can observe; the others are in [web-packages.equivalents.tsv](web-packages.equivalents.tsv) with their reason. A fresh reviewer tried to refute those reasons and refuted none: `pac_helpers.js` by differential runs, the other files by reading the code.

Web files: the web tool of `mutation/measure-web`. Android tools: the Node lane (the web tool does not see a tool run in a child process), with `tools/mutation/modules/web-packages.mutation.json`, whose six equivalents carry their reason; measured again on 2026-12-27 after the words became a download. `installer.cjs` and `build.cjs` are in `generator/src/windows/kbd-dll`, not where that tool's configuration says. Five kills (load guards of `caps_word.js` and `nav_layer.js`) were proven by applying the mutant by hand: the web tool reports them alive.

| File                                                            | Mutants | Killed | Equivalent | Score |
| --------------------------------------------------------------- | ------: | -----: | ---------: | ----: |
| `{packages}/features/keyboard-web/src/web/caps_word.js`         |     401 |    399 |          2 | 100 % |
| `{packages}/features/keyboard-web/src/web/nav_layer.js`         |     127 |    127 |          0 | 100 % |
| `{packages}/features/keyboard-web/src/web/caps_word_session.js` |     110 |    110 |          0 | 100 % |
| `{packages}/features/keyboard-web/src/web/repeat_key.js`        |      81 |     81 |          0 | 100 % |
| `{packages}/features/keyboard-web/src/web/freeze.js`            |      11 |     11 |          0 | 100 % |
| `{tap_hold.package}/src/web/events.js`                          |     314 |    308 |          6 | 100 % |
| `{tap_hold.package}/src/web/bindings.js`                        |     214 |    212 |          2 | 100 % |
| `{tap_hold.package}/src/web/one_shot.js`                        |     201 |    200 |          1 | 100 % |
| `{tap_hold.package}/src/web/taps.js`                            |     171 |    168 |          3 | 100 % |
| `{tap_hold.package}/src/web/output.js`                          |     136 |    130 |          6 | 100 % |
| `{tap_hold.package}/src/web/strokes.js`                         |      32 |     32 |          0 | 100 % |
| `{generator.kbd_dll}/reader.cjs`                                |     947 |    944 |          3 | 100 % |
| `{generator.kbd_dll}/pe-writer.cjs`                             |     890 |    866 |         24 | 100 % |
| `{generator.kbd_dll}/source.cjs`                                |     643 |    643 |          0 | 100 % |
| `{generator.kbd_dll}/emit-c.cjs`                                |     526 |    525 |          1 | 100 % |
| `{generator}/src/windows/kbd-dll/installer.cjs`                 |     482 |    482 |          0 | 100 % |
| `{generator.kbd_dll}/constants.cjs`                             |     267 |    267 |          0 | 100 % |
| `{generator}/src/windows/kbd-dll/build.cjs`                     |      70 |     70 |          0 | 100 % |
| `{generator.kbd_dll}/layout-ini.cjs`                            |      47 |     47 |          0 | 100 % |
| `{generator.kbd_dll}/shortcut-keys.cjs`                         |      39 |     39 |          0 | 100 % |
| `{ergoptia.shared}/core/network/data/pac_helpers.js`            |     630 |    599 |         31 | 100 % |
| `{ergoptia.shared}/core/ui/data/tooltip/caret.js`               |     389 |    389 |          0 | 100 % |
| `{ergoptia.shared}/core/ui/data/tooltip/tint.js`                |     250 |    232 |         18 | 100 % |
| `{ergoptia.android}/tools/build-apk.cjs`                        |     301 |    299 |          2 | 100 % |
| `{ergoptia.android}/tools/make-assets.mjs`                      |     278 |    274 |          4 | 100 % |
| `{ergoptia.shared}/core/text/data/domain/ProfileSelector.js`    |     176 |    172 |          4 | 100 % |
| `{ergoptia.shared}/core/text/data/domain/PromptBuilder.js`      |     143 |    139 |          4 | 100 % |

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 406 mutants of the 7,753 judged in the files a check loads, 267 killed (**66 %**), 139 survived, 0 that no check executes. Files judged almost in full: 1 of 27; in the others the score is that of a sample spread over the file. Files no check loads: 1. Survivors: [web-packages.survivors.tsv](web-packages.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-packages.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-packages.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-packages.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                             | Mutants | Judged | Score | Survived | Not executed | Checks |
| ------------------------------------------------ | ------: | -----: | ----: | -------: | -----------: | -----: |
| `kbd-dll/reader.cjs`                             |     947 |     12 |  83 % |        2 |            0 |      8 |
| `kbd-dll/pe-writer.cjs`                          |     890 |     12 | 100 % |        0 |            0 |      9 |
| `kbd-dll/source.cjs`                             |     643 |     12 |  67 % |        4 |            0 |     16 |
| `_shared/core/network/data/pac_helpers.js`       |     630 |     12 |  58 % |        5 |            0 |      2 |
| `kbd-dll/emit-c.cjs`                             |     526 |     12 |  75 % |        3 |            0 |      9 |
| `kbd-dll/installer.cjs`                          |     482 |     12 |  42 % |        7 |            0 |      4 |
| `keyboard-web/src/web/caps_word.js`              |     401 |     60 |  85 % |        9 |            0 |      7 |
| `_shared/core/ui/data/tooltip/caret.js`          |     389 |     12 |  92 % |        1 |            0 |      1 |
| `tap-hold/src/web/events.js`                     |     314 |     12 |  75 % |        3 |            0 |      6 |
| `kbd-dll/constants.cjs`                          |     267 |     12 |  92 % |        1 |            0 |     16 |
| `_shared/core/ui/data/tooltip/tint.js`           |     254 |     12 |   0 % |       12 |            0 |      2 |
| `android/tools/build-apk.cjs`                    |     234 |     12 |   0 % |       12 |            0 |      1 |
| `android/tools/make-assets.mjs`                  |     218 |     12 |   0 % |       12 |            0 |      1 |
| `tap-hold/src/web/bindings.js`                   |     214 |     12 |  58 % |        5 |            0 |      4 |
| `tap-hold/src/web/one_shot.js`                   |     201 |     12 |  25 % |        9 |            0 |      6 |
| `tap-hold/src/web/taps.js`                       |     171 |     12 |  42 % |        7 |            0 |      4 |
| `_shared/core/text/data/domain/PromptBuilder.js` |     143 |     12 |  33 % |        8 |            0 |      5 |
| `tap-hold/src/web/output.js`                     |     136 |     12 |  58 % |        5 |            0 |      4 |
| `keyboard-web/src/web/nav_layer.js`              |     127 |     59 |  71 % |       17 |            0 |      7 |
| `keyboard-web/src/web/caps_word_session.js`      |     110 |     12 |  83 % |        2 |            0 |      7 |
| `keyboard-web/src/web/repeat_key.js`             |      81 |     12 |  83 % |        2 |            0 |      7 |
| `kbd-dll/build.cjs`                              |      70 |     12 |  67 % |        4 |            0 |      4 |
| `kbd-dll/layout-ini.cjs`                         |      47 |     12 |  67 % |        4 |            0 |      5 |
| `kbd-dll/shortcut-keys.cjs`                      |      39 |     12 |  83 % |        2 |            0 |     16 |
| `tap-hold/src/web/strokes.js`                    |      32 |     12 |  83 % |        2 |            0 |      6 |
| `keyboard-web/src/web/freeze.js`                 |      11 |     11 |  91 % |        1 |            0 |      5 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Files no check loads

Every mutant of these survives by construction: write their tests from the behaviors of the tasks below (the browser suite was not counted).

- `_shared/core/text/data/domain/ProfileSelector.js` (176 mutants)

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `kbd-dll/source.cjs`, `kbd-dll/layout-ini.cjs`, `kbd-dll/shortcut-keys.cjs`, `kbd-dll/constants.cjs`.
New tests: `test-mutation-kbd-source-*.cjs`.
Imitate: test-windows-keyboard-layout-codegen.cjs, test-layout-shortcut-keys.cjs.

- Model to source and back keeps every key, level, dead key and modifier mask.
- Virtual-key exchange for shortcut keys; layout.ini text.

#### Agent B

Sources: `kbd-dll/pe-writer.cjs`, `kbd-dll/reader.cjs`.
New tests: `test-mutation-kbd-dll-image-*.cjs`.
Imitate: test-kbd-dll.cjs, test-kbd-dll-wow64.cjs.

- The four DLL images read back to the model that wrote them; headers, checksum, relocations, version resource.
- A truncated or altered image is refused by the reader with its reason.

#### Agent C

Sources: `kbd-dll/emit-c.cjs`, `kbd-dll/installer.cjs`, `kbd-dll/build.cjs`.
New tests: `test-mutation-kbd-emit-*.cjs`.
Imitate: test-kbd-installer.cjs (needs makensis on PATH).

- The C and resource text of a small model; strings and control characters escaped.
- The NSIS script registers and unregisters every file; names with quotes and « $ »; missing toolchain is said.

#### Agent D

Sources: `keyboard-web/src/web/*`, `tap-hold/src/web/*`.
New tests: `test-mutation-keyboard-web-*.cjs, test-mutation-tap-hold-*.cjs`.
Imitate: the existing unit tests and test-keyboard-web-corpora.cjs.

- CapsWord ends on each delimiter, delay and pointer kind; navigation layer per OS; repeat and magic key.
- Tap or hold at the exact threshold, rollover, layers, one-shot Shift, held modifiers released in every order, refused options.

#### Agent E

Sources: `core/ui/data/tooltip/*`, `core/text/data/domain/*`, `core/network/data/pac_helpers.js`.
New tests: `test-mutation-shared-data-*.cjs`.
Imitate: test-network-pac-helpers.cjs.

- Caret rectangle from boxes and the order of the sources; tint of an accent color.
- Profile merge and variables; request tail, token budget and temperature at the limits.
- PAC functions: date, time, weekday ranges across the wrap, IPv4 and IPv6.

#### Agent F

Sources: `android/tools/build-apk.cjs`, `android/tools/make-assets.mjs`.
New tests: `test-mutation-android-tools-*.cjs`.
Imitate: test-lib-layout-source.cjs.

- Refuses a missing tool with its name; resource, icon and manifest output of a small input.
- One JSON per layout, the hotstrings and the comparison cases; output only under out/.

### Suspected bugs

None established by the measure; it only runs the existing checks.
