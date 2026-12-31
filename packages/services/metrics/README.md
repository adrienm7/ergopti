<!-- packages/services/metrics/README.md -->

# @ergopti/metrics

Measures typing in the browser: the live speed, the sessions and the counts per key.

- **Live words per minute** over a sliding window, which falls back to 0 after a pause.
- **Typing sessions**: when one starts, idles and ends, as a time tracker needs them.
- **A recorder** that joins both with the presses per key and finger, the corrections and the letter pairs typed. It
  takes the n-gram counter of `@ergopti/analyzer` and a keyboard of `@ergopti/keyviz`.

Every call takes the time of its event: there is no clock, no storage, no network and no dependency, so nothing typed
leaves the page.

```sh
npm install @ergopti/metrics
```

<!-- example -->

```js
import {
	METRICS_WPM,
	RECORDER_TIMINGS,
	createLiveWpm,
	createSessionTracker
} from '@ergopti/metrics';

const speed = createLiveWpm(
	{
		window_ms: RECORDER_TIMINGS.wpm_window_ms,
		min_duration_ms: RECORDER_TIMINGS.wpm_min_duration_ms,
		idle_reset_ms: RECORDER_TIMINGS.wpm_idle_reset_ms
	},
	METRICS_WPM
);
const session = createSessionTracker({ micro_idle_ms: 30_000, session_timeout_ms: 300_000 });

// One character every 150 ms, for six seconds.
for (let at = 0; at <= 6000; at += 150) {
	speed.record(1, at);
	for (const event of session.input(at, true)) console.log(event.kind);
}
console.log(`${speed.wpm(6000)} words per minute`);
console.log(`${speed.wpm(20_000)} after a pause`);
for (const event of session.tick(400_000)) console.log(event.kind, event.duration_ms);
```

It prints:

```text
session_start
82 words per minute
0 after a pause
session_end 6000
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The macOS and Linux apps record what the user types and which apps they use
into one local keystats store, and show it in the metrics dashboards and the
typing-speed widget. This package holds what the drivers share for that: the
pure Lua engine (capture, aggregation, privacy, the walker, WPM), the SQL
schema and named queries every driver runs, the token and contract data, and
the small scripts the dashboards load. `src/<os>/` holds each driver's side:
the capture, the store and what touches its system. The Windows side is an
AutoHotkey engine of its own, which reads the shared SQL, data and scripts. The
metrics menus, the widget and the dashboards are views and stay in the app.

The app still reads these files at their old paths in its shared tree:
`common/metrics/engine/`, `common/metrics/data/`, five
`common/ui/metrics_*.js` scripts and each driver's `metrics/engine/` and
`metrics/adapters/` are generated mounts of this package
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it. The
Lua files keep their first-line header and their module names
(`metrics.engine.<name>`) because they run from the mount: a require resolves
through the shared tree as before, so the move renamed no module. A
package-relative name is needed only once a later step removes the mount.

## Public API

A page imports `src/web/index.js` (the live speed, the sessions, the recorder);
it is what npm receives. For the drivers the entry is `src/common/metrics.lua` (`metrics.engine.metrics`), the
pure typing-speed and n-gram functions. The other modules of `src/common/`
are required by name the same way (`metrics.engine.capture.*`,
`metrics.engine.privacy.*`, `metrics.engine.wpm.*`…). None of them makes an
OS call: a driver hands its file reader, path resolver and time zone in
(`wpm_widget_model.load`, `wpm.typing_keys.native_index`, `local_time`,
`maintenance`), which `npm run test:metrics-shared-purity` enforces. The
scripts of `src/web/` define the dashboard helpers' globals
(`metrics_calendar.js`, `metrics_freshness.js`…).

`metrics_hotstrings.js` ranks hotstrings and families and measures the habit of
using them. The typing dashboard draws the habit from the daily totals it
already holds. The rankings name triggers, which are user text, so the page
asks for them apart: action `hotstring_usage` with `request_id`, `start_date`,
`end_date` and `apps`, sent only while the card is on screen. The host answers
`window.receive_hotstring_usage(usage, request_id)`, with `null` when it could
not read its store:

```json
{
	"rows": [{ "trigger": "ct★", "family": "magickey", "uses": 12, "saved_chars": 72 }],
	"unreadable": 0,
	"locked": false,
	"incomplete": false
}
```

`unreadable` counts the uses whose trigger the vault could not open, `locked`
says the vault is locked on this computer, `incomplete` that a query failed.
The answer never joins the range payload, which macOS and Windows save in clear
so the next window opens at once. The rules live in
`src/common/view/hotstring_usage.lua` (open each row, count, page by page) and
`src/common/privacy/hotstring_family.lua`: `events_hotstring.h_type` stays in
clear, so it holds a shipped family's name and nothing else, `personal` for a
group the user made and `extensions` for a pack's. Windows runs twins of both
and replays the same vectors (`corpus/metrics/hotstring_usage_vectors.json`).

The engine still requires these modules of the app's shared tree, an explicit
dependency until they get a home of their own (the services and core
batches):

- `core.fs.engine.native_path` (path text)
- `core.fs.engine.sqlite.literal` and `core.fs.engine.sqlite.event_id_policy`
- `core.text.engine.json`, `core.text.engine.toml_codec`,
  `core.text.engine.table_util` and `core.text.engine.unicode_case`
- `settings.engine.keys` and `settings.engine.value_check`

## Data

- `catalog/common/db/`: `schema.sql`, `media_schema.sql`, `purge_schema.sql`,
  `migrations/` and `queries.sql`, the named keystats queries every driver
  runs.
- `catalog/common/ledger_rows.json`: the ledger row rule (when a typing row
  closes, which keystroke metadata it keeps), generated by
  `tools/codegen/metrics/codegen-ledger-rows.cjs` into
  `_generated/journal/row_format_data.lua` and the Windows driver's
  `_generated/ledger_rows.ahk`; `src/common/journal/row_format.lua` applies it.
- `catalog/common/vault.json`: the constants of the encrypted vault, of the
  statistics transfer file and of the statistics copy, generated by
  `tools/codegen/metrics/codegen-metrics-vault.cjs` into
  `_generated/privacy/vault_data.lua` and the Windows driver's
  `_generated/metrics_vault.ahk`.
- `catalog/common/app_categories.json`: the categories of an application and the
  macOS types filed under each, after Apple's list.
  `tools/codegen/metrics/codegen-app-categories.cjs` writes
  `_generated/view/app_categories.lua` and `_generated/web/metrics_app_categories.js`.
- `catalog/common/hotstring_families.json`: the hotstring families and the text
  naming each, generated with the shipped catalog's language packs by
  `tools/codegen/hotstrings/codegen-hotstring-families.cjs` into
  `_generated/privacy/hotstring_family_data.lua`,
  `_generated/web/metrics_hotstring_families.js` and the Windows driver's
  `_generated/hotstring_families.ahk`. A shipped category without a family stops
  the build.
- `catalog/common/keystats_tokens.json` and `keystats_roi_lowercase.json`: the
  n-gram markers and the trigger lowercasing profile the codegens project.
- `catalog/common/wpm_widget/constants.toml`: the typing-speed widget's canon
  (its README explains each section).
- `schema/metrics_manifest_contract.json` and `schema/studio_ngrams.json`: the
  dashboard manifest contract and the layout editor's « My typing » payload.
- `_generated/`: `queries.lua`, `privacy/tokens_data.lua`, `privacy/roi_case.lua`,
  `privacy/roi_policy_core.lua`, `view/studio_ngrams_contract.lua` and the app
  category aliases (JSON, and `web/` for the dashboards' script), written by
  `npm run gen`.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:metrics-shared-purity
```

