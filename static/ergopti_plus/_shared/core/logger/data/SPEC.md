# Ergopti+ — Logger Specification (cross-driver)

This document is the **single source of truth** for the logger contract shared by
**all three** drivers. `windows/core/logger/engine/logger.ahk`,
`macos/core/logger/engine/logger.lua` and `_shared/core/logger/engine/init.lua` MUST conform to every behaviour described here.
Divergences are listed explicitly in
[§ Driver-specific extensions](#driver-specific-extensions) and are intentional.

> Note on the third implementation: `_shared/core/logger/engine/init.lua` is the
> platform-neutral core (levels, formatter, ring buffer, level filter,
> suppression) and is designed to be extended by injecting an output sink via
> `M.set_sink()`. The **Linux** driver runs it via `core/logger/engine/shim.lua` and the
> **macOS** driver via `core/logger/engine/logger.lua`; Windows mirrors the same contract in
> `windows/core/logger/engine/logger.ahk`.

---

## 1. The 8 Variants

The logger exposes exactly **8 variants** organised on two axes:
_importance_ (DEBUG vs INFO vs WARNING vs ERROR) and
_lifecycle role_ (misc, start, end).

| Variant   | Axis    | Role            | Severity | Colour (guidance) |
| --------- | ------- | --------------- | -------- | ----------------- |
| `debug`   | DEBUG   | misc            | 10       | grey              |
| `trace`   | DEBUG   | lifecycle start | 10       | dim cyan          |
| `done`    | DEBUG   | lifecycle end   | 10       | dim green         |
| `info`    | INFO    | misc            | 20       | near-black        |
| `start`   | INFO    | lifecycle start | 20       | bright cyan       |
| `success` | INFO    | lifecycle end   | 20       | bright green      |
| `warn`    | WARNING | misc            | 30       | orange            |
| `error`   | ERROR   | misc            | 40       | red               |

### 1.1 When to use each

- **`debug`** — verbose detail: setter calls, state snapshots, per-keystroke events,
  anything fired at high frequency.
- **`trace`** — start of a **routine internal operation** at debug granularity
  (e.g. arming a debounce timer). Always paired with `done`.
- **`done`** — successful end of a routine internal operation. Always paired with `trace`.
- **`info`** — general status worth knowing: config loaded, feature toggled, model changed.
- **`start`** — start of a **significant action** at INFO level (e.g. init, HTTP request,
  user-triggered operation). Always paired with `success`.
- **`success`** — successful completion of a significant action. Always paired with `start`.
- **`warn`** — unexpected condition the code can recover from; must be investigated.
- **`error`** — unrecoverable failure; execution should stop or degrade gracefully.

### 1.2 Lifecycle pairing rule

Lifecycle variants MUST come in pairs. A `start` without a following `success` in the
logs immediately signals a silent failure. Same for `trace`/`done`.

```
# Correct — matched pair at INFO level
start  "Initialising LLM bridge…"
success "LLM bridge initialised (4 mappings)."

# Correct — matched pair at DEBUG level
trace  "Inactivity timer started (0.300s)."
done   "Inactivity timer stopped."
```

---

## 2. Calling Convention

### 2.1 AHK

```ahk
LoggerDebug(Tag,   Msg, Args*)
LoggerTrace(Tag,   Msg, Args*)
LoggerDone(Tag,    Msg, Args*)
LoggerInfo(Tag,    Msg, Args*)
LoggerStart(Tag,   Msg, Args*)
LoggerSuccess(Tag, Msg, Args*)
LoggerWarn(Tag,    Msg, Args*)
LoggerError(Tag,   Msg, Args*)
```

- `Tag` — caller-supplied module tag string, e.g. `"TapHoldLoader"`.
- `Msg` — format string using AHK `{N}` placeholders (e.g. `"Loaded {1} key(s)."`).
- `Args` — variadic arguments substituted into `Msg`.

Beside the eight variants, `LoggerEvidence(Tag, Msg, Args*)` writes an evidence
record that is never collapsed or deduplicated (§ 4.3).

### 2.2 Hammerspoon / Lua

```lua
Logger.debug(module_name,   msg, ...)
Logger.trace(module_name,   msg, ...)
Logger.done(module_name,    msg, ...)
Logger.info(module_name,    msg, ...)
Logger.start(module_name,   msg, ...)
Logger.success(module_name, msg, ...)
Logger.warn(module_name,    msg, ...)
Logger.error(module_name,   msg, ...)
```

- `module_name` — caller-supplied module tag string, e.g. `"menu_llm"`.
- `msg` — format string using Lua `string.format` `%` syntax
  (e.g. `"Loaded %d key(s)."` ).
- `...` — variadic arguments substituted into `msg`.

Beside the eight variants, `Logger.evidence(module_name, msg, ...)` writes an
evidence record that is never collapsed or deduplicated (§ 4.3).

---

## 3. Log Line Format

Every emitted line MUST follow this structure:

```
TIMESTAMP [LEVEL] [MODULE] message_body
```

### 3.1 Timestamp

```
YYYY-MM-DD HH:MM:SS:mmm
```

- ISO 8601 date, 24-hour time, **milliseconds zero-padded to 3 digits**.
- Separator between seconds and milliseconds is `:` (colon), not `.` (dot).

Examples:

```
2026-05-26 14:32:15:042
2026-05-26 08:00:00:000
```

### 3.2 Level label

The level label is the variant name in **UPPER CASE**, enclosed in square brackets.

```
[DEBUG] [TRACE] [DONE] [INFO] [START] [SUCCESS] [WARNING] [ERROR]
```

Note: the `warn` variant emits `[WARNING]` (not `[WARN]`).

### 3.3 Module tag

The caller-supplied tag is wrapped in square brackets verbatim.

```
[TapHoldLoader]
[menu_llm]
```

### 3.4 Format failure

A format error never costs the line and never passes for a normal one: the
body is the unformatted template followed by
`  [!! log format failed: <error> — N arg(s) not substituted]`. The
`format_failure` cases of `parity_vectors.json` pin it on the three drivers.

### 3.5 Full example lines

```
2026-05-26 14:32:15:042 [INFO] [TapHoldLoader] Tap-hold config loaded (8 key(s), 2 layer(s)).
2026-05-26 14:32:15:043 [START] [menu_llm] Initialising LLM bridge…
2026-05-26 14:32:15:044 [SUCCESS] [menu_llm] LLM bridge initialised (4 mappings).
2026-05-26 14:32:15:045 [WARNING] [gestures] Probe timed out — retry 1/3.
2026-05-26 14:32:15:046 [ERROR] [karabiner] Config write failed: permission denied.
```

---

## 4. Severity Filtering

The logger MUST expose a configurable minimum severity level. Lines below the
active level are discarded and never written to any output.

| Numeric level | Covers variants                                          |
| ------------- | -------------------------------------------------------- |
| 10            | DEBUG, TRACE, DONE, INFO, START, SUCCESS, WARNING, ERROR |
| 20            | INFO, START, SUCCESS, WARNING, ERROR                     |
| 30            | WARNING, ERROR                                           |
| 40            | ERROR only                                               |

String aliases accepted by `set_level()`:
`"debug"` → 10, `"info"` → 20, `"warning"` → 30, `"error"` → 40, and every
variant name (`"trace"` → 10, `"success"` → 20…), in any case. An unknown name
raises; it never selects a level silently.

Default level of the shared core: **10** (all variants active). Each driver
then applies the stored `script.log_level` through one rule: the threshold of
its declared name (the eight of the manifest, matched without case), or the
manifest default (INFO) with a warning when the value is no declared name.
Windows resolves it in `LoggerResolveLevel`, macOS and Linux in
`_shared/core/logger/engine/level_setting.lua`; the `level_setting` cases of
`_shared/tests/corpus/logger/parity_vectors.json` hold the three to it.

The menus set the level through one switch, Debug > « Detailed log »
(maintainer, 2026-11-24), over the same `script.log_level` value: it reads
ticked when the stored level's threshold lets through more than the default's
(DEBUG, TRACE, DONE), and a click stores the default when ticked, else DEBUG.
Any other declared value stays valid in `config.toml` and reads unticked.
Windows owns it in `LoggerIsDetailed` and `LoggerDetailedToggleTarget`, macOS
and Linux in `level_setting.lua` (`is_detailed`, `detailed_toggle_target`);
the `detailed_log` cases of `parity_vectors.json` hold the three to it.

A line that passes the filter can still be withheld by one of the two
suppression layers below. Both are implemented once in the shared Lua core
(macOS and Linux) and mirrored in `windows/core/logger/engine/logger.ahk`, and both are
pinned by `_shared/tests/corpus/logger/behaviour_vectors.json`, whose `dedup`
and `repeat` sections all three driver suites replay.

### 4.1 Consecutive-line deduplication

- Always on. The key is everything after the timestamp:
  `[LEVEL] [MODULE] body`.
- A line whose key equals the previous accepted line's, within
  `dedup_window_ms` (5000, `_shared/core/timing/data/constants.toml [logger]`)
  of that line, is not emitted; it is counted.
- The next accepted line first emits
  `[LEVEL] [logger] ↑ N identical line(s) suppressed` at the suppressed variant.
- A terminal flush (exit, reload) emits that summary for a streak still open.

### 4.2 Repeat collapsing

The consecutive dedup cannot see a line that recurs every 30 s with other lines
in between, or one whose arguments change. Repeat collapsing does.

- **Arming.** Disarmed until the driver's logger boot arms it, exactly once; a
  second arming is refused. A test process that never boots a driver therefore
  sees no collapsing. The owners are listed at the end of this section.
- **Key.** Variant + module + text. The text is the **unformatted template** for
  `debug` and `info`, so a counter in the arguments cannot defeat the key, and
  the **formatted body** for `warn` and `error`, so every distinct failure is
  still recorded once. `trace`, `done`, `start` and `success` are never
  collapsed: both halves of a lifecycle pair (§ 1.2) always stay visible.
- **Transitions.** Lines sharing a template share one streak whatever their
  arguments. A `debug` or `info` line whose arguments are the news (a state
  change, a recovery) is therefore passed already formatted, so its text is its
  key and each distinct change is written when it happens.
- **Order.** Only lines that § 4.1 let through reach this layer, so a burst is
  reported once, by the dedup summary.
- **Streaks.** The first occurrence is emitted and opens a streak. Later
  occurrences within `repeat_window_ms` (600000) of that first one are withheld:
  counted, with the first and last withheld timestamps and the last formatted
  body recorded. A withheld line reaches no sink and no ring buffer.
- **Closing.** A streak closes when its window has elapsed (checked on every
  emission and on the driver's periodic flush tick), when the calendar date of
  the current timestamp differs from the streak's (every streak closes), when it
  is the least recently used of `repeat_streak_capacity` (64) live streaks and a
  new one needs room, or on a terminal flush, which closes the § 4.1 streak
  first. The next occurrence after a close is emitted and opens a new streak.
- **Summary.** A closed streak that withheld at least one line emits one line at
  its own variant and under its own module, so a collapsed warning still reaches
  the errors-only file:

  ```
  TIMESTAMP [LEVEL] [module] ↑ "<text>" repeated N more time(s) between <first> and <last>[ (last: <body>)].
  ```

  The `(last: …)` clause appears only when the last formatted body differs from
  the key text. Streaks closed together are summarised in the order they opened.

- **Owners.** Each driver arms the layer once, runs the periodic flush on a
  timer that is never the input path, and runs the terminal flush at exit and
  reload:
  - AHK: armed in `LoggerInit`'s one-time block; periodic flush in
    `_LoggerFlush` on its `LOGGER_FLUSH_INTERVAL_MS` timer; terminal flush in
    `_LoggerOnExitFlush`.
  - macOS: armed by `Logger.enable_repeat_collapsing(TimerScheduler)` in
    `init.lua` once the native sink is committed, with a TimerScheduler tick at
    `[logger] flush_interval_ms`; terminal flush in
    `Logger.begin_async_sink_shutdown()`.
  - Linux: armed by `infra/logger_sink.install()`; periodic flush in the
    daemon's periodic callback; terminal flush on the daemon's exit and crash
    paths.

### 4.3 Evidence records

Both layers above assume that a repeated line is noise. A result line of a
field check or a diagnostics probe is the opposite: the maintainer is asked to
send it back, a check writes several records through one template that differ
only by arguments, and the same check may run again a minute later. Folded by
§ 4.2 they would reach the screen and never the file.

- **API.** One entry point per language, next to the eight variants and not a
  ninth one:

  ```
  AHK:      LoggerEvidence(Tag, Msg, Args*)
  Lua:      Logger.evidence(module_name, msg, ...)
  ```

  The shared core owns it (`M.evidence`); the macOS logger and `logger.shim`
  expose it; Windows mirrors it.

- **Rendering.** An INFO line: severity 20, label `[INFO]`, sink variant
  `info`. It is filtered by the level threshold exactly like `info`, and it
  reaches the same files and ring buffer.
- **Exemption.** It is never withheld by § 4.1 (not even when identical to the
  previous line) and never opens or joins a § 4.2 streak. It is accepted like
  any other line, so it closes an open § 4.1 streak first; the lines around it
  keep collapsing as before, and an `info` line sharing its template still
  opens its own streak.
- **Scope.** Only the data a person is asked to send back. It is not a
  lifecycle half (the `start`/`success` pair around a check stays as it is),
  not a way to bypass collapsing for ordinary status lines, and a producer
  that logs the same result in a loop must not use it.
- **Pinned by** the `evidence_*` and `ordinary_lines_sharing_a_template_with_evidence_still_collapse`
  cases of the `repeat` section of
  `_shared/tests/corpus/logger/behaviour_vectors.json` (variant name
  `evidence`, expected sink variant `info`), replayed by all three drivers.

---

## 5. Ring Buffer

- Fixed capacity: **200 entries**.
- Implemented as a circular array (head pointer, O(1) push, O(n) snapshot).
- Each entry stores the complete formatted line (string, post-substitution).
- On overflow, the oldest entry is silently overwritten.
- A `ring_buffer_snapshot()` / `LoggerRingBufferSnapshot()` function returns
  the entries in chronological order as a flat list.

### 5.1 Session issue counters

Every driver counts the `WARNING` and `ERROR` lines it emits for the whole
session and keeps the last `ERROR` line (the complete formatted line), apart
from the ring: DEBUG output evicts the ring within minutes, and the diagnostic
window's counters and "Last recorded error" must not forget a problem that
early. A line swallowed by the dedup window is not counted. The Lua core
exposes `session_issues()` → `{ warn_count, err_count, last_error }`; the AHK
logger feeds `HealthCheck_RecordWarn()` / `HealthCheck_RecordError(Line)`.

### 5.3 Log-volume counters

Every driver counts, for the whole session, the lines it wrote per level and the
lines that never were: `debug` (DEBUG, TRACE, DONE), `info` (INFO, START,
SUCCESS and evidence records), `warn`, `error`; `dropped` (removed by the
severity threshold), `suppressed` (swallowed by the consecutive dedup, § 4.1)
and `collapsed` (withheld by the repeat collapser, § 4.2). A summary line
counts as a written line of its level, so the figures describe the log a user
can open. The Lua core exposes `volume()` (totals), `volume_interval()` (what
was counted since the previous call, totals untouched), `volume_text(counters)`
(`debug=N info=N warn=N error=N dropped=N suppressed=N collapsed=N`),
`note_dropped()` (for a driver that filters before the core) and
`reset_volume()` (tests).

The figures travel in the evidence record each driver already writes once per
interval: macOS appends `Log volume over N s: ...` to the `Memory snapshot`
record of `phase_stats`, Linux appends `| log: ...` to the `PerfCounters`
interval record, Windows appends `Log volume over N s: ...` to the `Process
state` record of `Perf`; the AHK logger counts in `_LoggerEmitBody`, its summary
emitters and the level wrappers' fast path (`LoggerVolume`, `LoggerVolumeInterval`,
`LoggerVolumeText`, `LoggerResetVolume`).
Contract: `_shared/tests/lua/core/logger_volume_contract.lua`.

### 5.2 Error window hook

Every emitted `ERROR` line is also handed to the driver's error window with its
module, its formatted message and its **unformatted template** (the message
before its arguments): the window keys an error by module and template, so
arguments cannot make one fault look like many
(`_shared/diagnostics/data/error_policy.json`). A line swallowed by the dedup
window is not handed over. The hook may run inside the keyboard hook, so it
only decides and arms a timer; it never logs. AHK: `_LoggerEmit` calls
`ErrorDialog_OnError(Tag, Template, Body, Stamp)`. Hammerspoon: the handler of
`set_error_notification_handler()` receives `(module, message, template)`
after the line's native ACK. Linux: the daemon installs the shared core's
`set_error_observer(fn(module, template, body))`.

---

## 6. Log Files

### 6.1 Main log

| Property       | Value                                                         |
| -------------- | ------------------------------------------------------------- |
| Filename       | `ErgoptiPlus_YYYY-MM-DD.log`                                  |
| Encoding       | UTF-8                                                         |
| Line endings   | Platform-native (CRLF on Windows / LF on macOS)               |
| Rotation       | Daily — a new file is created when the calendar day changes   |
| Retention      | Files older than **14 days** are deleted on the next rotation |
| Purge strategy | Based on date in filename, not file modification time         |
| Cutoff         | A file dated before today minus 14 calendar days, any hour    |

The logs folder, the file-name prefixes and the crash-reports subfolder are
declared once in [`paths/app_dirs.toml`](../../fs/data/paths/app_dirs.toml) and generated
for every driver; each driver has one resolver that consumers ask at call time
(`Logger.logs_dir()` / `today_log_path()` / `today_errors_path()` /
`crash_reports_dir()` on macOS, `LoggerLogsDir()` and its siblings on Windows,
`logger_sink.log_dir()` and its siblings on Linux).

Default logs folder:

- macOS: `~/Library/Logs/Ergoptia/` (also holds the launcher's `launcher.log`)
- Windows: `%LOCALAPPDATA%\Ergoptia\logs\`
- Linux: `${XDG_STATE_HOME:-~/.local/state}/ergoptia/logs/`

`LogsDirPath` (paths.toml on macOS and Windows, bootstrap storage on Linux)
moves the folder; a folder that is neither the default nor named after the OS
folder name of `app_dirs.toml` (`Ergopti`, `ergopti` on Linux) gets that
subfolder, so retention never deletes in a folder the user merely picked. Every resolver names the folder the lines
actually reach, never a saved override the sink has not moved to yet: a new
`LogsDirPath` takes effect with the next session on macOS (the native worker
refuses a folder change inside a session) and on Windows (the paths editor
reloads), and at once on Linux, whose paths editor moves the running sink
because its reload does not restart the daemon. Crash reports go to
`<logs>/crash_reports/`; metrics stay in the configuration folder. What is
written before paths.toml is read stays in the default folder whatever
`LogsDirPath` says: the macOS boot fallback log, `launcher.log` and the fatal
report, and `bootstrap.log` on Windows (a yielding second instance, a refused
configuration transition) and on Linux (a refused session lock, a refused privacy
admission, a second start that yielded). The file name is declared once in
`paths/app_dirs.toml`; on Linux it only ever carries the closed messages of
`core/logger/engine/bootstrap_log.lua`, because the privacy policy is not loaded yet.

### 6.2 One log file, one export archive

Every line goes to the daily log and nowhere else, apart from the
WARNING/ERROR mirror `ErgoptiPlus_errors_YYYY-MM-DD.log`, which the health
check's recent issues, the error dialog and « Open today's errors file » read.
The topical sub-files every driver used to fan lines out to were retired on
2026-11-25 (§ 7): testers had to send dozens of files when the daily log already
held every line.

« Export the logs (zip) » in the Debug menu hands a tester the one file to send:
the daily logs and errors mirrors of the last `days` days, the files written
before the logger can start (`bootstrap.log`; on macOS the launcher's
`launcher.log`, fatal report and reload breadcrumb) and the crash reports, each
copied through the field report's privacy rules. The selection, the archive
name and the scrub rules are declared once in
[`log_export.toml`](./log_export.toml) and replayed by every driver against
[`log_export_vectors.json`](../../../tests/corpus/logger/log_export_vectors.json).

### 6.3 Write strategy

- Windows buffers lines and appends them on its `flush_interval_ms` tick
  (500 ms); an `ERROR` line forces an immediate durable flush, a `WARNING`
  waits for the tick. Linux writes and flushes every line. macOS hands every
  line to the native worker, which acknowledges each batch once written.
- A refused write is never silent. Windows keeps the refused lines queued and
  retries them on its tick, reporting what its queue cap dropped; Linux retires
  the refused file, reopens it with the first line after `flush_interval_ms`,
  and writes how many lines it missed first; the shared core reports the lines
  a raising sink lost in a `[WARNING] [logger]` line after the next accepted
  one (the `sink_failure` cases of `parity_vectors.json`).
- The file handle is kept open for the process lifetime to minimise I/O overhead.

---

## 7. Retired Sub-files

Until 2026-11-25 each driver also appended a matching line to a topical file
(`ErgoptiPlus_hotstrings.log`, `ErgoptiPlus_llm.log`, …), routed by a table
generated from `sub_files.toml`. Every such line was a copy of a daily-log line,
so nothing was lost when the fan-out was removed. The old file names are
declared once as `[logs.files] retired_topical_logs` in
[`paths/app_dirs.toml`](../../fs/data/paths/app_dirs.toml): each driver's
retention sweep (and the macOS native worker's) deletes a regular file of
exactly one of those names directly in the logs folder, and nothing else, so an
upgraded install loses its old sub-files on the first start. `karabiner_kc.log`
in the macOS metrics folder is the Karabiner key-count ledger, not a log, and is
not affected.

---

## 8. Message Punctuation Rules

Log messages MUST follow these punctuation conventions:

- **In-progress / starting:** end with `…` (ellipsis) — `"Loading model…"`
- **Completed / asserted:** end with `.` (full stop) — `"Model loaded successfully."`
- **Lifecycle `start`/`trace`:** always end with `…`
- **Lifecycle `success`/`done`:** always end with `.`
- **Inline comments in code:** MUST NOT end with a full stop.

---

## 9. Initialisation

### 9.1 AHK

```ahk
LoggerInit()
```

Called once at driver startup. Reads the configured log directory from the
global path variables, sets up the flush timer, and purges old log files.

### 9.2 Hammerspoon / Lua

```lua
Logger.init_log_path(config_dir, max_age_days)
Logger.set_level(level)                         -- optional, default = 10
Logger.set_error_notification_handler(fn)       -- optional, fn(module, message, template)
```

Called during the `init.lua` boot sequence.

---

## 10. Driver-specific Extensions

These features exist in one driver only and are **not** part of the shared
contract. Both drivers are free to keep or remove them independently.

| Feature                      | AHK | HS  | Notes                                                               |
| ---------------------------- | --- | --- | ------------------------------------------------------------------- |
| Coloured console output      | ✗   | ✓   | `hs.console.printStyledText()` with per-variant RGB colour          |
| DEBUG-axis indentation       | ✗   | ✓   | 10-space prefix on DEBUG / TRACE / DONE lines in console            |
| Error notification callback  | ✗   | ✓   | Optional handler passed to `set_error_notification_handler()`       |
| Stall-tolerant ACK transport | ✗   | ✓   | Fatal after `stall_fatal_ms` without ACK; sheds DEBUG while stalled |
| Error window hook            | ✓   | ✓   | Every emitted ERROR reaches the error window (§ 5.2)                |
| `pcall` wrapper              | ✗   | ✓   | `Logger.pcall(module, fn, ...)` — wraps pcall with error logging    |
| `build` wrapper              | ✗   | ✓   | `Logger.build(module, label, fn, ctx)` — builder with error logging |

---

## 11. Test Vectors

[`test_vectors.json`](./test_vectors.json) contains pairs of
`(variant, module_name, raw_message, format_args)` → `expected_rendered_line`
that validate the line format produced by **both** loggers. The timestamp field
is replaced with the sentinel `"TIMESTAMP"` in expected lines so vectors are
time-independent.

Test-runner integration:

- **AHK**: `windows/tests/unit/core/logger/test_logger.ahk` includes a section that loads
  `test_vectors.json` via `JsonParse()` and asserts each expected line (with timestamp
  replaced).
- **HS**: `macos/tests/unit/core/logger/engine/test_logger.lua` does the same via `require("lib.json")`.
- **Linux**: `linux/tests/unit/core/logger/test_contract.lua` replays the vectors through the
  shared core, and `linux/tests/meta/corpus/test_corpus_logger_behaviour.lua` replays the behaviour corpus.

---

## 12. Boot Diagnostics and Runtime Events

### 12.1 Diagnostic snapshot

Once boot completes, every driver logs exactly one `INFO` line tagged
`[Diagnostics]` that summarises its environment. The field list, its order and
the rendering rules are data in
[`diagnostic_snapshot.json`](./diagnostic_snapshot.json), replayed by each
driver suite and pinned by `tools/test/test-diagnostic-snapshot-parity.cjs`:

```
… [INFO] [Diagnostics] Diagnostic snapshot (driver=windows version=local commit=3b924cd46 os="Windows 11 Home" … boot_ms=812).
```

- A missing value renders as `unknown`; a field is never dropped.
- Paths under the user's home render relative to `~`.
- The snapshot carries environment facts only: no typed text, trigger,
  replacement, clipboard content, window title, token or personal field.

### 12.2 Boot stages

Each driver splits its boot into named stages logged as a `start`/`success`
pair with the stage duration, then logs `Boot complete in N ms`. A stage whose
`success` never appears names the step a silent boot death stopped in.

### 12.3 Runtime events

State changes that used to be invisible are logged at `info` unless they recur
per keystroke: feature toggles (identifier and new state), reload requests
(requester), suspend/resume, configuration-file reloads (file base names),
update-check results, webview open/close/load with durations. External process
exits are logged at `debug` with program name, status and duration, throttled
per program; the command line is never logged because it can carry user text.
Errors caught by `try`/`pcall` on non-hot paths are logged, never discarded.

---

## References

- AHK implementation: [`windows/core/logger/engine/logger.ahk`](../../../../windows/core/logger/engine/logger.ahk)
- HS implementation: [`macos/core/logger/engine/logger.lua`](../../../../macos/core/logger/engine/logger.lua)
- Linux sink: [`linux/core/logger/engine/sink.lua`](../../../../linux/core/logger/engine/sink.lua)
- Parity corpus: [`parity_vectors.json`](../../../tests/corpus/logger/parity_vectors.json)
- Log export archive: [`log_export.toml`](./log_export.toml)
- Test vectors: [`test_vectors.json`](./test_vectors.json)
