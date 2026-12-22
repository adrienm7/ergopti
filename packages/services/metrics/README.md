<!-- packages/services/metrics/README.md -->

# @ergopti/metrics

The metrics engine the drivers share: typing and app-use capture, the
keystats store's SQL and queries, privacy, WPM and the dashboard helpers.

## Purpose

The macOS and Linux apps record what the user types and which apps they use
into one local keystats store, and show it in the metrics dashboards and the
typing-speed widget. This package holds what the drivers share for that: the
pure Lua engine (capture, aggregation, privacy, the walker, WPM), the SQL
schema and named queries every driver runs, the token and contract data, and
the small scripts the dashboards load. Each driver keeps its own engine for
what touches its system (`<os>/metrics/` in the app); the Windows app has its
own AutoHotkey engine and reads only this package's SQL, data and scripts.

The app still reads these files at their old paths in its shared tree:
`_shared/metrics/engine/`, `_shared/metrics/data/` and five
`_shared/ui/metrics_*.js` scripts are generated mounts of this package
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it. The
Lua files keep their first-line header and their module names
(`metrics.engine.<name>`) because they run from the mount: a require resolves
through the shared tree as before, so the move renamed no module. A
package-relative name is needed only once a later step removes the mount.

## Public API

The public entry is `src/common/metrics.lua` (`metrics.engine.metrics`), the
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
already holds. It draws the rankings only from `hotstring_usage`, an optional
field of the range payload the host answers (`receive_range_data`):

```json
[{ "trigger": "ct★", "family": "French", "uses": 12, "saved_chars": 72 }]
```

The host cuts the rows to the requested dates and applications, never sends a
private hotstring, and names the family in the interface language. No driver
sends the field yet: the triggers are user text, so the reader waits for the
encrypted metrics vault. Without the field the rankings stay hidden.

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

The engine's behaviour is tested by the drivers that run it: the macOS and
Linux Lua suites (`lua tests/run.lua` in each driver folder), and the shared
contracts and corpora still under the app's `_shared/tests/` (`lua/metrics/`,
`corpus/keystats/`, `corpus/metrics/`), which the three drivers replay. They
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

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[WhatPulse](https://whatpulse.org/)**, compared with WhatPulse 7.0.2 on 2026-12-21 (Windows, macOS, Linux; proprietary, free plan; Premium tier (price not stated)).

<!-- competitors:end -->
