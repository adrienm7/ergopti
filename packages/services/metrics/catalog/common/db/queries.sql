-- common/metrics/data/db/queries.sql
--
-- ============================================================================
-- ERGOPTI METRICS — NAMED KEYSTATS QUERIES
--
-- Single source of truth for the keystats SQL that more than one driver runs.
-- tools/codegen/metrics/codegen-keystats-queries.cjs compiles this file into
-- `common/metrics/engine/queries.lua` (macOS and Linux) and
-- `windows/_generated/keystats_queries.ahk` (Windows); a driver renders a query
-- by name and never retypes its text.
--
-- Format: each query opens with `-- name: <family>.<query>` followed by
-- optional `-- doc:` lines and ends with the first line ending in `;`.
-- Placeholders:
--   {{where}}           the driver's filter clause, empty or " WHERE …";
--                       each driver keeps its own literal quoting.
--   {{s name}} {{i name}} {{r name}}
--                       a typed value slot of a write or keyed statement: a TEXT
--                       literal, an integer or a real, quoted by the generated renderer
--                       (sqlite.literal) from the raw value the driver passes.
--                       `{{s? name}}` and `{{i? name}}` render NULL for a missing
--                       value; every other slot refuses one. A real keeps 17
--                       significant digits.
--   {{merge <column>}}  at generation time, the expression that sums the stored
--                       JSON number map of <column> with the incoming one key by
--                       key (esrc_json, e_buckets_json, length_buckets_json).
--   {{text <expr>}}     a TEXT column. In-process engines (Hammerspoon, the
--                       AHK sqlite3.dll) read `<expr>` as is; the Linux CLI's
--                       JSON mode cuts raw TEXT at NUL, so its dialect selects
--                       `json_quote(<expr>) AS <name>_json` and decodes it.
--                       `<expr>` is a column, or `EXPR AS name`.
-- Census and parity findings: node tools/audit/keystats-sql-census.cjs.
-- ============================================================================


-- ============================================================================
-- 1. MANIFEST PROJECTION (one row per date and application, all devices)
-- ============================================================================

-- name: manifest.app_day
-- doc: Typing totals and the latest saved category of each application day.
SELECT date, {{text app}},
       SUM(chars) AS chars, SUM(pauses) AS pauses,
       SUM(time_ms) AS time_ms, SUM(think_time_ms) AS think_time_ms,
       SUM(hs_chars) AS hs_chars, SUM(llm_chars) AS llm_chars,
       SUM(hs_triggers) AS hs_triggers, SUM(llm_triggers) AS llm_triggers,
       SUM(hs_suggested) AS hs_suggested, SUM(llm_suggested) AS llm_suggested,
       SUM(hs_input_chars) AS hs_input_chars, SUM(llm_input_chars) AS llm_input_chars,
       SUM(app_time_ms) AS app_time_ms, {{text MAX(category) AS category}}
FROM agg_app_day{{where}}
GROUP BY date, app;

-- name: manifest.buckets
-- doc: Cumulative pause buckets behind the "ignore pauses longer than" control.
SELECT date, {{text app}}, bucket_ms,
       SUM(time_sum) AS time_sum, SUM(credited) AS credited,
       SUM(hs_input_time_sum) AS hs_in_t, SUM(hs_input_credited) AS hs_in_c,
       SUM(llm_input_time_sum) AS llm_in_t, SUM(llm_input_credited) AS llm_in_c
FROM agg_app_day_buckets{{where}}
GROUP BY date, app, bucket_ms;

-- name: manifest.burst
-- doc: Burst records. Grouped by the histogram blob as well, so each device's
-- doc: distinct blob is merged by the reader and identical blobs keep their
-- doc: multiplicity through source_rows.
SELECT date, {{text app}},
       SUM(count_total) AS count_total, MAX(max_cpm) AS max_cpm, MAX(max_chars) AS max_chars,
       SUM(inter_delay_count) AS inter_count, SUM(inter_delay_sum) AS inter_sum,
       SUM(inter_delay_sumsq) AS inter_sumsq, length_buckets_json, COUNT(*) AS source_rows
FROM agg_app_day_burst{{where}}
GROUP BY date, app, length_buckets_json;

-- name: manifest.session
-- doc: Session rows, one per device; the reader merges records and durations.
SELECT date, {{text app}}, count_total, longest_ms, longest_chars, total_active_ms, durations_json
FROM agg_app_day_session{{where}};

-- name: manifest.chars_class
-- doc: Character classes and the first and last minute typed, across devices.
SELECT date, {{text app}},
       SUM(letter) AS letter, SUM(digit) AS digit, SUM(punct) AS punct,
       SUM(space) AS space, SUM(other) AS other,
       MIN(first_typed_min) AS first_min, MAX(last_typed_min) AS last_min
FROM agg_app_day_chars_class{{where}}
GROUP BY date, app;

