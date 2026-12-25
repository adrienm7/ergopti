<!-- apps/video/README.md -->

# @ergopti/video

The promotional film and the README feature GIFs, rendered with Remotion from the app's own windows and data.

## Purpose

The two-minute promo film and the README feature GIFs, made with
[Remotion](https://www.remotion.dev/) (React components rendered frame by frame
to MP4). The plan of the film, scene by scene, is in
[Storyboard](#storyboard) below.

### Nothing here is a copy

The project reads the repository instead of duplicating it, so a change to the
driver or the site shows up at the next render with no synchronisation step:

| On screen                                     | Comes from                                                                                              |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Hotstring editor, model catalogue, dashboards | The driver's real windows (`apps/ergoptia/src/_shared/ui/`), rendered live                              |
| Data those windows show                       | `apps/site/src/web/lib/js/driverWindowHost.js`, the host module the website uses too                    |
| Dashboard demo data                           | `<site_demo>/*_prefetch.json` (`tools/dev/site/gen-demo-metrics.cjs`)                                   |
| Figures (2,994 hotstrings, 110 models…)       | `src/common/scripts/driver-facts.mjs`, from the driver's files                                          |
| Hotstring outputs (`pex★` → `par exemple`)    | The driver's hotstring TOML files; only the triggers live in `catalog/common/demo-script.json`          |
| Tap-holds, action labels, gesture count       | `packages/features/tap-hold/catalog/common/defaults.toml`, `actions.toml`, `en.json`, the menu manifest |
| Tooltip look and AI line colours              | `_shared/core/ui/data/tooltip/constants.toml`                                                           |
| Colours, gradients, radii, fonts              | `src/common/styles/theme.css`                                                                           |
| Music and interface sounds                    | Synthesised by `src/common/scripts/make-audio.mjs`; no licensed asset                                   |

`src/common/scripts/prepare.mjs` runs before every studio session and render. It fails
when a demonstrated trigger, locale key or source folder no longer exists, so
a rename in the driver cannot silently produce a wrong video.

`public/` is generated: a tree of hard links to the `static/` folders the
windows need (no disk space, no privilege on any system). Never format or edit
files through it; the root `.prettierignore` and `.eslintignore` exclude it.

## Public API

The public entry is `src/common/index.ts`, the Remotion entry that registers
the `Promo` film and one `Scenes/Scene-<id>` composition per scene. The app is
not imported by other modules; it is run through the npm scripts below.

## Data

- `catalog/common/timeline.json`: the scenes, their order and length, and the
  ones rendered as GIFs; the soundtrack follows it.
- `catalog/common/demo-script.json`: the hotstring triggers the scenes
  demonstrate; their outputs come from the driver's own hotstring files.
- `catalog/common/real/`: the unedited real-capture recordings and their
  `clips.json`, written by `npm run capture:screen`.
- `catalog/languages/<language>/captions.json`: one caption per film scene,
  `{@app}` for the application's name. `tools/codegen/site/codegen-video-captions.cjs`
  (`npm run gen`) times them on the timeline and writes the site's WebVTT files
  (`apps/site/src/web/static/media/film/captions.<code>.vtt`) and the page's
  transcript; `test-video-captions` checks them.
- `catalog/platforms/windows/scenarios.json`: the real-capture scenarios.
- `_generated/driver-data.json`: written by `src/common/scripts/prepare.mjs`
  at every run, never edited.

## Tests

Run the module's tests from the repository root:

```sh
npm --prefix apps/video ci && npm --prefix apps/video run typecheck
```

`npm run typecheck` type-checks the compositions. `npm run render` and
`npm run gifs` also refuse a render that flickers (see below). The render runs
on Windows, macOS and Linux; the real capture needs Windows.

## How to add…

- **The driver UI changed**: run `npm run render` and `npm run gifs`.
- **A figure or a hotstring changed**: same; `prepare.mjs` picks it up.
- **A scene's wording or timing**: edit `src/common/scenes/<Scene>.tsx`; lengths and
  order live in `catalog/common/timeline.json`, which the soundtrack follows too.
- **A new feature**: add a scene component, register it in
  `src/common/scenes/index.ts`, add it to `timeline.json` and to the storyboard.

## Commands

Run from this folder after `npm install`:

```bash
npm run studio
```

Opens Remotion Studio to preview and scrub every scene (`Promo` is the film,
`Scenes/Scene-<id>` one scene each).

```bash
npm run render
```

Renders the film to `out/<asset stem>-promo.draft.mp4`, checks it for flicker
(below), and only then moves it to `out/<asset stem>-promo.mp4`; the asset stem
is the application's, from `manifest/products.json`, as is every name the film
shows. `node src/common/scripts/render.mjs --out <folder>` writes elsewhere.

```bash
npm run poster
```

Renders the film's poster, one still of the opening scene, to
`apps/site/src/web/static/media/film/poster.jpg`. The site shows it before the
film plays and alone when a build has no release film; it is committed, so
rerun this after changing the opening scene.

```bash
npm run gifs
```

Renders every scene flagged `gif` in `catalog/common/timeline.json` to
`apps/site/src/web/static/media/ergopti_plus/<id>.gif` for the README, at 800 px and 12 fps. A GIF
over 3 MB, or a scene that flickers, fails the run instead of landing in git.
`npm run gifs -- metrics` renders one.

```bash
npm run stills
```

Writes a few frames of every scene to `out/stills/` for a quick visual review.

```bash
npm run capture:screen
```

Windows only. Records the unedited "real capture" clips of the film on a
machine where the driver runs, then updates `catalog/common/real/`. See below.

## No flicker, ever

Remotion captures frames in several browser tabs at once. A scene whose look
depends on anything but the frame then alternates between the tabs' states,
which reads as stutter. The real driver windows are the risk: they compute in
the background, draw charts on canvas and read the clock. `DriverWindow`
therefore, before any capture:

- waits for the window's DOM to stay unchanged, after loading and after each
  scripted change (scroll, tab switch), then for the window to paint;
- turns off CSS and Chart.js animations and stops the window's clock at one
  instant shared by every tab;
- calls `settleDriverWindow()` (`apps/site/src/web/lib/js/driverWindowHost.js`), which
  redraws the window once it is idle, so charts drawn early on canvas (raw
  legend keys, half-height) reach the same final state in every tab.

`src/common/scripts/check-flicker.mjs` enforces it: a picture that leaves a state for one
to three frames and returns to it exactly is flicker, which no real animation
does. `npm run render` and `npm run gifs` refuse to publish a video that fails
it; `npm run check-flicker -- <file.mp4>` checks any render. A new window or
scene that fails it needs its source of non-determinism found and frozen, not
the check relaxed.

## The real capture

`npm run capture:screen` opens Notepad (close yours first: it refuses to run
next to it), records the top-left of the screen (`region` in
`catalog/platforms/windows/scenarios.json`) and types each scenario. Everything beyond the
typed characters (expansions, tooltips, predictions) is the installed driver's
own doing. Leave the keyboard and mouse alone while it runs (about a minute).

- Notepad, because it exposes a Win32 caret: the driver anchors its tooltip
  exactly at the caret there. A browser field only offers the field's box, so
  the tooltip lands elsewhere.
- The untitled tab is closed through File > Close tab > Don't save, so
  Notepad's session restore keeps nothing.
- The wait for an AI prediction is cut: the script reads the driver's log to
  know when the prediction is fully shown, stores the segments to keep in
  `clips.json`, and the film marks the cut ("AI wait shortened").
- Typing uses Unicode key events, so it is independent of the keyboard layout.
- Every key checks that the editor still has focus and stops otherwise.
- Scenarios never send Ctrl, Alt or Shift combinations: the driver's tap-holds
  own those keys, so an injected Ctrl would become a tap (LCtrl tap = Paste).
- The driver accepts a prediction only from the user's own Tab key. The
  `accept` step instead posts the registered window message
  `Ergopti.LLM.AcceptPrediction.v1`, which the driver's LLM bridge honours
  with the same focus and modifier checks (`llm-automation-accepts`). The
  driver must run code that includes it, so reload it after updating.
- A prediction needs a working AI backend. The film's caption names the one
  used for the capture; edit it in `scenarios.json`.

The recordings are committed catalog data, not rendered at release: a film
rendered after a visible change of the driver's windows still shows the older
UI until the clips are captured again.

## Storyboard

The single plan for the promo film and the README feature GIFs. Scenes, copy
and timing live here; the Remotion code under `src/` implements them with one
component per scene, so a scene can be reworded, retimed or swapped without
touching the others.

### Intent

- Audience: people who type all day (developers, writers, multilingual users)
  and have never heard of the app.
- Message: one free app that augments typing everywhere on the computer, on
  Windows, macOS and Linux, from the same configuration files. Typing data
  stays local; the AI runs locally or through an API the user chooses.
- Language: English for every on-screen word. French appears only inside
  demonstrated text when a French expansion is the honest example.
- Proof: motion design explains the features; a section of real screen
  captures on Windows 11 shows the same things happening on a real machine.

### Deliverables

| Composition     | Size      | FPS | Length | Output                                   |
| --------------- | --------- | --- | ------ | ---------------------------------------- |
| `Promo`         | 1920×1080 | 30  | ~2 min | `out/<asset stem>-promo.mp4`             |
| `Gif-<feature>` | 1920×1080 | 30  | 6–12 s | `out/gif/<feature>.gif` (scaled to 800w) |

Every scene is designed once at 1920×1080. A feature GIF is the same scene
component rendered alone, scaled to 800 px wide at 12 fps with a generated
palette. Each GIF must stay under 3 MB so the README stays light; the README
shows them in a feature table, one GIF per row.

### Visual language

- Ground: the site's navy gradient (hsl 205 100% 5% → hsl 207 100% 32%).
- Accents: brand blue `rgb(49,190,255)`, blue gradient `#3088ed → #02c9db`,
  the name gradient `#0084ff → #4af0ff → #c1d6ff → #ff40fc → #ff2a2a`.
- Feature colours come from the driver tooltips: magic ★ `#e53935`,
  autocorrect `#43a047`, rolls `#1e88e5`, personal `#8e8e93`, AI `#ec407a`.
- Type: Noto Sans for copy, a monospace for typed text.
- Motion: one easing everywhere, `cubic-bezier(0.16, 1, 0.3, 1)`; springs for
  entrances; nothing moves without a reason.
- Every scene opens with a chapter label that mirrors the tray menu
  (Hotstrings, AI, Tap-holds, Shortcuts, Gestures, Metrics), so the film reads
  like a tour of the menu.
- Real driver windows (hotstring editor, model browser, action picker,
  dashboards) are captured from their own HTML with the site's demo data,
  never redrawn.

### Scenes (`Promo`, ~3 min 20)

After the overview, the film follows the tray menu's order: Tap-Holds,
Shortcuts, Gestures, Hotstrings, Metrics, Artificial Intelligence.

| #   | Len  | Scene / GIF id        | On screen                                                                                                                                                                                                      |
| --- | ---- | --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | 5 s  | `hook`                | "Type less. Write more." and the name.                                                                                                                                                                         |
| 2   | 11 s | `three-os`            | "Works on every system.": a hotstring fires on Windows, then macOS, then Linux, one at a time, full frame.                                                                                                     |
| 3   | 15 s | `menu`                | The tray menu exactly as `menu_manifest.json` lays it out for Windows, every row, walked from top to bottom with a liquid highlight; each submenu fans out with all its rows (placeholders for run-time rows). |
| 4   | 13 s | `tap-holds`           | One key, two jobs (Space: tap = space, hold = an example layer), then any key every system has, with tap and hold chosen per key.                                                                              |
| 5   | 9 s  | `nav-layer`           | The recommended navigation layer on a legend-free keyboard, group by group.                                                                                                                                    |
| 6   | 6 s  | `shortcuts`           | The recommended Win + letter slots, each re-assignable.                                                                                                                                                        |
| 7   | 33 s | `shortcut-*` (×6)     | Teleport the mouse (why: lost pointer, unknown screen edges), select the line, change case, colour under the cursor, open anything selected (file, link or web search), wrap the selection with any symbol.    |
| 8   | 6 s  | `gestures`            | Trackpad gestures.                                                                                                                                                                                             |
| 9   | 13 s | `personal-hotstrings` | The real editor: "+ Add a hotstring", the real form, Save, then the hotstring fires.                                                                                                                           |
| 10  | 12 s | `extreme-hotstrings`  | The best-of list, then "pex★ tu peux écrire" completed by an AI prediction ("à la vitesse de l’éclair"), with a keys / characters counter.                                                                     |
| 11  | 15 s | `metrics`             | A tour of the real typing dashboard: savings, speed, most typed words, most used shortcuts, distance per finger.                                                                                               |
| 12  | 9 s  | `screen-time`         | The real screen-time dashboard scrolled to the time per app, then the day's timeline.                                                                                                                          |
| 13  | 42 s | `ai-*` (×4)           | Prediction with Tab; every app on every system; local models or an API; rewrite, translate, ask.                                                                                                               |
| 14  | 6 s  | `private`             | Privacy promises.                                                                                                                                                                                              |
| 15  | 25 s | `real`                | "<app name> in real life.": Notepad, tooltips at the caret, each AI prediction shown then inserted, the waits cut and marked.                                                                                  |
| 16  | 5 s  | `outro`               | Name, systems, URL.                                                                                                                                                                                            |

The exact length comes from `catalog/common/timeline.json`.

Tap-holds and shortcuts never suggest a forced setup: every example is
labelled as one choice among many, and only keys every system has (Space,
Shift, CapsLock, Tab, Enter…) illustrate tap-holds.

### Feature GIFs (README)

One GIF per scene flagged `gif` in `timeline.json`, shown in the README in the
film's order.

### Assets and their owners

| Asset                  | Owner                                     | Refresh with             |
| ---------------------- | ----------------------------------------- | ------------------------ |
| Driver window captures | `apps/ergoptia/src/_shared/ui/*`          | `npm run capture:ui`     |
| Dashboard demo data    | `tools/dev/site/gen-demo-metrics.cjs`     | regenerate, then capture |
| Real screen recordings | the installed driver on a Windows machine | `npm run capture:screen` |
| Logo                   | `apps/site/src/web/static/img/logo/`      | copied by `capture:ui`   |

Feature counts shown on screen (2,994 hotstrings, 110 models, 173 actions,
335 settings, 21 languages) are the figures the sales page measures at build
time; `src/common/scripts/prepare.mjs` reads them at every run.