The engine's behavior is tested by the drivers that run it: the macOS and
Linux Lua suites (`lua tests/run.lua` in each driver folder), and the shared
cases of `tests/common/unit/` with those still under the app's
`common/tests/` (`lua/metrics/`, `corpus/keystats/`), which the three drivers
replay. They
need Lua 5.4 or LuaJIT, and the SQLite command-line tool for the store tests.

## How to add…

- A shared metrics module: add it under `src/common/`, keep it pure (take any
  file, clock or zone from the caller), then run `npm run gen`.
- A named query: add it to `catalog/common/db/queries.sql`, then run
  `npm run gen` (it rewrites `_generated/queries.lua` and the Windows table).
- A column or table: change `catalog/common/db/schema.sql` and add a
  migration under `catalog/common/db/migrations/`.
- A dashboard helper script: add it under `src/web/` and declare its
  single-file mount in manifest/paths.json `mounts`.

## Web recorder

The website's emulation records what a visitor types with the same metrics a
driver captures, so a simulated session shows the speed, the corrections and
the layout analysis the app would show. Four ES modules under `src/web/`,
pure (no DOM, no clock, no storage), fed events with the caller's
timestamps:

- `recorder.js`: `createRecorder({ wpm, ngramsFromText, timings, geometry })`.
- `page_text.js`: `createPageText(ngramsFromText)`, the text on the page and its
  n-gram tables.
- `live_wpm.js`: `createLiveWpm(timings, wpm)`, the port of
  `src/common/wpm/live_wpm.lua` (record, retract, the readout).
- `session_events.js`: `createSessionTracker(timings)`, the port of
  `src/common/system/session_events.lua`.

The recorder reuses, never restates:

- `wpm`: the metrics canon `METRICS_WPM` of `src/web/metrics_wpm.js`, a
  classic script. A page loads it with a `<script>` tag before its module
  and passes `globalThis.METRICS_WPM`; the tests load it in a vm context, as
  `test-metrics-wpm-canon.cjs` does.