-- name: manifest.errors
-- doc: Corrections, cascades and recovery time.
SELECT date, {{text app}},
       SUM(bs_total) AS bs_total, SUM(cascade_count) AS cascade_count,
       MAX(cascade_max_len) AS cascade_max_len, SUM(recovery_sum_ms) AS recovery_sum,
       SUM(recovery_count) AS recovery_count
FROM agg_app_day_errors{{where}}
GROUP BY date, app;

-- name: manifest.ergo
-- doc: Streak records (MAX across devices), auto-repeat and focus latency.
SELECT date, {{text app}},
       MAX(same_finger_streak_max) AS f_max,
       MAX(same_hand_streak_max) AS h_max,
       SUM(auto_repeat_count) AS ar_count,
       SUM(focus_to_first_key_sum_ms) AS focus_sum,
       SUM(focus_to_first_key_count) AS focus_count
FROM agg_app_day_ergo{{where}}
GROUP BY date, app;

-- name: manifest.layouts
-- doc: Keystrokes per layout.
SELECT date, {{text app}}, {{text layout}}, SUM(count) AS count
FROM agg_app_day_layouts{{where}}
GROUP BY date, app, layout;

-- name: manifest.kc_hold
-- doc: Key hold durations per keycode; the longest hold is a MAX record.
SELECT date, {{text app}}, keycode,
       SUM(sum_ms) AS s, SUM(count) AS c, MAX(max_ms) AS mx,
       SUM(tap_count) AS t, SUM(hold_count) AS h
FROM agg_app_day_kc_hold{{where}}
GROUP BY date, app, keycode;

-- name: manifest.media_keys
-- doc: Semantic media key presses, labelled rather than given a position.
SELECT date, {{text app}}, media_id, SUM(c) AS c
FROM ngram_media_keys{{where}}
GROUP BY date, app, media_id;

-- name: manifest.media_hold
-- doc: Semantic media key holds.
SELECT date, {{text app}}, media_id, SUM(sum_ms) AS sum_ms, SUM(count) AS count,
       MAX(max_ms) AS max_ms, SUM(tap_count) AS tap_count, SUM(hold_count) AS hold_count
FROM agg_app_day_media_hold{{where}}
GROUP BY date, app, media_id;

-- name: manifest.titles
-- doc: Window titles with their keystroke count and focused time.
SELECT date, {{text app}}, {{text title}}, SUM(c) AS c, SUM(ms) AS ms
FROM agg_app_day_titles{{where}}
GROUP BY date, app, title;

-- name: manifest.hourly
-- doc: Hour-of-day activity; grouped by the error-bucket blob like bursts.
SELECT date, {{text app}}, hour,
       SUM(c) AS c, SUM(e) AS e, SUM(em) AS em, SUM(es) AS es,
       e_buckets_json, COUNT(*) AS source_rows
FROM agg_app_day_hourly{{where}}
GROUP BY date, app, hour, e_buckets_json;

-- name: manifest.hourly_min5
-- doc: Five-minute activity slots; grouped by the error-bucket blob.
SELECT date, {{text app}}, slot,
       SUM(c) AS c, SUM(e) AS e, SUM(es) AS es,
       e_buckets_json, COUNT(*) AS source_rows
FROM agg_app_day_hourly_min5{{where}}
GROUP BY date, app, slot, e_buckets_json;

-- name: manifest.switches_to
-- doc: Directed application switches under the source application. The source
-- doc: is aliased to `app` inside a subquery so the shared date and application
-- doc: filter applies to this differently keyed table too.
SELECT date, {{text app}}, {{text app_to}}, SUM(count) AS count
FROM (SELECT date, app_from AS app, app_to, count FROM agg_app_day_switches_to){{where}}
GROUP BY date, app, app_to;

-- name: manifest.system_day
-- doc: The machine's own day (no application). Battery extrema count only the
-- doc: rows that sampled the battery, so a device without one invents nothing.
SELECT date,
       COALESCE(SUM(wifi_changes), 0) AS wifi_changes,
       COALESCE(SUM(space_switches), 0) AS space_switches,
       COALESCE(SUM(battery_sum), 0) AS battery_sum,
       COALESCE(SUM(battery_count), 0) AS battery_count,
       COALESCE(SUM(audio_muted_ms), 0) AS audio_muted_ms,
       COALESCE(SUM(locked_ms), 0) AS locked_ms,
       COALESCE(SUM(sleep_ms), 0) AS sleep_ms,
       COALESCE(SUM(awake_ms), 0) AS awake_ms,
       COALESCE(SUM(passive_count), 0) AS passive_count,
       COALESCE(SUM(night_wake_count), 0) AS night_wake_count,
       MIN(CASE WHEN battery_count > 0 THEN battery_min END) AS battery_min,
       MAX(CASE WHEN battery_count > 0 THEN battery_max END) AS battery_max
FROM agg_system_day{{where}}
GROUP BY date;


-- ============================================================================
-- 2. N-GRAM PROJECTION (one row per token and source map, all devices)
-- ============================================================================

-- name: ngram.tokens
-- doc: Tokens of one n-gram family. {{table}} is a family table name from the
-- doc: reader's fixed map; {{conjunction}} is " WHERE " after an empty filter
-- doc: and " AND " after a non-empty one. TOTAL accumulates as a float, so a
-- doc: large count cannot overflow; a row whose counters are not numbers is
-- doc: returned raw, once, for the reader to read as zero instead of SQLite
-- doc: summing "12oops" as 12. Identical source maps keep their multiplicity.
SELECT {{text token}}, TOTAL(c) AS c, TOTAL(td) AS td, TOTAL(e) AS e, esrc_json, COUNT(*) AS source_rows
FROM {{table}}{{where}}{{conjunction}}(typeof(c) IN ('integer','real') AND typeof(td) IN ('integer','real') AND typeof(e) IN ('integer','real'))
GROUP BY token, esrc_json
UNION ALL SELECT {{text token}}, c, td, e, esrc_json, 1 AS source_rows
FROM {{table}}{{where}}{{conjunction}}NOT (typeof(c) IN ('integer','real') AND typeof(td) IN ('integer','real') AND typeof(e) IN ('integer','real'));

-- name: ngram.tokens_by_app
-- doc: The same projection split by application, for today's live slice.
SELECT {{text app}}, {{text token}}, TOTAL(c) AS c, TOTAL(td) AS td, TOTAL(e) AS e, esrc_json, COUNT(*) AS source_rows
FROM {{table}}{{where}}{{conjunction}}(typeof(c) IN ('integer','real') AND typeof(td) IN ('integer','real') AND typeof(e) IN ('integer','real'))
GROUP BY app, token, esrc_json
UNION ALL SELECT {{text app}}, {{text token}}, c, td, e, esrc_json, 1 AS source_rows
FROM {{table}}{{where}}{{conjunction}}NOT (typeof(c) IN ('integer','real') AND typeof(td) IN ('integer','real') AND typeof(e) IN ('integer','real'));

-- name: words.days
-- doc: The days that hold words from one on, the newest first, for the
-- doc: completions that offer the user's own words.
SELECT DISTINCT date FROM ngram_words WHERE date >= {{s since}}
ORDER BY date DESC;

-- name: words.of_day
-- doc: How often each word long enough to be completed was typed in one day.
SELECT {{text token}}, TOTAL(c) AS c FROM ngram_words
WHERE date = {{s date}} AND length(token) > 3 AND typeof(c) IN ('integer','real')
GROUP BY token;

-- name: hotstring.fired
-- doc: One page of the hotstrings that fired, oldest first, for the usage ranking.
-- doc: The trigger is sealed under a vault, so the reader opens and counts the
-- doc: rows itself (view/hotstring_usage.lua). {{after}} is the last position read.
SELECT rowid AS position, {{text trigger}}, h_type, net_saved_chars
FROM events_hotstring{{where}}{{conjunction}}kind='fired' AND rowid>{{i after}}
ORDER BY rowid LIMIT {{i page_rows}};


-- ============================================================================
-- 3. DESKTOP WIDGETS (one row per day, hour or name, all applications and devices)
-- ============================================================================
-- Each column is a text of digits or a name, in the order widget_facts.lua reads
-- them. {{today}} is the local day, YYYY-MM-DD.

-- name: widget.days
-- doc: What each day adds up to, by its distance from today. The pause limit is
-- doc: the dashboard's default, and the time and keys of a trigger a hotstring or a
-- doc: suggestion replaced leave the speed, as they do there.
SELECT CAST(julianday({{s today}}) - julianday(date) AS INTEGER) AS back, SUM(keys) AS keys, SUM(errors) AS errors,
       SUM(typing) AS typing, SUM(time) AS time, SUM(credited) AS credited, SUM(produced) AS produced,
       SUM(replaced) AS replaced, SUM(expansions) AS expansions, SUM(shortcuts) AS shortcuts,
       SUM(taps) AS taps, SUM(holds) AS holds, MAX(SUM(suggested), 0) AS suggested
FROM (
  SELECT date, chars AS keys, 0 AS errors, 0 AS typing, 0 AS time, 0 AS credited, hs_chars + llm_chars AS produced,
         hs_input_chars + llm_input_chars AS replaced, hs_triggers + llm_triggers AS expansions,
         0 AS shortcuts, 0 AS taps, 0 AS holds, llm_chars - llm_input_chars AS suggested
  FROM agg_app_day
  UNION ALL SELECT date, 0, 0, time_sum, time_sum - hs_input_time_sum - llm_input_time_sum,
         credited - hs_input_credited - llm_input_credited, 0, 0, 0, 0, 0, 0, 0
  FROM agg_app_day_buckets WHERE bucket_ms = {{i pause_ms}}
  UNION ALL SELECT date, 0, bs_total, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 FROM agg_app_day_errors
  UNION ALL SELECT date, 0, 0, 0, 0, 0, 0, 0, 0, c, 0, 0, 0 FROM ngram_shortcuts
  UNION ALL SELECT date, 0, 0, 0, 0, 0, 0, 0, 0, 0, tap_count, hold_count, 0 FROM agg_app_day_kc_hold
)
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days')
GROUP BY date
ORDER BY date;