- `ngramsFromText`: the analyzer's counter, `LAYOUT_ANALYSIS.ngramsFromText`
  (`@ergopti/analyzer`, also a classic script loaded after its
  `_generated/analysis_data.js`). The recorder keeps the page text and
  delegates every count to it.
- `timings`: `RECORDER_TIMINGS` of `_generated/web/recorder_timings.js`, the
  `[keystats]` timings of `common/core/timing/data/constants.toml` written by
  `node tools/build/gen-metrics-web-recorder-timings.cjs`.
- `geometry`: the keyviz geometry the page draws (`getGeometry('iso')`…);
  each key's `hand` and `finger` give the per-finger counts.

```js
import { getGeometry } from '@ergopti/keyviz';
import { createRecorder } from './src/web/recorder.js';
import { RECORDER_TIMINGS } from './_generated/web/recorder_timings.js';

const recorder = createRecorder({
	wpm: globalThis.METRICS_WPM,
	ngramsFromText: globalThis.LAYOUT_ANALYSIS.ngramsFromText,
	timings: RECORDER_TIMINGS,
	geometry: getGeometry('iso')
});
recorder.record({ kind: 'char', code: 'KeyD', text: 'd', at: event.timeStamp });
recorder.record({ kind: 'backspace', code: 'Backspace', at: later });
recorder.record({ kind: 'hotstring', code: null, text: replacement, deletes: 3, at: later });
recorder.record({ kind: 'repeat', code: 'KeyQ', text: 'l', at: later });
recorder.tick(now); // as a driver's idle watcher, for the session events
const report = LAYOUT_ANALYSIS.analyse(layout, recorder.ngrams());
```

An event is `{ kind, at, code, text, deletes }`: `kind` is `char` (a key
that typed `text`, empty for a pending dead key), `backspace` (erases one
character), `hotstring` (the driver's output `text` after erasing `deletes`
characters, `code` null) or `repeat` (the repeat key typing `text`); `code`
is the physical `KeyboardEvent.code`, `at` milliseconds that never go back.
Anything else throws.

What it returns:

- `text()`: the page text, corrections and expansions applied.
- `ngrams()`: `{ chars, bigrams, trigrams, breaks }` of the page text, the
  shape `analyse()` takes and the store's « final » tables mean. A pause of
  `max_keystroke_delay_ms` or more cuts the chain, as `walker.lua` does.
- `liveWpm(at)`: the readout of the WPM widget (produced text over the
  sliding window, 0 after `wpm_idle_reset_ms`).
- `summary()`: `keystrokes`, `typedChars`, `backspaces`, `erasedChars`,
  `perKey`, `perFinger` (`"left.index"`…), `unplaced` (codes off the board),
  `hotstrings` `{ uses, chars, erased, savedChars }` (`savedChars` is
  `events_hotstring.net_saved_chars`: output less trigger), `repeats`
  `{ uses, chars, savedKeystrokes }`, and `wpm`, a typing entry's speed: the
  keys that typed or erased text over their delays, each capped at
  `max_keystroke_delay_ms` (Linux `keystats.lua`, macOS `log_manager.lua`).
- `sessionEvents()`: `session_start`, `idle_start`, `idle_end`,
  `session_end` with their `at` and `duration_ms`, as `events_session`
  stores them.

The tests (`node --test "packages/services/metrics/tests/web/unit/*.test.js"`)
replay the shared corpora `corpus/keystats/wpm_vectors.json`,
`corpus/keystats/session_events_vectors.json` and
`corpus/metrics/live_wpm_produced_text_vectors.json`, and check that a French
corpus typed with typos, corrections and a hotstring scores in `analyse()`
exactly as the analyzer's own count of the final text.

### What the browser cannot run

- App-use capture: the focused application, its window titles, app switches
  and categories come from the OS. A simulation shows one application (the
  page) and no switch.
- Per-application statistics: every count belongs to that one application.
- The keystats SQLite store: no rows, journals, flushes, migrations,
  maintenance, Export or Purge. The summary is the data a store row would
  hold; the dashboards' history views need a store.
- Persistence across sessions: the recorder lives as long as the page; a
  reload starts a fresh run. A simulation shows the current run only, never a
  history.
- The walker's day tables (hourly activity, bursts, streaks, error cascades,
  the n-gram families beyond trigrams, the privacy of private windows and
  trigger ROI): the recorder keeps what a live run shows.
- Pointer input: the session tracker takes it, but the emulation feeds key
  presses only, so pointer activity neither keeps a session alive nor ends an
  idle span.
- OS timing: the browser's event times stand in for the driver's monotonic
  clock, and key repeat, input latency and the widget's burst visibility
  (`wpm/activity.lua`) belong to the OS and the widget.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[WhatPulse](https://whatpulse.org/)**, compared with WhatPulse 7.0.2 on 2026-12-21 (Windows, macOS, Linux; proprietary, free plan; Premium tier (price not stated)).

<!-- competitors:end -->