-- name: widget.hours
-- doc: The characters of each hour of the day over the last days.
SELECT hour, SUM(c) AS count FROM agg_app_day_hourly
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days')
GROUP BY hour
ORDER BY hour;

-- name: widget.applications
-- doc: The applications the most was typed in.
SELECT {{text app AS name}}, SUM(chars) AS count FROM agg_app_day
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days') AND app <> 'Unknown'
GROUP BY app HAVING SUM(chars) > 0
ORDER BY count DESC, app LIMIT {{i most}};

-- name: widget.shortcuts
-- doc: The shortcuts made the most often.
SELECT {{text token AS name}}, SUM(c) AS count FROM ngram_shortcuts
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days')
GROUP BY token
ORDER BY count DESC, token LIMIT {{i most}};

-- name: widget.strokes
-- doc: How often each physical key was pressed. A scan code comes as s30 and a macOS
-- doc: keycode as k0; where scan codes are kept, the keycodes beside them are those of
-- doc: Windows and name other keys.
SELECT code AS name, SUM(c) AS count FROM (
  SELECT 's' || scancode AS code, date, c FROM ngram_scancodes
  UNION ALL SELECT 'k' || keycode, date, c FROM ngram_keycodes WHERE NOT EXISTS (SELECT 1 FROM ngram_scancodes)
)
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days')
GROUP BY code HAVING SUM(c) > 0
ORDER BY code;

-- name: widget.words
-- doc: The words typed the most often, read only when a widget the user added shows them.
SELECT {{text token AS name}}, SUM(c) AS count FROM ngram_words
WHERE date <= {{s today}} AND date > date({{s today}}, '-' || {{i days}} || ' days') AND length(token) >= {{i shortest}}
GROUP BY token
ORDER BY count DESC, token LIMIT {{i most}};


-- ============================================================================
-- 4. METADATA
-- ============================================================================

-- name: meta.rev
-- doc: The revision counter every writer bumps on a successful commit; readers
-- doc: compare it to know whether anything changed. A numeric string, so no
-- doc: dialect has to protect it.
SELECT value FROM meta WHERE key='rev';

-- name: meta.get
-- doc: One metadata value by key. The CLI dialect quotes the value so a NUL or
-- doc: a line break survives the one-line scalar framing.
SELECT {{text value}} FROM meta WHERE key={{s key}};

-- name: meta.set
-- doc: Writes one metadata value, replacing any earlier one.
INSERT OR REPLACE INTO meta (key, value) VALUES ({{s key}}, {{s value}});

-- name: meta.upsert
-- doc: Writes one metadata value inside a flush transaction, keeping the row.
INSERT INTO meta(key,value) VALUES ({{s key}},{{s value}}) ON CONFLICT(key) DO UPDATE SET value = excluded.value;

-- name: meta.seed
-- doc: Creates a metadata key with its first value when it does not exist yet.
INSERT OR IGNORE INTO meta (key, value) VALUES ({{s key}}, {{s value}});

-- name: export.vacuum_into
-- doc: The dashboard's Export: a consistent copy of the whole store, taken by the
-- doc: owning writer once its flush has settled. Runs outside any transaction.
VACUUM INTO {{s path}};

-- name: meta.rev_bump
-- doc: Advances the revision counter. The value is stored as text, which is the
-- doc: column's own affinity, so every driver reads back the same string.
UPDATE meta SET value=CAST(CAST(value AS INTEGER)+1 AS TEXT) WHERE key='rev';


-- ============================================================================
-- 5. DEVICES
-- ============================================================================

-- name: devices.upsert
-- doc: Registers or refreshes this machine's row. The conflict clause leaves
-- doc: created_at and the imported data.sql watermark alone, which a REPLACE
-- doc: would delete and so make the ledger import start over.
INSERT INTO devices (device_id, name, os, os_version, host_signature, created_at, updated_at)
VALUES ({{s device_id}}, {{s name}}, {{s os}}, {{s os_version}}, {{s host_signature}}, {{s created_at}}, {{s updated_at}})
ON CONFLICT(device_id) DO UPDATE SET
  name = excluded.name, os = excluded.os, os_version = excluded.os_version,
  host_signature = excluded.host_signature, updated_at = excluded.updated_at;

-- name: devices.recorded_for_host
-- doc: The id a store holds one machine's rows under. The first one: rows are
-- doc: never moved from one device to another.
SELECT device_id FROM devices WHERE os={{s os}} AND host_signature={{s host_signature}} ORDER BY created_at, device_id LIMIT 1;

-- name: devices.import_watermark
-- doc: Advances a device's imported data.sql watermark once its statements are
-- doc: applied: the bytes read so far and the SHA-256 of that prefix.
UPDATE devices SET imported_data_sql_size={{i size}}, imported_data_sql_sha256={{s digest}}, updated_at={{s updated_at}} WHERE device_id={{s device_id}};

-- name: ledger.event_tables
-- doc: The tables a ledger's rows go to.
SELECT name FROM sqlite_master WHERE type='table' AND name GLOB 'events_*' ORDER BY name;

-- name: ledger.forget_rows
-- doc: Forgets the rows one device's former ledger brought to a table: the file
-- doc: that replaced it may number them otherwise, or no longer hold them.
DELETE FROM {{table}} WHERE device_id={{s device_id}};

-- name: ledger.forget_system_rows
-- doc: The same for the system events, whose purges stay.
DELETE FROM events_system WHERE device_id={{s device_id}} AND action<>{{s kept_action}};

-- name: ledger.renumber_purges
-- doc: Gives the purges kept a number no ledger gives, so they hide none of its rows.
UPDATE events_system SET id=-rowid WHERE device_id={{s device_id}};


-- ============================================================================
-- 6. AGGREGATE UPSERTS (one row per application and day, per device)
-- ============================================================================
-- Every statement adds a flush's delta to the stored row. Sums add, records
-- take a MAX, the first and last typed minute take a MIN and a MAX, and the
-- number maps and the duration list merge key by key in SQL, because each
-- flush only knows what happened since the previous one.

-- name: agg.app_day
-- doc: Typing totals of an application day. A caller that knows only some of the
-- doc: counters passes 0 for the others, which adds nothing; the category is
-- doc: kept once set.
INSERT INTO agg_app_day (device_id, date, app, chars, pauses, time_ms, think_time_ms, hs_chars, llm_chars, hs_triggers, llm_triggers, hs_suggested, llm_suggested, hs_input_chars, llm_input_chars, app_time_ms, category)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i chars}},{{i pauses}},{{i time_ms}},{{i think_time_ms}},{{i hs_chars}},{{i llm_chars}},{{i hs_triggers}},{{i llm_triggers}},{{i hs_suggested}},{{i llm_suggested}},{{i hs_input_chars}},{{i llm_input_chars}},{{i app_time_ms}},{{s? category}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  chars = chars + excluded.chars, pauses = pauses + excluded.pauses,
  time_ms = time_ms + excluded.time_ms, think_time_ms = think_time_ms + excluded.think_time_ms,
  hs_chars = hs_chars + excluded.hs_chars, llm_chars = llm_chars + excluded.llm_chars,
  hs_triggers = hs_triggers + excluded.hs_triggers, llm_triggers = llm_triggers + excluded.llm_triggers,
  hs_suggested = hs_suggested + excluded.hs_suggested, llm_suggested = llm_suggested + excluded.llm_suggested,
  hs_input_chars = hs_input_chars + excluded.hs_input_chars, llm_input_chars = llm_input_chars + excluded.llm_input_chars,
  app_time_ms = app_time_ms + excluded.app_time_ms,
  category = COALESCE(agg_app_day.category, excluded.category);

-- name: agg.buckets
-- doc: Cumulative pause buckets of an application day.
INSERT INTO agg_app_day_buckets (device_id, date, app, bucket_ms, time_sum, credited, hs_input_time_sum, hs_input_credited, llm_input_time_sum, llm_input_credited)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i bucket_ms}},{{i time_sum}},{{i credited}},{{i hs_input_time_sum}},{{i hs_input_credited}},{{i llm_input_time_sum}},{{i llm_input_credited}})
ON CONFLICT(device_id, date, app, bucket_ms) DO UPDATE SET
  time_sum = time_sum + excluded.time_sum, credited = credited + excluded.credited,
  hs_input_time_sum = hs_input_time_sum + excluded.hs_input_time_sum,
  hs_input_credited = hs_input_credited + excluded.hs_input_credited,
  llm_input_time_sum = llm_input_time_sum + excluded.llm_input_time_sum,
  llm_input_credited = llm_input_credited + excluded.llm_input_credited;

-- name: agg.kc_hold
-- doc: Hold durations of one key code. The longest hold is a record, not a sum.
INSERT INTO agg_app_day_kc_hold (device_id, date, app, keycode, sum_ms, count, max_ms, tap_count, hold_count)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i keycode}},{{i sum_ms}},{{i count}},{{i max_ms}},{{i tap_count}},{{i hold_count}})
ON CONFLICT(device_id, date, app, keycode) DO UPDATE SET
  sum_ms = sum_ms + excluded.sum_ms, count = count + excluded.count,
  max_ms = MAX(max_ms, excluded.max_ms),
  tap_count = tap_count + excluded.tap_count, hold_count = hold_count + excluded.hold_count;

-- name: agg.layouts
-- doc: Keystrokes typed under one keyboard layout.
INSERT INTO agg_app_day_layouts (device_id, date, app, layout, count)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s layout}},{{i count}})
ON CONFLICT(device_id, date, app, layout) DO UPDATE SET count = count + excluded.count;

-- name: agg.switches_to
-- doc: Switches from one application to another.
INSERT INTO agg_app_day_switches_to (device_id, date, app_from, app_to, count)
VALUES ({{s device_id}},{{s date}},{{s app_from}},{{s app_to}},{{i count}})
ON CONFLICT(device_id, date, app_from, app_to) DO UPDATE SET count = count + excluded.count;

-- name: agg.errors
-- doc: Backspace and correction analysis. The longest cascade is a record.
INSERT INTO agg_app_day_errors (device_id, date, app, bs_total, cascade_count, cascade_max_len, recovery_sum_ms, recovery_count)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i bs_total}},{{i cascade_count}},{{i cascade_max_len}},{{i recovery_sum_ms}},{{i recovery_count}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  bs_total = bs_total + excluded.bs_total, cascade_count = cascade_count + excluded.cascade_count,
  cascade_max_len = MAX(cascade_max_len, excluded.cascade_max_len),
  recovery_sum_ms = recovery_sum_ms + excluded.recovery_sum_ms,
  recovery_count = recovery_count + excluded.recovery_count;

-- name: agg.ergo
-- doc: Streak records and focus latency. Streaks are records, the rest sums.
INSERT INTO agg_app_day_ergo (device_id, date, app, same_finger_streak_max, same_hand_streak_max, auto_repeat_count, focus_to_first_key_sum_ms, focus_to_first_key_count)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i same_finger_streak_max}},{{i same_hand_streak_max}},{{i auto_repeat_count}},{{i focus_to_first_key_sum_ms}},{{i focus_to_first_key_count}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  same_finger_streak_max = MAX(same_finger_streak_max, excluded.same_finger_streak_max),
  same_hand_streak_max = MAX(same_hand_streak_max, excluded.same_hand_streak_max),
  auto_repeat_count = auto_repeat_count + excluded.auto_repeat_count,
  focus_to_first_key_sum_ms = focus_to_first_key_sum_ms + excluded.focus_to_first_key_sum_ms,
  focus_to_first_key_count = focus_to_first_key_count + excluded.focus_to_first_key_count;

-- name: agg.chars_class
-- doc: Character classes of an application day. The five counts add; the first
-- doc: and last typed minute are a MIN and a MAX, so a late flush cannot move
-- doc: the first keystroke of the morning forward.
INSERT INTO agg_app_day_chars_class (device_id, date, app, letter, digit, punct, space, other, first_typed_min, last_typed_min)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i letter}},{{i digit}},{{i punct}},{{i space}},{{i other}},{{s? first_typed_min}},{{s? last_typed_min}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  letter = letter + excluded.letter, digit = digit + excluded.digit,
  punct = punct + excluded.punct, space = space + excluded.space, other = other + excluded.other,
  first_typed_min = MIN(COALESCE(first_typed_min, excluded.first_typed_min), COALESCE(excluded.first_typed_min, first_typed_min)),
  last_typed_min = MAX(COALESCE(last_typed_min, excluded.last_typed_min), COALESCE(excluded.last_typed_min, last_typed_min));

-- name: agg.hourly
-- doc: Typing and error counts of one hour. The error histogram merges key by key.
INSERT INTO agg_app_day_hourly (device_id, date, app, hour, c, e, em, es, e_buckets_json)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s hour}},{{i c}},{{i e}},{{i em}},{{i es}},{{s e_buckets_json}})
ON CONFLICT(device_id, date, app, hour) DO UPDATE SET
  c = c + excluded.c, e = e + excluded.e, em = em + excluded.em, es = es + excluded.es,
  e_buckets_json = {{merge e_buckets_json}};

-- name: agg.hourly_min5
-- doc: The same counts for one five-minute slot.
INSERT INTO agg_app_day_hourly_min5 (device_id, date, app, slot, c, e, es, e_buckets_json)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s slot}},{{i c}},{{i e}},{{i es}},{{s e_buckets_json}})
ON CONFLICT(device_id, date, app, slot) DO UPDATE SET
  c = c + excluded.c, e = e + excluded.e, es = es + excluded.es,
  e_buckets_json = {{merge e_buckets_json}};

-- name: agg.burst
-- doc: Burst records. The peaks are records, the counts and moments add, and the
-- doc: length histogram merges key by key, since a flush only sees its own bursts.
INSERT INTO agg_app_day_burst (device_id, date, app, count_total, max_cpm, max_chars, length_buckets_json, inter_delay_count, inter_delay_sum, inter_delay_sumsq)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i count_total}},{{r max_cpm}},{{i max_chars}},{{s length_buckets_json}},{{i inter_delay_count}},{{i inter_delay_sum}},{{i inter_delay_sumsq}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  count_total = count_total + excluded.count_total,
  max_cpm = MAX(max_cpm, excluded.max_cpm), max_chars = MAX(max_chars, excluded.max_chars),
  length_buckets_json = {{merge length_buckets_json}},
  inter_delay_count = inter_delay_count + excluded.inter_delay_count,
  inter_delay_sum = inter_delay_sum + excluded.inter_delay_sum,
  inter_delay_sumsq = inter_delay_sumsq + excluded.inter_delay_sumsq;

-- name: agg.session
-- doc: Typing sessions. The longest are records; the duration samples append
-- doc: stored first and stop at the cap, so a later flush cannot displace an
-- doc: earlier sample and every driver observes the same bound.
INSERT INTO agg_app_day_session (device_id, date, app, count_total, longest_ms, longest_chars, total_active_ms, durations_json)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i count_total}},{{i longest_ms}},{{i longest_chars}},{{i total_active_ms}},{{s durations_json}})
ON CONFLICT(device_id, date, app) DO UPDATE SET
  count_total = count_total + excluded.count_total,
  longest_ms = MAX(longest_ms, excluded.longest_ms), longest_chars = MAX(longest_chars, excluded.longest_chars),
  total_active_ms = total_active_ms + excluded.total_active_ms,
  durations_json = (SELECT json_group_array(duration) FROM (SELECT value AS duration FROM json_each(COALESCE(durations_json, '[]')) UNION ALL SELECT value FROM json_each(COALESCE(excluded.durations_json, '[]')) LIMIT {{i duration_cap}}));

-- name: agg.ngram
-- doc: One token of an n-gram family. {{table}} is a family table name the driver
-- doc: takes from its fixed list; the source map merges key by key.
INSERT INTO {{table}} (device_id, date, app, token, c, td, cd, e, esrc_json)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s token}},{{i c}},{{i td}},{{i cd}},{{i e}},{{s esrc_json}})
ON CONFLICT(device_id, date, app, token) DO UPDATE SET
  c = c + excluded.c, td = td + excluded.td, cd = cd + excluded.cd, e = e + excluded.e,
  esrc_json = {{merge esrc_json}};

-- name: agg.ngram_keycode
-- doc: Presses of one layout key code.
INSERT INTO ngram_keycodes (device_id, date, app, keycode, c)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i keycode}},{{i c}})
ON CONFLICT(device_id, date, app, keycode) DO UPDATE SET c = c + excluded.c;

-- name: agg.ngram_scancode
-- doc: Presses of one physical scan code, whatever the active layout.
INSERT INTO ngram_scancodes (device_id, date, app, scancode, c)
VALUES ({{s device_id}},{{s date}},{{s app}},{{i scancode}},{{i c}})
ON CONFLICT(device_id, date, app, scancode) DO UPDATE SET c = c + excluded.c;

-- name: agg.ngram_shortcut
-- doc: One shortcut token. {{table}} is ngram_shortcuts or ngram_shortcut_bigrams,
-- doc: which the driver takes from its fixed list.
INSERT INTO {{table}} (device_id, date, app, token, c)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s token}},{{i c}})
ON CONFLICT(device_id, date, app, token) DO UPDATE SET c = c + excluded.c;

-- name: agg.system_day
-- doc: A delta of the machine's day. A caller that does not own a counter passes
-- doc: 0, which adds nothing. The Linux day row is a snapshot it recomputes, with
-- doc: battery columns, so it replaces its row instead and is not this statement.
INSERT INTO agg_system_day (device_id, date, wifi_changes, space_switches, audio_muted_ms, locked_ms, sleep_ms, awake_ms, passive_count, night_wake_count)
VALUES ({{s device_id}},{{s date}},{{i wifi_changes}},{{i space_switches}},{{i audio_muted_ms}},{{i locked_ms}},{{i sleep_ms}},{{i awake_ms}},{{i passive_count}},{{i night_wake_count}})
ON CONFLICT(device_id, date) DO UPDATE SET
  wifi_changes = wifi_changes + excluded.wifi_changes,
  space_switches = space_switches + excluded.space_switches,
  audio_muted_ms = audio_muted_ms + excluded.audio_muted_ms,
  locked_ms = locked_ms + excluded.locked_ms, sleep_ms = sleep_ms + excluded.sleep_ms,
  awake_ms = awake_ms + excluded.awake_ms, passive_count = passive_count + excluded.passive_count,
  night_wake_count = night_wake_count + excluded.night_wake_count;

-- name: agg.title
-- doc: One window title's counters for an application day.
INSERT INTO agg_app_day_titles (device_id, date, app, title, c, ms)
VALUES ({{s device_id}},{{s date}},{{s app}},{{s title}},{{i c}},{{i ms}})
ON CONFLICT(device_id, date, app, title) DO UPDATE SET c = c + excluded.c, ms = ms + excluded.ms;

-- name: agg.title_prune
-- doc: Keeps the cap titles of an application day with the most activity, so a
-- doc: window the user glanced at loses to one they worked in.
DELETE FROM agg_app_day_titles WHERE device_id = {{s device_id}} AND date = {{s date}} AND app = {{s app}}
AND title NOT IN (SELECT title FROM agg_app_day_titles WHERE device_id = {{s device_id}} AND date = {{s date}} AND app = {{s app}} ORDER BY (c + ms) DESC LIMIT {{i cap}});


-- ============================================================================
-- 7. EVENT INSERTS (one row per event, per device)
-- ============================================================================
-- INSERT OR IGNORE: a replayed event keeps the row it already has. A column the
-- schema declares NOT NULL takes a text slot, a nullable one the `?` form, so
-- a missing value is NULL where the schema allows it and an error where it
-- would make the database drop the whole event.

-- name: events.app_switch
-- doc: A change of the foreground application.
INSERT OR IGNORE INTO events_app_switch (device_id, id, ts, date, prev_app, next_app, duration_ms, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s? prev_app}}, {{s? next_app}}, {{i duration_ms}}, {{i? utc_offset_min}});

-- name: events.window_switch
-- doc: A change of the focused window title inside an application.
INSERT OR IGNORE INTO events_window_switch (device_id, id, ts, date, app, prev_title, next_title, duration_ms, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s app}}, {{s? prev_title}}, {{s? next_title}}, {{i duration_ms}}, {{i? utc_offset_min}});

-- name: events.shortcut
-- doc: A shortcut or action that typed no text.
INSERT OR IGNORE INTO events_shortcut (device_id, id, ts, date, app, key, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s app}}, {{s key}}, {{i? utc_offset_min}});

-- name: events.system
-- doc: A transition of the machine: sleep, lock, network, power.
INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s action}}, {{s? metadata_json}}, {{i? utc_offset_min}});

-- name: events.network
-- doc: A connectivity transition: Internet reachability or a VPN adapter (Windows keystats_network.ahk kinds).
INSERT OR IGNORE INTO events_network (device_id, id, ts, date, kind, app, meta_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s kind}}, {{s app}}, {{s? meta_json}}, {{i? utc_offset_min}});

-- name: events.window_topo
-- doc: A change of the focused window's geometry, state or monitor (Windows keystats_window_topology.ahk kinds).
INSERT OR IGNORE INTO events_window_topo (device_id, id, ts, date, kind, app, meta_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s kind}}, {{s app}}, {{s? meta_json}}, {{i? utc_offset_min}});

-- name: events.av
-- doc: A screen-capture or conferencing process starting or stopping (Windows keystats_av_state.ahk kinds).
INSERT OR IGNORE INTO events_av (device_id, id, ts, date, kind, app, meta_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s kind}}, {{s app}}, {{s? meta_json}}, {{i? utc_offset_min}});

-- name: events.roi
-- doc: A cumulative savings snapshot, a manual-word candidate or a stale trigger warning.
INSERT OR IGNORE INTO events_roi (device_id, id, ts, date, kind, app, meta_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s kind}}, {{s app}}, {{s? meta_json}}, {{i? utc_offset_min}});

-- name: events.hotstring
-- doc: A hotstring that fired, was suggested, dismissed or nearly typed.
INSERT OR IGNORE INTO events_hotstring (device_id, id, ts, date, app, kind, trigger, replacement, h_type, net_saved_chars, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s app}}, {{s kind}}, {{s trigger}}, {{s replacement}}, {{s? h_type}}, {{i? net_saved_chars}}, {{i? utc_offset_min}});

-- name: events.session
-- doc: The start or end of a typing session or an idle period.
INSERT OR IGNORE INTO events_session (device_id, id, ts, date, kind, duration_ms, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s kind}}, {{i? duration_ms}}, {{i? utc_offset_min}});

-- name: events.typing
-- doc: A flushed run of typed text. text and events_json arrive already encrypted
-- doc: when the at-rest setting is on; the renderer only quotes them.
INSERT OR IGNORE INTO events_typing (device_id, id, ts, date, app, app_category, title, url, field_role, layout, document_path, is_fullscreen, in_meeting, mouse_clicks, mouse_scrolls, mouse_distance_px, pause_before_ms, battery_level, audio_volume, wpm, text, rich_text, events_json, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s app}}, {{s? app_category}}, {{s? title}}, {{s? url}}, {{s? field_role}}, {{s? layout}}, {{s? document_path}}, {{i is_fullscreen}}, {{i in_meeting}}, {{i mouse_clicks}}, {{i mouse_scrolls}}, {{i mouse_distance_px}}, {{i? pause_before_ms}}, {{i? battery_level}}, {{r? audio_volume}}, {{r? wpm}}, {{s text}}, {{s? rich_text}}, {{s events_json}}, {{i? utc_offset_min}});

-- name: events.llm
-- doc: A prediction generated, shown, dismissed or accepted. An absent number is
-- doc: NULL, so the dashboard tells no token count from a count of zero.
INSERT OR IGNORE INTO events_llm (device_id, id, ts, date, app, kind, context, predictions_json, prediction, all_predictions_json, chosen_index, deletes, deleted_text, net_saved_chars, count, prompt_tokens, completion_tokens, total_tokens, est_cost_usd, utc_offset_min)
VALUES ({{s device_id}}, {{i id}}, {{s ts}}, {{s date}}, {{s app}}, {{s kind}}, {{s? context}}, {{s? predictions_json}}, {{s? prediction}}, {{s? all_predictions_json}}, {{i? chosen_index}}, {{i? deletes}}, {{s? deleted_text}}, {{i? net_saved_chars}}, {{i? count}}, {{i? prompt_tokens}}, {{i? completion_tokens}}, {{i? total_tokens}}, {{r? est_cost_usd}}, {{i? utc_offset_min}});
