--- metrics/engine/keystats.lua

--- ==============================================================================
--- MODULE: Full Keystats (Linux)
--- DESCRIPTION:
--- Extends metrics_collector with app-level grouping, password-field detection,
--- JSON export, and SQLite-based persistence. Wraps the existing metrics_collector
--- so the daemon has a single keystats surface. Equivalent to the macOS/Windows
--- keystats modules (keystats.lua / keystats.ahk).
---
--- FEATURES & RATIONALE:
--- 1. App-level grouping: tracks keystroke counts and WPM per application
---    (identified by the window_info adapter's appId). Enables per-app metrics
---    dashboards and app-specific typing profiles.
--- 2. Password detection: when the focused app is a known password manager or
---    secure field, keystroke logging is suppressed (counts excluded from stats).
--- 3. JSON export: export_session() returns a JSON-serializable snapshot of
---    all accumulated metrics — suitable for the shared healthcheck or WPM widget.
--- 4. SQLite persistence: flush() writes the current session into the
---    canonical SQLite schema (_shared/metrics/data/db/schema.sql) via the sqlite_writer
---    module (sqlite3 CLI wrapper). The shared metrics dashboard reads the same
---    schema across macOS, Windows, and Linux.
--- 5. Graceful degradation: when the sqlite3 binary is absent, flush() writes a
---    JSON log file instead (~/.config/<app folder>/logs/keystrokes_YYYY-MM-DD.json).
--- ==============================================================================

local M = {}
local ManifestKeys = require("metrics.engine.view.manifest_keys")
local TableUtil = require("core.text.engine.table_util")
local StrictUtf8 = require("core.lifecycle.engine.compat.utf8")
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local Calendar = require("metrics.engine.calendar")

local Logger   = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
-- Whether the keyboard is quiet: the tick touches <config> only then.
local InputActivity = require("core.events.input_activity")
local Perf = require("core.logger.engine.perf_counters")
local Timings   = require("core.timing.engine.timings")
local EvdevCodes = require("platform.input.evdev_codes")
-- Hard requires: the privacy posture must come from the shared manifest, and a
-- missing filter must fail loudly rather than degrade into "record everything".
local Manifest      = require("menu.engine.manifest_reader")
local PrivateWindow = require("metrics.engine.view.private_window")
-- WPM ring cap single-sourced from the shared keystats metrics module so the
-- per-app rings below never drift from the collector's global ring cap.
local SharedMetrics    = require("metrics.engine.metrics")
local Utils            = require("metrics.engine.utils")
local TokenEncoding    = require("metrics.engine.privacy.token_encoding")
local WPM_RING_CAPACITY = SharedMetrics.DEFAULT_WPM_RING_CAPACITY
local MAX_TYPING_INTERVAL_MS = Timings.ms("keystats", "max_keystroke_delay_ms")
-- The WPM readouts' live speed and last source, the same tracker macOS reads.
-- Counted here because every character that reaches the page passes here —
-- typed, expanded or generated — and only here is it known which it was.
local LiveWpm = require("metrics.engine.wpm.live_wpm")
local PointerMetrics = require("metrics.engine.pointer_metrics")
local AppCategoryStore = require("metrics.engine.apps.category_store")
local AppCategoryFile = require("metrics.engine.apps.category_file")
local function new_live_tracker()
	return LiveWpm.new({
		window_ms = Timings.ms("keystats", "wpm_window_ms"),
		min_duration_ms = Timings.ms("keystats", "wpm_min_duration_ms"),
		idle_reset_ms = Timings.ms("keystats", "wpm_idle_reset_ms"),
		source_hold_ms = Timings.ms("ui", "wpm_color_hold_ms"),
	})
end
local _live = new_live_tracker()
local Roi = { owner = require("metrics.engine.privacy.trigger_roi"), pending = {} }
Roi.state = Roi.owner.new(Monotonic.now_ms(), false)

-- The typing session's start and end and its idle spans (events_session), the
-- state machine macOS and Windows run, ticked by the periodic flush.
local SessionEvents = require("metrics.engine.system.session_events")
local function new_session_tracker()
	return SessionEvents.new({
		micro_idle_ms = Timings.ms("keystats", "micro_idle_timeout_ms"),
		session_timeout_ms = Timings.ms("keystats", "session_timeout_ms"),
	})
end
local _session = new_session_tracker()

-- For converting os.time()'s seconds to the millisecond scale the monotonic
-- clock reports in, so the two can be subtracted.
local MS_PER_SECOND = 1000

-- Past this, a press was a HOLD rather than a tap. Read from the tap-hold
-- configuration this daemon runs, so the metrics call something a hold exactly
-- when the engine does — a number of its own here would let the dashboard call
-- a tap what the keyboard treated as a hold. Asked each time: a change from the
-- tray reloads the engine live.
--
-- nil when the keys disagree or nothing is configured, and the split is then
-- declined rather than made on a number nobody chose. The duration, the count
-- and the maximum are still recorded: those need no threshold.
local TapHold = require("tap_hold.engine.manager")

--- @return number|nil
local function tap_hold_threshold_ms()
	return TapHold.threshold_ms()
end
-- Metrics collector is optional — keystats falls back gracefully without it.
local Metrics  = nil
local ok_mc, mc_mod = pcall(require, "metrics.engine.collector")
if ok_mc then Metrics = mc_mod end

-- SQLite writer — optional (falls back to JSON when sqlite3 CLI is absent).
local SqliteWriter = nil
local ok_sw, sw_mod = pcall(require, "metrics.engine.journal.sqlite_writer")
if ok_sw then SqliteWriter = sw_mod end

local SqliteReader = nil
local ok_sr, sr_mod = pcall(require, "metrics.engine.reader.sqlite_reader")
if ok_sr then SqliteReader = sr_mod end

-- At-rest encryption of the typed-text columns. Hard require: the setting must
-- never silently degrade into "stored in clear".
local TextCipher = require("metrics.engine.privacy.text_cipher")
-- Bulk conversion of rows written BEFORE the setting changed. Without it the
-- toggle only ever protects the future, which is not what a user with a year of
-- logs is asking for when they tick it.
local TextMigration = require("metrics.engine.privacy.text_migration")
-- The per-device data.sql the macOS and Windows drivers import.
local MetricsLedger = require("metrics.engine.ledger")
local MigrationPlan = require("metrics.engine.privacy.text_migration_core")
-- Battery, network, lock and suspend. Optional: a machine with none of the
-- tools it reads simply reports nothing, and the typing path must not care.
local SystemMetrics = nil
local ok_sysmetrics, sysmetrics_mod = pcall(require, "metrics.engine.system.metrics")
if ok_sysmetrics then SystemMetrics = sysmetrics_mod end

-- The nine n-gram families, over the shared driver-agnostic accumulators.
local AggregateWalker = require("metrics.engine.aggregate_walker")
local TextUtils = require("core.text.engine.utils_core")

local LOG = "metrics.engine.keystats"

-- What a private expansion's characters are persisted as. U+2022 BULLET, the
-- same character macOS substitutes (keystats/init.lua), so a database merged
-- across a user's two machines redacts identically on both.
local PRIVATE_PLACEHOLDER_CHAR = "\226\128\162"

-- The token one deletion travels as in the portable events_json stream, the
-- same bracket marker the Windows hook and the macOS event tap write.
local BACKSPACE_MARKER = "[BS]"


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- Per-app accumulators: { [appId] = { keystroke_count, wpm_ring, char_window, ngrams } }
local _app_stats = {}

-- Foreground application accounting is independent of keystroke collection so
-- the apps dashboard can represent focused reading, video calls, and coding
-- pauses as well as text entry.
local _focused_app_id         = nil
local _focused_app_started_at = nil

-- Last persisted cumulative values by app. SQLite app-day rows are additive;
-- flushing cumulative counters again would duplicate every earlier keypress.
local _flushed_app_totals = {}

-- Raw events remain the audit source of truth. They are buffered per app until
-- flush, then written in the exact events_* tables used by macOS and Windows.
local _pending_typing_events = {}
local _pending_hotstring_events = {}
-- Shortcut firings, buffered like their hotstring siblings. macOS has recorded
-- these since its keystats existed; this driver recorded nothing, so every
-- action that types no text — CapsWord, the selection transforms, the wrapping
-- pairs, everything an extension registers — was absent from the metrics.
local _pending_shortcut_events = {}
-- LLM prediction events (generation, suggested, dismissed, accepted), buffered like their
-- siblings and written to events_llm so the dashboard's AI tab has rows on this driver too.
local _pending_llm_events = {}
-- The generic (kind, app, meta) raw families, one buffer each: connectivity
-- transitions (network_metrics, events_network), window geometry, state and
-- monitor changes (topology_metrics, events_window_topo) and capture-program
-- presence (events_av). One table: the main chunk is at LuaJIT's 200-local limit.
local _raw_pending = { network = {}, window_topo = {}, av = {} }
-- Clipboard copy, paste and paste-burst rows (keystats.clipboard_events), the
-- Windows events_clipboard rows, and the one tracker their burst ring lives in.
local _clipboard = { pending = {}, tracker = nil }
local _pending_app_switch_events = {}
-- Window title changes, written to events_window_switch as Windows and macOS do:
-- the dashboard's per-application context shifts read them.
local _pending_window_switch_events = {}
-- events_session rows produced by _session.
local _pending_session_events = {}
local _session_reset_attempt = nil
-- events_system rows: the machine's transitions system_metrics observed.
local _pending_system_events = {}
-- Semantic media presses and releases (play/pause, tracks, brightness), written
-- to events_system with their derived media rows, never to the numeric heatmap.
local _pending_media_events = {}
-- The press each held media key started, by device and code, for its release.
local _media_presses = {}
-- The admitted five-key catalogue policy, read once (false after a refusal).
local _media_policy = nil
-- A media key held this long is a hold, shorter a tap: the shared threshold.
local MEDIA_TAP_THRESHOLD_MS = Timings.ms("keystats", "hold_threshold_ms")
-- Media entries wait in memory while no media store is open; beyond this many
-- the oldest are dropped, with an error, rather than growing without bound.
local MAX_PENDING_MEDIA_EVENTS = 4096
-- The capture owner the media rows name: the daemon's own evdev reader.
local MEDIA_CAPTURE = "linux_evdev"
local _media_unavailable_warned = false

--- Buffers the session events the tracker produced, stamped now.
--- @param events table { kind, duration_ms? } in order.
local function append_session_events(target, events, clock)
	for _, event in ipairs(events) do
		target[#target + 1] = {
			ts = clock.ts, date = clock.date,
			kind = event.kind, duration_ms = event.duration_ms,
		}
	end
end
local function queue_session_events(events, clock)
	append_session_events(_pending_session_events, events, clock)
end

--- Advances both construction branches without keeping a per-input journal.
local function forward_session(clock, method, ...)
	local attempt = _session_reset_attempt
	if attempt then append_session_events(attempt.rollback_events, attempt.original[method](...), clock) end
	return _session[method](...)
end
-- The observed pointers' stream, measured into the mouse columns of the
-- focused application's next typing row (pending.mouse), as on macOS.
local _pointer = PointerMetrics.new()
local _flush_state, _flush_stopping, _flush_pumping = nil, false, false
local _session_reset_flush = nil
local _reset_request, _reset_request_running = nil, false
local _reset_receipts = setmetatable({}, { __mode = "k" })
local reset_session_step, has_reset_input
-- The dashboard's one Export or Purge, owned until its flush settles. One
-- table: the main chunk sits at LuaJIT's limit of 200 locals.
local _maintenance = { request = nil, running = false }
local _flush_generation, _stop_final_dispatched, _stop_fallback_attempted = 0, false, false
local _flush_listeners = {}
local _last_flush_committed = false
local _flush_unavailable_warned = false
-- The window title currently focused, and when it became so. Held rather than
-- asked for at flush, because a flush lands between keystrokes and the title by
-- then may already be the next one.
--
-- Declared HERE, in the state section, and not beside the setter three hundred
-- lines below: a `local` written after a function that reads it is not captured
-- — the function binds the nil GLOBAL instead, and the read silently does
-- nothing. record_app_key reads this, and the first version of it declared the
-- variable next to its setter. Three bugs of exactly that shape have already
-- been fixed in this driver.
local _current_title = nil
local _title_since = nil
-- When _current_title came to the front. _title_since restarts at every report
-- of the same title; a window switch lasts from the change to the next change.
local _title_entered_at = nil
-- Which application owned _current_title when it was reported. The title is
-- global while applications are not: closing the interval against the
-- incoming application credits nothing (its titles table has no such row)
-- and every later keystroke misses its count the same way. Declared here in
-- the state section, beside the two locals it belongs with.
local _current_title_app = nil

local _flushed_app_titles = {}
local _flushed_app_holds = {}
local _flushed_app_ngrams = {}
local _flushed_app_scancodes = {}
local _flushed_app_sources = {}
-- Each application's aggregate-walk context as of the last COMMIT: the word,
-- sequence, correction, burst and session still open when that flush was cut.
-- A flush adopts its successor only on COMMIT, so a refused one re-walks its
-- restored events from exactly this state.
local _walker_contexts = {}
-- The sessions and bursts a previous process left open, read back from the
-- open-walk record its last COMMIT wrote. A crash ends them where they were:
-- the next flush credits them once, and its COMMIT clears this.
local _recovered_walks = nil
-- The open-walk record as the last COMMIT left it, so a flush rewrites it only
-- when it changed: an idle daemon must not open a transaction every interval.
local _persisted_open_walk = nil
-- Assigned beside the flush capture; declared here so init() binds the local.
local decode_open_walk
-- Assigned beside init(); declared here so init() binds the table.
local LedgerSetup = {}
-- The monotonic stamp of each application's last manual keystroke. Kept
-- across flushes: a fresh pending buffer has none, and its first keystroke
-- then read as zero milliseconds after the previous one, however long ago
-- that was, and every expansion typed first in a flush had no stamp at all.
local _typing_last_key_at = {}
-- Counts the capture exclusions entered (pause, private window, secure field,
-- suppression, metrics off). Each application remembers the count its last
-- typed key and its last per-app key saw; a different count means keys were
-- hidden in between, so neither a sequence nor an interval may span them.
local _capture_boundary = 0
local _typing_boundary = {}
local _app_key_boundary = {}

-- Persisted projections keyed by SQLite's monotonic revision: the manifest,
-- and today's n-grams for the typing dashboard's live refresh (one sqlite3 CLI
-- read of today cost about 650 ms of the daemon's only thread on a 30-day
-- store). The live delta is layered on a copy, so an open dashboard avoids a
-- CLI query every two seconds without ever serving stale keystrokes. One
-- table: this chunk is at LuaJIT's 200-local limit.
local _projection_cache = { manifest = {}, today = {} }

-- Whether password-field suppression is active.
local _suppressed = false

-- Whether the user paused metrics collection from the Metrics menu. A state of
-- its own: the password flag above is driven by the focused application and is
-- cleared whenever focus moves, which would silently end a pause the user set.
-- Never persisted, so every launch starts recording as its settings say.
-- `script` is the driver's own pause (EDD-1): it stops every metric,
-- keystrokes, application time, pointer, network, topology and system rows
-- alike, as macOS and Windows do, apart from the user's Metrics-menu pause.
-- One table: this chunk is at Lua's limit of 200 locals.
local _pause = { user = false, script = false }

-- Cross-driver privacy posture, read from the shared features manifest so the
-- three drivers cannot drift. Linux had none of these: it recorded
-- unconditionally, because the metrics section of the manifest did not list
-- "linux" and the codegen emitted no manifest for this driver to read.
--
-- Where each toggle's user choice is kept, and the shape of that keeping: only a
-- CHANGE from the shipped default is stored. Persisting the default too would
-- freeze today's default for anyone who had already run the driver, which is the
-- same reasoning the dynamic-hotstring families are stored under.
--
-- Until 2026-08-06 nothing was stored at all. Every one of these reverted to the
-- manifest default at the next start, so a user who switched metrics off found
-- them back on after a reboot — and the two filters they had deliberately
-- relaxed silently tightened again, which is the harmless direction. The master
-- switch is the other direction: off means off, and it did not stay off.
local Preferences = require("metrics.engine.preferences")
local KEY  = require("settings.engine.keys").KEY
local LEAF = require("settings.engine.keys").LEAF

--- Persists a boolean, or clears it when it matches the shipped default.
--- @param key string A config_keys.KEY value.
--- @param value boolean
--- @return boolean
local function store_bool(key, value)
	return Preferences.set(key, value)
end

local _DEFAULTS = {
	enabled                    = Manifest.default_for(KEY.METRICS_ENABLED),
	private_filter_enabled     = Manifest.default_for(KEY.METRICS_PRIVATE_FILTER_ENABLED),
	secure_filter_enabled      = Manifest.default_for(KEY.METRICS_SECURE_FILTER_ENABLED),
	system_auth_filter_enabled = Manifest.default_for(KEY.METRICS_SYSTEM_AUTH_FILTER_ENABLED),
	encrypt                    = Manifest.default_for(KEY.METRICS_ENCRYPT),
}

-- Seeded from the manifest at LOAD, and re-seeded from config.toml inside M.init().
--
-- Reading the store here was the first version and it was wrong twice over. It
-- gave this module a file-system dependency at require time that it never had —
-- so requiring it began touching $HOME, and any consumer that had only ever
-- needed the type suddenly needed a working config directory. And it made the
-- module's state depend on load ORDER, which differs between the machine this is
-- developed on and the one it is gated on: `dir /b /s` and `find` do not return
-- the suite in the same sequence, and four password-suppression tests failed on
-- one and not the other for reasons that had nothing to do with passwords.
--
-- init() is where a driver decides what it is; that is where the user's stored
-- choice belongs. Anything that reads a flag before init gets the shipped
-- default, which is exactly what it got before any of this existed.
local _enabled                    = _DEFAULTS.enabled
local _private_filter_enabled     = _DEFAULTS.private_filter_enabled
local _secure_filter_enabled      = _DEFAULTS.secure_filter_enabled
local _system_auth_filter_enabled = _DEFAULTS.system_auth_filter_enabled
local _encrypt_enabled            = _DEFAULTS.encrypt

-- Applications the user excluded from recording, as a lower-cased set; the
-- configured list is `metrics.disabled_apps`.
local _disabled_apps = {}
-- The same list in its configured order, for the menu and the scope snapshot.
local _disabled_list = {}

--- Builds the lower-cased exclusion set of a configured list.
--- @param list table Application identifiers.
--- @return table set
local function exclusion_set(list)
	local set = {}
	for _, app in ipairs(list) do set[app:lower()] = true end
	return set
end

-- The focused window's privacy verdicts, one table: the main chunk is at
-- LuaJIT's 200-local limit.
-- private_window: whether it is a private/incognito browser session. Set from
-- the focus-change callback, never computed on the keystroke path.
-- secure_field: whether the AT-SPI adapter reported a secure field on it.
-- Also set from the focus-change callback: the probe spawns a subprocess and
-- has no business running once per keystroke.
-- epoch: moved by every verdict a touch's context must not outlive
-- (record_pointer, set_secure_field), but a pointer press's own withdrawal,
-- made while withdrawing is set (withdraw_for_pointer), and the focus
-- worker's answer to it.
-- gesture: the context of the last press or touch report made in an admitted
-- field ({ app, epoch }), in which the pointer's activity is counted while its
-- own withdrawal leaves the field unknown (pointer-span-context).
local _verdict = { private_window = false, secure_field = false, epoch = 0, withdrawing = false, gesture = nil }

-- Password managers and credential UIs: the Linux fragments of the shared list
-- (_shared/data/secure_apps.json), the one macOS and Windows read, matched as
-- case-insensitive substrings of the appId. Gated here by
-- metrics.secure_filter_enabled for recording; the whole-application gate of
-- text automation is is_context_protected, which no metrics switch turns off
-- (ADD-1, decided by the maintainer on 2026-11-11). The "coverage must never
-- narrow" guard in tests/unit/metrics/engine/core/test_keystats.lua locks it.
local _SECURE_APPS = require("apps.engine.secure_apps").linux_fragments()

-- OS-level authentication prompts. Gated by metrics.system_auth_filter_enabled,
-- matching the "system_auth" category of the shared no-persist corpus.
local _SYSTEM_AUTH_APPS = {
	"gpg", "ssh-agent", "polkit", "sudo",
}

-- The union both flags cover when enabled — which is the default, so the eight
-- entries that were previously one flat list still all match.
local _DEFAULT_PASSWORD_APPS = {}
for _, app in ipairs(_SECURE_APPS) do _DEFAULT_PASSWORD_APPS[#_DEFAULT_PASSWORD_APPS + 1] = app end
for _, app in ipairs(_SYSTEM_AUTH_APPS) do _DEFAULT_PASSWORD_APPS[#_DEFAULT_PASSWORD_APPS + 1] = app end

-- Returns a fresh shallow copy so per-init appends never mutate the base list.
local function _default_password_apps()
	local out = {}
	for i = 1, #_DEFAULT_PASSWORD_APPS do out[i] = _DEFAULT_PASSWORD_APPS[i] end
	return out
end

-- Returns a fresh shallow copy of the secure-app base list.
local function _default_secure_apps()
	local out = {}
	for i = 1, #_SECURE_APPS do out[i] = _SECURE_APPS[i] end
	return out
end

-- Active secure-app list (base + any custom apps supplied to init). Custom
-- entries join this list rather than the system-auth one: a user-supplied app is
-- a credential UI, not an OS authentication prompt.
local _secure_apps = _default_secure_apps()

-- Active full list, kept for diagnostics and the stats snapshot.
local _password_apps = _default_password_apps()

-- A partially admitted SQLite store cannot safely accept or durably retain
-- raw events. Keep the persisted user preference separate from this gate.
local _storage_blocked = false

--- The single decision point for "may this keystroke be recorded?".
--- Every recording entry point asks this and nothing else, so a new filter is
--- added in one place and cannot be forgotten on one of the five paths. A
--- touch's clicks ask it when the touch begins, then with collection_only
--- when they are made (record_pointer).
--- @param collection_only boolean|nil Consent, storage and pauses only, not
--- the focused field and window, whose verdicts the touch's context carries.
--- @return boolean
local function may_record(collection_only)
	if _flush_stopping or _storage_blocked then return false end
	if not _enabled then return false end
	if _suppressed or _pause.user or _pause.script then return false end
	if collection_only == true then return true end
	if _secure_filter_enabled and _verdict.secure_field then return false end
	if _private_filter_enabled and _verdict.private_window then return false end
	return true
end

-- Opaque producer authority: excluded time can never be reconstructed on release.
local _hold_token = {}
local _hold_focus_app = nil
local settle_capture_policy

-- Base directory for log file persistence (JSON fallback).
local _log_dir = nil

-- SQLite database path (primary persistence).
local _sqlite_path = nil
local _sqlite_admitted = false

-- Availability alone does not acknowledge migration and device registration.
local function sqlite_available()
	return _sqlite_admitted and SqliteWriter and SqliteWriter.is_available() == true
end

-- Device identifier: the by_device/ folder this host owns (metrics_ledger).
local _device_id = "linux-unknown"

-- The per-device ledger: `exporter` (nil when refused, with `refusal`),
-- `saw_migration` (the at-rest migration ran at the previous pump) and
-- `pending` (committed rows may await export; no query is spawned otherwise).
-- `importer` replays the other devices' ledgers once this one is exported;
-- `import_after` is the monotonic instant of the next scan while all are caught up.
local _ledger = { exporter = nil, refusal = nil, saw_migration = false, pending = false,
	importer = nil, import_after = 0 }

-- Session start timestamp for export.
local _session_started_at = nil

-- Forward-declaration: _to_json is defined in section 8 but called from section 6.
local _to_json

local function char_count(text)
	if type(text) ~= "string" then return 0 end
	local ok, count = pcall(utf8.len, text)
	return ok and count or #text
end

--- Returns the per-app accumulator, creating an empty one when required.
--- @param app_id string Focused application identifier.
--- @param timestamp_ms number Timestamp used to seed the first-seen value.
--- @return table Mutable per-app accumulator.
local function new_app_stats(timestamp_ms)
	return {
		keystroke_count = 0,
		wpm_ring         = {},
		char_window      = {},
		ngrams           = {},
		first_seen       = timestamp_ms,
		typing_time_ms   = 0,
		last_key_at      = nil,
		focus_time_ms    = 0,
		hs_chars         = 0,
		hs_triggers      = 0,
		hs_input_chars   = 0,
		hs_suggested     = 0,
		llm_suggested    = 0,
		llm_chars        = 0,
		llm_triggers     = 0,
		llm_input_chars  = 0,
		physical_scancodes = {},
		ngram_sources      = {},
		-- evdev code → { sum_ms, count, max_ms, tap_count, hold_count }. On a
		-- keyboard whose whole design is tap-hold, how long a key was held is the
		-- difference between the two things it can mean.
		kc_hold            = {},
		-- title → { c, ms }. The dashboard's apps panel groups a day's work by
		-- window, which is the difference between "four hours in the editor" and
		-- "four hours in three files"; this driver had nothing to group by.
		titles             = {},
	}
end

local function ensure_app_stats(app_id, timestamp_ms)
	local app = _app_stats[app_id]
	if app == nil then app = new_app_stats(timestamp_ms); _app_stats[app_id] = app end
	return app
end

local daily_stats = Calendar.new(new_app_stats)
local calendar_observation, focus_prefix
local ensure_pending, record_app_key

--- Creates the canonical title counters in either live or dated accumulators.
local function new_title_row() return { c = 0, ms = 0 } end

--- Supplies the dated title that owns an interval, without retaining its payload.
local function dated_title(date, app, title, at)
	local owner = daily_stats.app(date, app, at)
	owner.titles[title] = owner.titles[title] or new_title_row()
	return owner.titles[title]
end

--- Starts the dated part of an already-owned foreground interval.
local function focus_part(date, app, at)
	return { date = date, app = app, started = at, accepted = 0, credited = 0 }
end

--- Closes calendar segments while retaining the logical foreground/title owner.
local function close_calendar_part(boundary, previous_date, next_date, wall)
	if _focused_app_id and type(_focused_app_started_at) == "number" then
		local elapsed = math.max(0, boundary - _focused_app_started_at)
		if elapsed > 0 then
			local live = ensure_app_stats(_focused_app_id, _focused_app_started_at)
			live.focus_time_ms = live.focus_time_ms + elapsed
			local day = daily_stats.app(previous_date, _focused_app_id, _focused_app_started_at)
			day.focus_time_ms = day.focus_time_ms + elapsed
			_pending_app_switch_events[#_pending_app_switch_events + 1] = {
				ts = os.date("!%Y-%m-%d %H:%M:%S", math.floor(wall / MS_PER_SECOND)), date = previous_date,
				prev_app = _focused_app_id, duration_ms = elapsed,
			}
		end
		if focus_prefix then focus_prefix.closed = true end
		_focused_app_started_at = boundary
		focus_prefix = focus_part(next_date, _focused_app_id, boundary)
	end
	if _current_title and _current_title_app and type(_title_since) == "number" then
		local elapsed = math.max(0, boundary - _title_since)
		if elapsed > 0 then
			local live = ensure_app_stats(_current_title_app, _title_since)
			live.titles[_current_title].ms = live.titles[_current_title].ms + elapsed
			local title = dated_title(previous_date, _current_title_app, _current_title, _title_since)
			title.ms = title.ms + elapsed
		end
		if type(_title_entered_at) == "number" and boundary > _title_entered_at then
			_pending_window_switch_events[#_pending_window_switch_events + 1] = {
				ts = os.date("!%Y-%m-%d %H:%M:%S", math.floor(wall / MS_PER_SECOND)), date = previous_date,
				app = _current_title_app, prev_title = _current_title, duration_ms = boundary - _title_entered_at,
			}
		end
		_title_since, _title_entered_at = boundary, boundary
	end
end

--- Observes actual local midnights before any producer changes its counters.
local function observe_calendar(clock)
	clock = clock or Calendar.capture()
	assert(type(clock.wall_ms) == "number" and type(clock.mono_ms) == "number" and type(clock.date) == "string",
		"Invalid metrics calendar observation")
	if calendar_observation then Calendar.boundaries(calendar_observation, clock, close_calendar_part) end
	calendar_observation = clock
	return clock
end

--- Captures physical metadata before counters or raw input can be admitted.
local function capture_input_clock()
	local family = AggregateWalker.capture_layout()
	local clock = observe_calendar()
	clock.layout = family
	return clock
end

--- Returns matching live/session and capture-dated application accumulators.
local function app_pair(app, at, clock)
	clock = observe_calendar(clock)
	return ensure_app_stats(app, at), daily_stats.app(clock.date, app, at), clock
end

--- Retains only focus prefixes already accepted by an actual native owner.
local function retire_focus_prefix()
	local part = focus_prefix
	if not part then return end
	part.dropped = true
	if part.accepted > part.credited then
		local day = daily_stats.app(part.date, part.app, part.started)
		day.focus_time_ms = day.focus_time_ms + part.accepted - part.credited
		part.credited = part.accepted
	end
	focus_prefix = nil
end

--- Acknowledges capture ownership before a staged native result is consumed.
local function accept_calendar(snapshot)
	local mark = snapshot.focus
	if not mark then return end
	local part = mark.owner
	part.accepted = math.max(part.accepted, mark.duration)
	if part.dropped and part.accepted > part.credited then
		local day = daily_stats.app(part.date, part.app, part.started)
		day.focus_time_ms = day.focus_time_ms + part.accepted - part.credited
		part.credited = part.accepted
	end
end

--- Returns a stable display name without collapsing dotted desktop identifiers.
--- @param app_id string Application identifier reported by the focus adapter.
--- @return string Application name suitable for the shared metrics manifest.
local function dashboard_app_name(app_id)
	return tostring(app_id)
end


-- =========================================
-- =========================================
-- ======= 2/ Initialisation ===============
-- =========================================
-- =========================================

--- Moves the categories the previous store kept in SQLite into the category
--- file, then drops them from the database. Run once per start: with nothing
--- left to move it reads one empty result.
local function migrate_legacy_categories()
	local legacy = SqliteReader.read_legacy_category_scores(_sqlite_path, _device_id)
	if legacy == nil then
		Logger.warn(LOG, "Legacy category scores could not be read; they stay in SQLite.")
		return
	end
	if next(legacy) == nil then return end
	if not AppCategoryFile.import_legacy(legacy) then return end
	if not SqliteWriter.drop_legacy_category_scores() then
		Logger.warn(LOG, "Legacy category scores were imported but not deleted; they are retried at the next start.")
	end
end

--- Reads one line of a kernel or system identity file.
--- @param path string
--- @return string|nil
local function read_identity_line(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local line = handle:read("*l")
	handle:close()
	line = type(line) == "string" and line:gsub("%s+", "") or ""
	return line ~= "" and line or nil
end

--- Resolves this host's ledger identity (metrics_ledger.resolve_identity).
--- @param hostname string Kernel nodename.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
--- @return table|string identity, or the refusal.
LedgerSetup.resolve = function(hostname, metrics_dir)
	local ConfigPaths = require("settings.engine.paths")
	local ports = MetricsLedger.native_ports()
	local identity, reason = MetricsLedger.resolve_identity({
		metrics_dir = metrics_dir or ConfigPaths.config("metrics"),
		-- The systemd machine id, the stable per-installation identity the
		-- dbus copy mirrors on hosts without systemd.
		host_signature = read_identity_line("/etc/machine-id") or read_identity_line("/var/lib/dbus/machine-id"),
		hostname = hostname, os_version = read_identity_line("/proc/sys/kernel/osrelease") or "",
		legacy_registered = function(id)
			local rows = SqliteWriter.query_rows("SELECT count(*) FROM devices WHERE device_id='"
				.. require("metrics.engine.journal.sqlite_command").escape_literal(id) .. "';")
			return rows ~= nil and rows[1] ~= nil and rows[1] ~= "0"
		end,
		random_bytes = function(count)
			local handle = io.open("/dev/urandom", "rb")
			if not handle then return nil end
			local bytes = handle:read(count)
			handle:close()
			return bytes
		end,
		now_ts = os.date("%Y-%m-%d %H:%M:%S") .. ".000",
		list = ports.list, read = ports.read,
	})
	if not identity then return reason end
	return identity
end

--- Creates and prepares the exporter of this device's ledger.
--- @param identity table Resolved identity.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
LedgerSetup.start = function(identity, metrics_dir)
	local ledger = MetricsLedger.new({
		metrics_dir = metrics_dir or require("settings.engine.paths").config("metrics"),
		identity = identity,
		store = { query_rows = SqliteWriter.query_rows, get_meta = SqliteWriter.get_meta, exec_sql = SqliteWriter.exec_sql },
		fs = MetricsLedger.native_ports(),
		now_ts = function() return os.date("%Y-%m-%d %H:%M:%S") .. ".000" end,
		logger = Logger,
	})
	local prepared, reason = ledger:prepare()
	if not prepared then
		_ledger.refusal = tostring(reason)
		Logger.error(LOG, "Metrics ledger refused (%s); metrics stay on this device only.", _ledger.refusal)
		return
	end
	_ledger.exporter, _ledger.pending = ledger, true
	Logger.info(LOG, "Metrics ledger ready: %s.", ledger.path)
	LedgerSetup.start_import(identity, metrics_dir)
end

--- Creates the importer of the other devices' ledgers (ledger_import).
--- @param identity table This device's identity.
--- @param metrics_dir string|nil Override of <config>/metrics (tests).
LedgerSetup.start_import = function(identity, metrics_dir)
	local LedgerImport = require("metrics.engine.ledger_import")
	local LedgerRebuild = require("metrics.engine.ledger_rebuild")
	local Paths = require("core.fs.engine.paths")
	local schema_path = Paths.shared("metrics/data/db/schema.sql")
	local schema = schema_path and require("core.fs.adapters.file_system").read(schema_path)
	local Digest = require("core.network.engine.openssl_digest")
	if type(schema) ~= "string" or not Digest.streaming then
		Logger.error(LOG, "Foreign metrics import refused (%s); other devices' metrics are not shown.",
			type(schema) ~= "string" and "schema.sql is unreadable" or "no streaming SHA-256")
		return
	end
	local store = { query_rows = SqliteWriter.query_rows, exec_sql = SqliteWriter.exec_sql }
	_ledger.importer = LedgerImport.new({
		metrics_dir = metrics_dir or require("settings.engine.paths").config("metrics"),
		local_device_id = identity.device_id, schema = schema, store = store,
		fs = LedgerImport.native_ports(), digest_stream = Digest.stream,
		rebuild = function(device_id)
			return LedgerRebuild.render({ store = store, device_id = device_id, schema = schema,
				decrypt = TextCipher.decrypt,
				statement = SqliteWriter.derived_statement })
		end,
		now_ts = function() return os.date("%Y-%m-%d %H:%M:%S") .. ".000" end,
		logger = Logger,
	})
	_ledger.import_after = 0
	Logger.info(LOG, "Foreign metrics import ready.")
end

--- Initialises the keystats.
--- @param opts table { log_dir?, password_apps?, sqlite_path?, metrics_dir?, defer?,
---   persistent_sqlite? (the daemon: one long-lived sqlite3 for the synchronous writer) }
function M.init(opts)
	if _flush_state or _flush_stopping or _reset_request then return false end
	if not Preferences.admit() then return false end
	_flush_generation = _flush_generation + 1
	_flush_listeners = {}
	local options = type(opts) == "table" and opts or {}
	-- Validate canonical consent before initializing collectors or persistent data.
	local preferences = Preferences.snapshot()
	if SystemMetrics then SystemMetrics.bind_event_capture(may_record) end

	-- Initialise the underlying metrics collector if available.
	if Metrics then Metrics.init({}) end

	-- Set up log / SQLite directories for persistence.
	-- Through the resolver. The old "~" fallback was not expanded by io.open —
	-- Lua does no tilde expansion — so with HOME unset the keystats wrote its
	-- database into a literal directory named "~" beside the process.
	local ConfigPaths = require("settings.engine.paths")
	_log_dir = options.log_dir or ConfigPaths.config("logs")
	_sqlite_path = options.sqlite_path or ConfigPaths.metrics_path()

	-- Derive device ID from hostname.
	local hostname = "linux"
	-- The kernel's nodename, read in this process (what `hostname` prints, without
	-- a fork on every start).
	local fh_host = io.open("/proc/sys/kernel/hostname", "rb")
	if fh_host then
		hostname = fh_host:read("*l") or "linux"
		fh_host:close()
	end
	hostname = hostname:gsub("%s+", "")
	_device_id = "linux-" .. hostname

	-- A usable writer must also acknowledge migration and actual registration.
	_sqlite_admitted = false
	local open_called, open_result, open_reason = false, false, "sqlite_unavailable"
	if SqliteWriter then
		open_called, open_result, open_reason = pcall(SqliteWriter.open_db, _sqlite_path,
			{ persistent_child = options.persistent_sqlite == true })
	end
	local sqlite_opened = open_called and open_result == true
	-- The device id is the one of this host's by_device/ folder, which the
	-- other drivers import; the ledger is refused, never the local store.
	_ledger.exporter, _ledger.refusal = nil, nil
	local identity = nil
	if sqlite_opened then
		local resolved, identity_or_reason = pcall(LedgerSetup.resolve, hostname, options.metrics_dir)
		if resolved and type(identity_or_reason) == "table" then
			identity = identity_or_reason
			_device_id = identity.device_id
		else
			_ledger.refusal = tostring(identity_or_reason)
			Logger.error(LOG, "Metrics ledger refused (%s); metrics stay on this device only.", _ledger.refusal)
		end
	end
	_pointer.bind_fractions(_sqlite_path, _device_id)
	-- Verify the real device registration before any n-gram rewrite. A schema
	-- can contain the word "linux" in an unrelated constraint and still reject
	-- this OS; a failed transactional registration must leave keys untouched.
	local registration_ok, registered = false, false
	if sqlite_opened then
		registration_ok, registered = pcall(SqliteWriter.register_device, _device_id, hostname, "linux",
			identity and identity.os_version or "", identity and identity.host_signature or hostname)
	end
	local migration_ok, migrated = false, false
	if registration_ok and registered == true then
		migration_ok, migrated = pcall(SqliteWriter.ensure_token_encoding)
	end
	-- awake_ms follows Windows and macOS (keep-awake sessions); earlier
	-- sampled uptime is cleared and the definition's first date recorded.
	if migration_ok and migrated == true then
		migration_ok, migrated = pcall(SqliteWriter.ensure_awake_definition, _device_id, Calendar.capture().date)
	end
	local sqlite_ready = migration_ok and migrated == true
	-- The ledger exporter and the at-rest text migration gate no recording:
	-- the daemon runs them on its loop's first idle tick (options.defer), off
	-- the boot path, since each sqlite3 query is a process of its own (about
	-- 4 ms). Without a defer port (tests, tools) they run at the end of init.
	local after_admission = {}
	if sqlite_ready and identity then
		local metrics_dir = options.metrics_dir
		after_admission[#after_admission + 1] = function() LedgerSetup.start(identity, metrics_dir) end
	end
	local sqlite_unavailable = not SqliteWriter or (open_called and open_result == false and open_reason == "sqlite_unavailable")
	_storage_blocked = not sqlite_ready and not sqlite_unavailable
	if sqlite_ready then
		_sqlite_admitted = true
		if SqliteReader then migrate_legacy_categories() end
		-- A live walk owns the record; only a fresh process reads back what the
		-- previous one left open when it stopped without its final flush.
		if next(_walker_contexts) == nil then
			local recorded, read_ok = SqliteWriter.read_open_walk(_device_id)
			-- No record states what an empty one would: nothing is open.
			_persisted_open_walk, _recovered_walks = recorded or (read_ok and "[]" or nil), nil
			if recorded then
				_recovered_walks = decode_open_walk(recorded)
				if not _recovered_walks then
					Logger.warn(LOG, "Open session record is malformed; its sessions are not credited.")
				end
			elseif not read_ok then
				Logger.warn(LOG, "Open session record could not be read; sessions left open by a crash are not credited.")
			end
		end
		if SystemMetrics then
			local database, device = _sqlite_path, _device_id
			SystemMetrics.bind(database, device, function(date)
				if SqliteWriter.get_db_path() ~= database then return nil, false end
				return SqliteWriter.read_system_day(device, date)
			end)
		end
		Logger.info(LOG, "SQLite persistence active: %s", _sqlite_path)
	else
		if sqlite_opened then
			local closed, detail = pcall(SqliteWriter.close_db)
			if not closed or detail == false then Logger.error(LOG, "SQLite cleanup after failed admission was refused.") end
		end
		if _storage_blocked then
			Logger.error(LOG, "Metrics capture blocked: the SQLite store, migration or device registration was refused.")
		else
			Logger.info(LOG, "SQLite unavailable — JSON fallback active.")
		end
	end

	-- The stored encryption choice, read before the cipher is configured below:
	-- the migration this block launches depends on which posture is in force, so
	-- reading it afterwards would resume the wrong direction on the first start
	-- after the user changed it.
	_encrypt_enabled = preferences[KEY.METRICS_ENCRYPT]

	-- Push the configured posture into the cipher. Without this the cipher stayed
	-- off while get_privacy_state() reported the manifest's value, which is the
	-- "the box is ticked and nothing is encrypted" defect this feature replaced.
	if _encrypt_enabled and not TextCipher.is_available() then
		Logger.error(LOG, "At-rest encryption is configured on but unavailable — retaining ON and refusing plaintext persistence.")
	end
	TextCipher.set_enabled(_encrypt_enabled)
	Roi.sync(true)
	-- Resume only a pass a previous run left unfinished. Starting one
	-- unconditionally would re-read every stored row at every daemon start, on
	-- machines that may never have enabled the setting at all.
	if sqlite_available() then
		local mode = _encrypt_enabled and MigrationPlan.MODE_ENCRYPT or MigrationPlan.MODE_DECRYPT
		local device = _device_id
		after_admission[#after_admission + 1] = function()
			if sqlite_available() then TextMigration.resume(mode, device) end
		end
	end

	-- The user's stored choices, applied over the manifest defaults. Here rather
	-- than at module load: see the note beside the declarations.
	_enabled                    = preferences[KEY.METRICS_ENABLED]
	_private_filter_enabled     = preferences[KEY.METRICS_PRIVATE_FILTER_ENABLED]
	_secure_filter_enabled      = preferences[KEY.METRICS_SECURE_FILTER_ENABLED]
	_system_auth_filter_enabled = preferences[KEY.METRICS_SYSTEM_AUTH_FILTER_ENABLED]
	_disabled_list              = preferences[KEY.METRICS_DISABLED_APPS]
	_disabled_apps              = exclusion_set(_disabled_list)

	_hold_token = {}
	_hold_focus_app = nil
	_pause.user = false

	-- Custom password apps (reset then rebuild to avoid duplicates on re-init).
	if type(options.password_apps) == "table" then
		_secure_apps   = _default_secure_apps()
		_password_apps = _default_password_apps()
		for _, app in ipairs(options.password_apps) do
			_secure_apps[#_secure_apps + 1]     = app:lower()
			_password_apps[#_password_apps + 1] = app:lower()
		end
	end

	-- Track session start in milliseconds for unit consistency.
	_session_started_at = os.time() * 1000

	Logger.success(LOG, "Keystats initialised (log_dir=%s, password_apps=%d).",
		_log_dir, #_password_apps)
	-- A later init or a stop between now and the deferred tick retires these.
	local generation = _flush_generation
	local function run_after_admission()
		if generation ~= _flush_generation or not _sqlite_admitted then return end
		for _, task in ipairs(after_admission) do task() end
	end
	if type(options.defer) == "function" then options.defer(run_after_admission) else run_after_admission() end
	return not _storage_blocked
end


-- =========================================
-- =========================================
-- ======= 3/ Keystroke Recording ==========
-- =========================================
-- =========================================

--- Records a single keypress event with app context.
--- @param ch           string  The character typed.
--- @param timestamp_ms number  Monotonic timestamp in ms.
--- @param app_id       string|nil  The focused app identifier (from window_info).
--- @param scancode     number|nil  Physical evdev code captured at keydown.
local function ingest_keydown(ch, timestamp_ms, app_id, scancode)
	if not may_record() then return end
	local clock = capture_input_clock()

	-- A correction is an input event but types nothing, so neither speed readout
	-- counts it: the Windows widget is pushed for characters only and macOS
	-- leaves Backspace out of its typing rings. Counting it would make every
	-- held Backspace read as a burst of fast typing.
	local is_correction = ch == BACKSPACE_MARKER
	if type(timestamp_ms) == "number" then queue_session_events(forward_session(clock, "input", timestamp_ms, true), clock) end
	-- Forward to the base metrics collector if available.
	if Metrics and not is_correction then
		Metrics.on_keydown(ch, timestamp_ms)
	end
	-- Only text starts or keeps a typing burst (TWD-2): a correction, a new line
	-- or a Tab is neutral, as on Windows, which pushes characters only.
	if not is_correction and type(ch) == "string" and ch ~= "" and ch ~= "\n" and ch ~= "\r" and ch ~= "\t"
		and type(timestamp_ms) == "number" then
		LiveWpm.record_input(_live, timestamp_ms)
	elseif type(ch) == "string" and ch ~= "" and type(timestamp_ms) == "number" then
		-- A correction, a new line or a Tab keeps a live burst going (TWD-2).
		LiveWpm.observe_key(_live, "neutral", nil, false, timestamp_ms)
	end
	if not is_correction and type(ch) == "string" and ch ~= "" and type(timestamp_ms) == "number" then
		LiveWpm.record(_live, 1, timestamp_ms)
	end

	-- Per-app tracking. Focus polling is asynchronous; use an explicit Unknown
	-- bucket for the small startup/focus race rather than silently dropping a
	-- real physical character and breaking the raw-event audit trail.
	local resolved_app = (type(app_id) == "string" and app_id ~= "") and app_id or "Unknown"
	if type(ch) == "string" and ch ~= "" then
		record_app_key(resolved_app, ch, timestamp_ms, clock)
		local crossed = _typing_boundary[resolved_app] ~= nil and _typing_boundary[resolved_app] ~= _capture_boundary
		_typing_boundary[resolved_app] = _capture_boundary
		local pending = ensure_pending(resolved_app, clock, crossed)
		local delay = 0
		local previous_at = _typing_last_key_at[resolved_app]
		if not crossed and type(previous_at) == "number" and type(timestamp_ms) == "number" then
			delay = math.max(0, math.min(timestamp_ms - previous_at, MAX_TYPING_INTERVAL_MS))
		end
		_typing_last_key_at[resolved_app] = timestamp_ms
		pending.text[#pending.text + 1] = ch
		-- [text, inter-key delay, metadata] is the portable events_json shape
		-- consumed by the macOS/Windows projectors. `sk` deliberately identifies
		-- the physical source key; synthetic output never receives one.
		-- Omit `s` for manual input. Lua treats numeric 0 as truthy, so emitting
		-- { s = 0 } would be read as synthetic by the macOS portable-event walker.
		-- This matches Windows/macOS: only synthetic entries carry s=1/true.
		local meta = {}
		if type(scancode) == "number" and scancode > 0 then meta.sk = math.floor(scancode) end
		pending.events[#pending.events + 1] = { ch, delay, meta }
		-- Kept alongside the event rather than inside it: the three-element shape
		-- is the portable events_json contract the macOS and Windows projectors
		-- parse, and a fourth element would have to be understood by both. The
		-- hour a keystroke belongs to is only derivable from an absolute stamp —
		-- the delays are capped, so summing them drifts across every real pause.
		pending.times[#pending.events] = timestamp_ms
		pending.wall_times[#pending.events] = clock.wall_ms / MS_PER_SECOND
	end
end

--- Records one typed character (or the Backspace marker) for the metrics.
--- Counted and, at DEBUG, timed: this runs once per keystroke.
function M.on_keydown(ch, timestamp_ms, app_id, scancode)
	local started = Perf.clock()
	Perf.count("keystats.ingests")
	ingest_keydown(ch, timestamp_ms, app_id, scancode)
	Perf.span("keystats.ingest", started)
end

--- Records one physical Backspace press as a manual correction.
---
--- The hook reports Backspace through its control callback, never as text, so
--- before this entry point the daemon fed nothing for it: the walker's error
--- counts, hourly corrections and backspace n-grams only ever saw the deletions
--- a hotstring made. Every press counts, auto-repeat and Ctrl+Backspace
--- included, as on Windows and macOS: each is one deletion the user asked for.
--- @param app_id       string|nil Focused application identifier.
--- @param timestamp_ms number     Monotonic wall-clock timestamp in ms.
function M.record_correction(app_id, timestamp_ms)
	M.on_keydown(BACKSPACE_MARKER, timestamp_ms, app_id, EvdevCodes.KEY_BACKSPACE)
end


-- =========================================
-- =========================================
-- ======= 4/ Per-App Tracking =============
-- =========================================
-- =========================================

--- Records a keystroke for a specific application.
--- @param app_id       string  Application identifier.
--- @param ch           string  Character typed.
--- @param timestamp_ms number  Wall-clock timestamp.
record_app_key = function(app_id, ch, timestamp_ms, clock)
	if not may_record() then return end
	local live, dated = app_pair(app_id, timestamp_ms, clock)
	local interval = 0
	local crossed = _app_key_boundary[app_id] ~= nil and _app_key_boundary[app_id] ~= _capture_boundary
	_app_key_boundary[app_id] = _capture_boundary
	if not crossed and type(live.last_key_at) == "number" then
		local elapsed = timestamp_ms - live.last_key_at
		if elapsed > 0 then interval = math.min(elapsed, MAX_TYPING_INTERVAL_MS) end
	end
	local has_title = _current_title and live.titles[_current_title] ~= nil
	for _, app in ipairs({ live, dated }) do
		app.typing_time_ms = app.typing_time_ms + interval
		app.last_key_at = timestamp_ms
		if ch ~= BACKSPACE_MARKER then app.keystroke_count = app.keystroke_count + 1 end
		if has_title then
			app.titles[_current_title] = app.titles[_current_title] or new_title_row()
			app.titles[_current_title].c = app.titles[_current_title].c + 1
		end
		if type(ch) == "string" and ch ~= "" then
			local token = TokenEncoding.event_token(ch)
			app.ngrams[token] = (app.ngrams[token] or 0) + 1
		end
	end
	live.wpm_ring[#live.wpm_ring + 1] = timestamp_ms
	while #live.wpm_ring > WPM_RING_CAPACITY do table.remove(live.wpm_ring, 1) end
end

--- Records one app key while retaining its capture date independently of flush.
--- @param app_id string
--- @param ch string
--- @param timestamp_ms number
function M.record_app_key(app_id, ch, timestamp_ms)
	return record_app_key(app_id, ch, timestamp_ms, observe_calendar())
end

--- The admitted media policy, read once from the shared catalogue.
--- @return table|nil policy
local function media_policy()
	if _media_policy == nil then
		local ok, policy = pcall(function()
			local path = assert(require("core.fs.engine.paths").shared("layouts/data/keycodes/metrics_media_keys.json"))
			local body, status = require("core.fs.adapters.file_system").read_with_status(path)
			assert(status == "ok" and type(body) == "string", "the media catalogue is unreadable")
			return require("metrics.engine.media.store").policy(require("core.text.engine.json").decode(body))
		end)
		if not ok then
			Logger.error(LOG, "The media key catalogue was refused; media keys are not counted: %s.",
				ErrorDescription.describe(policy))
		end
		_media_policy = ok and policy or false
	end
	return _media_policy or nil
end

--- Reads the media catalogue before the first key instead of on its press.
--- A refused catalogue is logged by media_policy() and stays refused.
--- @return boolean loaded
function M.load_media_policy()
	return media_policy() ~= nil
end

--- The semantic media identity of an evdev key, nil for every other key.
--- @param scancode any Linux evdev key code.
--- @return string|nil media_id
function M.media_id(scancode)
	local policy = media_policy()
	return policy and policy.resolve_evdev(scancode) or nil
end

--- Buffers one admitted media entry, bounded while no media store accepts it.
local function append_media_event(entry)
	if #_pending_media_events >= MAX_PENDING_MEDIA_EVENTS then
		table.remove(_pending_media_events, 1)
		Logger.error(LOG, "Media key events waited past %d for a media store; the oldest was dropped.",
			MAX_PENDING_MEDIA_EVENTS)
	end
	_pending_media_events[#_pending_media_events + 1] = entry
end

--- Records one media key press under its semantic identity, as macOS does: the
--- dashboard's media panel counts it and the numeric heatmap never sees it.
--- @param app_id string|nil Focused application identifier.
--- @param scancode number Linux evdev key code of a catalogue media key.
--- @param device string|nil The source's device number (st_rdev), decimal.
--- @return boolean recorded
function M.record_media_press(app_id, scancode, device)
	if not may_record() then return false end
	local media_id = M.media_id(scancode)
	if not media_id then return false end
	if type(device) ~= "string" or not device:match("^[1-9]%d*$") then
		Logger.error(LOG, "A media key press has no device identity; it is not counted.")
		return false
	end
	local clock = observe_calendar()
	local seconds = math.floor(clock.wall_ms / 1000)
	local entry = { action = "physical_media_press", media_id = media_id, capture = MEDIA_CAPTURE,
		device = device, app = dashboard_app_name((type(app_id) == "string" and app_id ~= "") and app_id or "Unknown"),
		-- The local date leads, as the day projections read the date from it.
		timestamp = clock.date .. os.date(" %H:%M:%S", seconds)
			.. string.format(".%03d", math.floor(clock.wall_ms % 1000)) }
	append_media_event(entry)
	_media_presses[device .. ":" .. tostring(math.floor(scancode))] = entry
	return true
end

--- Records the release of a media key with its hold, under the press's identity.
--- @param scancode number Linux evdev key code.
--- @param device string|nil The source's device number, decimal.
--- @param held_ms number How long the key was held.
--- @return boolean recorded
function M.record_media_release(scancode, device, held_ms)
	local key = tostring(device) .. ":" .. tostring(math.floor(tonumber(scancode) or 0))
	local press = _media_presses[key]
	_media_presses[key] = nil
	if not press or not may_record() or type(held_ms) ~= "number" or held_ms < 0 then return false end
	local entry = { action = "physical_media_release", hold_ms = math.floor(held_ms) }
	for _, name in ipairs({ "media_id", "capture", "device", "app", "timestamp" }) do entry[name] = press[name] end
	append_media_event(entry)
	return true
end

--- Records one physical evdev keydown for the layout-independent heatmap.
--- This is intentionally separate from on_keydown(): control/modifier keys do
--- not produce text output but are still genuine user presses. Callers must
--- invoke it exactly once per device keydown, before printable output handling.
--- @param app_id string|nil Focused application identifier.
--- @param scancode number Linux evdev key code.
--- @param timestamp_ms number Event time in ms.
--- @param shortcut boolean|nil A Ctrl, Alt or Super chord: it ends the typing burst.
--- @param keymap_role string|false|nil The modifier role the live keymap gave the
---   key (keyboard_hook.held_modifier_role), false for none, nil when unknown.
function M.record_physical_key(app_id, scancode, timestamp_ms, shortcut, keymap_role)
	if not may_record() then return end
	if type(scancode) ~= "number" or scancode <= 0 then return end
	-- The history stamp is rounded; pointer activity uses this same precise clock.
	-- A physical key alone never starts a typing burst: text does (ingest_keydown).
	-- The typing burst rule (TWD-2): evdev code → role from the shared files.
	local TypingKeys = require("metrics.engine.wpm.typing_keys")
	local index, index_err, first_failure = TypingKeys.native_index("evdev", {
		shared = require("core.fs.engine.paths").shared, read = require("core.fs.adapters.file_system").read })
	if first_failure then
		Logger.error(LOG, "Typing burst keys unreadable (%s): no key ends a burst until a reload.", tostring(index_err))
	end
	-- The keymap, not the position, says whether a modifier types text.
	local role = TypingKeys.keymap_role(index and index[scancode] or nil, keymap_role)
	LiveWpm.observe_key(_live, role, scancode, shortcut == true, Monotonic.now_ms())
	local resolved_app = (type(app_id) == "string" and app_id ~= "") and app_id or "Unknown"
	local live, dated = app_pair(resolved_app, timestamp_ms)
	local code = math.floor(scancode)
	for _, app in ipairs({ live, dated }) do
		app.physical_scancodes[code] = (app.physical_scancodes[code] or 0) + 1
	end
end

--- Records one physical key release: a modifier tapped alone ends the burst.
--- @param scancode number Linux evdev key code.
function M.record_physical_release(scancode)
	if not may_record() or type(scancode) ~= "number" then return end
	LiveWpm.observe_release(_live, scancode, Monotonic.now_ms())
end

--- Ends the typing burst: the focus moved to another window.
function M.end_typing_burst()
	LiveWpm.record_break(_live, Monotonic.now_ms())
end

ensure_pending = function(app_id, clock, after_exclusion)
	assert(type(clock) == "table" and type(clock.layout) == "string", "Raw metrics require captured physical context")
	local pending = _pending_typing_events[app_id]
	if not pending then pending = { runs = {} }; _pending_typing_events[app_id] = pending end
	local run = pending.runs[#pending.runs]
	if after_exclusion or not run or run.date ~= clock.date or run.layout ~= clock.layout then
		-- A run that follows an exclusion settles the walk before it, so its
		-- first key continues no sequence typed before the hidden span.
		run = { date = clock.date, ts = clock.ts, layout = clock.layout, after_exclusion = after_exclusion == true,
			text = {}, events = {}, times = {}, wall_times = {} }
		pending.runs[#pending.runs + 1] = run
	end
	return run
end

local function add_synthetic_ngram(app, char, source)
	local token = TokenEncoding.event_token(char)
	app.ngrams[token] = (app.ngrams[token] or 0) + 1
	app.ngram_sources[token] = app.ngram_sources[token] or {}
	app.ngram_sources[token][source] = (app.ngram_sources[token][source] or 0) + 1
end

--- What actually gets persisted for one synthetic character.
---
--- For a private expansion the SHAPE is preserved — one entry per character, so
--- counts, timings and the net-gain arithmetic stay correct — while the
--- character itself is replaced. Dropping the entries instead would be worse
--- than the leak: the per-character record is what tells the daemon these
--- characters were synthetic, and without it the physical echoes fall through as
--- ordinary human keystrokes and the secret lands in the metrics anyway, in a
--- different column. macOS reached the same conclusion; the comment above its
--- `notify_synthetic` says so at length.
---
--- Backspace markers are never redacted: they carry no content, and rewriting
--- them would desynchronise the deletion count.
--- @param char string
--- @param is_private boolean|nil
--- @return string
local function recorded_char(char, is_private)
	if is_private and char ~= BACKSPACE_MARKER then return PRIVATE_PLACEHOLDER_CHAR end
	return char
end

--- @param is_private boolean|nil True when `text` is PII and must be redacted.
local function append_synthetic_events(app_id, text, source, deletes, is_private, clock)
	assert(type(clock) == "table", "Synthetic metrics require captured input context")
	local pending = ensure_pending(app_id, clock)
	local dated = daily_stats.app(clock.date, app_id, clock.mono_ms)
	-- Generated output owns its capture clock, including before the first manual
	-- key or after a delayed completion crosses into another calendar day.
	local at = clock.mono_ms
	for _ = 1, math.max(0, math.floor(tonumber(deletes) or 0)) do
		pending.events[#pending.events + 1] = { BACKSPACE_MARKER, 0, { s = 1, st = source } }
		pending.times[#pending.events] = at
		pending.wall_times[#pending.events] = clock.wall_ms / MS_PER_SECOND
		add_synthetic_ngram(dated, BACKSPACE_MARKER, source)
		add_synthetic_ngram(_app_stats[app_id], BACKSPACE_MARKER, source)
	end
	if type(text) ~= "string" or text == "" then return end
	local ok, len = pcall(utf8.len, text)
	if not ok or not len then
		-- A malformed sequence has no codepoints to walk, so the whole string is
		-- recorded as one entry. Redacting it to a single placeholder loses the
		-- length, which is the price of not being able to count the characters —
		-- and losing the length is the right way round.
		local blob = recorded_char(text, is_private)
		pending.events[#pending.events + 1] = { blob, 0, { s = 1, st = source } }
		pending.times[#pending.events] = at
		pending.wall_times[#pending.events] = clock.wall_ms / MS_PER_SECOND
		add_synthetic_ngram(dated, blob, source)
		add_synthetic_ngram(_app_stats[app_id], blob, source)
		return
	end
	for _, codepoint in utf8.codes(text) do
		local char = recorded_char(utf8.char(codepoint), is_private)
		pending.events[#pending.events + 1] = { char, 0, { s = 1, st = source } }
		pending.times[#pending.events] = at
		pending.wall_times[#pending.events] = clock.wall_ms / MS_PER_SECOND
		add_synthetic_ngram(dated, char, source)
		add_synthetic_ngram(_app_stats[app_id], char, source)
	end
end

--- Records a completed static-hotstring expansion for metrics parity.
--- The physical trigger remains part of manual input; the dashboard subtracts
--- hs_input_chars from the generated output to calculate the net gain.
--- @param app_id string Focused application identifier.
--- @param trigger string Typed hotstring trigger.
--- @param replacement string Generated replacement text.
--- @param timestamp_ms number Event timestamp.
--- @param h_type string|nil Expansion kind, as the dashboard groups them.
--- @param deletes number|nil Characters erased before the replacement was typed.
--- @param is_private boolean|nil True when the payload is PII.
---   Two sinks are affected, and only one of them is skipped. The per-character
---   synthetic record is REDACTED, never dropped — see `recorded_char`. The
---   events_hotstring row is dropped outright, because BOTH its columns are
---   secret: the replacement is the IBAN, and the trigger is its first six
---   characters. Redacting only the replacement would still leak. macOS makes
---   the same split — `expander.lua` skips `log_hotstring` and forwards the flag
---   to `notify_synthetic`.
--- Records that a suggestion was OFFERED to the user.
---
--- The counterpart of the trigger counters, which record the ones TAKEN. The
--- acceptance rate is the ratio of the two, so with this never recorded the
--- dashboard divided by nothing and reported 0% on a driver whose suggestions
--- were being accepted all day — indistinguishable from a feature nobody uses,
--- which is exactly the conclusion it invites.
---
--- Only the count is kept. What was offered is not: a suggestion the user did
--- not take is the strongest signal in the database about what they were about
--- to type, and it has none of the justification the accepted ones have.
--- @param app_id string Application identifier.
--- @param kind string "hotstring" or "llm".
--- @param timestamp_ms number|nil
function M.record_suggestion(app_id, kind, timestamp_ms)
	if not may_record() or type(app_id) ~= "string" or app_id == "" then return end
	if M.is_unrecorded_app(app_id) then return end
	local field = (kind == "llm") and "llm_suggested" or "hs_suggested"
	local live, dated = app_pair(app_id, timestamp_ms)
	for _, app in ipairs({ live, dated }) do app[field] = app[field] + 1 end
	Logger.debug(LOG, "Suggestion offered (%s).", field)
end

--- Purges newly collected text while preserving cumulative numerical snapshots.
function Roi.close_text()
	Roi.owner.set_text_enabled(Roi.state, false)
	for index = #Roi.pending, 1, -1 do
		if Roi.pending[index].kind ~= "roi_snapshot" then table.remove(Roi.pending, index) end
	end
	-- During allocation the payload still aliases this provisional source. A
	-- reentrant activation retires it before the writer can begin a new append.
	-- After allocation returns, uncertain or acquired owners retain their debt.
	if _flush_state and _flush_state.constructing == true then
		local events = _flush_state.snapshot.buffers.roi
		for index = #events, 1, -1 do
			if events[index].kind ~= "roi_snapshot" then table.remove(events, index) end
		end
	end
end

--- Applies the requested and effective cipher policy without reopening old text.
--- @param current boolean|nil Re-read canonical policy outside input callbacks.
function Roi.sync(current)
	local policy = require("metrics.engine.privacy.roi_policy")
	if current == true then Roi.canonical_off = policy.current() end
	local known_off = Roi.canonical_off == true
	-- A refused activation with an unsettled owner must not reopen capture.
	-- Only an off-input canonical observation after retirement can release it.
	if current == true and Roi.activation_blocked and known_off and _encrypt_enabled == false
		and not M.has_flush_debt() and not _flush_stopping then Roi.activation_blocked = false end
	local enabled = not Roi.activation_blocked and policy.text_enabled(_encrypt_enabled)
		and known_off
	if enabled then Roi.owner.set_text_enabled(Roi.state, true) else Roi.close_text() end
	return enabled
end

--- Transfers admitted ROI events to the same owned flush queue as other raw rows.
function Roi.queue(clock)
	return Roi.owner.drain(Roi.state, function(event)
		local meta = {}
		for key, value in pairs(event) do
			if key ~= "type" and key ~= "app" and key ~= "timestamp" then meta[key] = value end
		end
		Roi.pending[#Roi.pending + 1] = {
			ts = event.timestamp, date = clock.date, kind = event.type,
			app = dashboard_app_name(event.app), meta = meta,
		}
		return true
	end)
end

--- Counts only a completed expansion admitted by record_hotstring.
function Roi.record_hotstring(app_id, trigger, replacement, timestamp_ms, is_private, clock)
	Roi.sync()
	Roi.owner.hotstring(Roi.state, trigger, replacement, is_private, timestamp_ms or clock.mono_ms, app_id, clock.ts)
	Roi.queue(clock)
end

--- Drops an interrupted physical fragment without resetting accepted ROI counters.
function M.discard_roi()
	Roi.owner.discard(Roi.state)
end

--- Admits metadata already joined by the existing privacy owner to a native window.
--- @param context table|nil { app_id, native_identity, title }.
--- @return table|nil Portable context stamped at this observation.
--- @return table|nil Capture clock, only after policy and identity admit the input.
function Roi.context(context)
	-- Cipher synchronisation must still retire pending text when another gate
	-- refuses capture. Neither refusal may consult physical or calendar owners.
	if not Roi.sync() or not may_record() or type(context) ~= "table" or M.is_unrecorded_app(context.app_id) then
		Roi.owner.discard(Roi.state)
		return nil
	end
	local portable = { app = context.app_id, window = context.native_identity, title = context.title }
	if not Roi.owner.valid_context_identity(portable) then Roi.owner.discard(Roi.state); return nil end
	local clock = capture_input_clock()
	portable.timestamp = clock.ts
	return portable, clock
end

--- Publishes focus observations even when no character was typed between windows.
--- @param context table|nil Existing privacy owner's joined native context.
function M.observe_roi_context(context)
	local portable = Roi.context(context)
	if not portable then return false end
	return Roi.owner.observe(Roi.state, portable)
end

--- Observes admitted physical text and excludes the live catalogue's known triggers.
--- @param text string Physical text, never synthetic output.
--- @param context table Existing privacy owner's joined native context.
--- @param known_trigger function Returns exactly false only for an unknown trigger.
function M.record_roi_text(text, context, known_trigger)
	local portable, clock = Roi.context(context)
	if not portable then return false end
	local admitted = Roi.owner.text(Roi.state, text, portable, known_trigger)
	Roi.queue(clock)
	return admitted
end

--- Observes a physical editing key in the keyboard hook's control vocabulary.
--- @param key string Linux control-key name.
--- @param detail table|nil Modifier metadata captured with the physical event.
--- @param context table Existing privacy owner's joined native context.
--- @param known_trigger function Live catalogue lookup.
function M.record_roi_key(key, detail, context, known_trigger)
	local names = { backspace = "Backspace", enter = "Enter", tab = "Tab", escape = "Escape",
		pageup = "PageUp", pagedown = "PageDown", home = "Home", ["end"] = "End",
		left = "Left", right = "Right", up = "Up", down = "Down", delete = "Delete", insert = "Delete" }
	local mods = type(detail) == "table" and type(detail.mods) == "table" and detail.mods or {}
	if key == "shortcut" or mods.ctrl or mods.alt or mods.meta then Roi.sync(); Roi.owner.discard(Roi.state); return false end
	local portable, clock = Roi.context(context)
	if not portable then return false end
	local admitted = Roi.owner.key(Roi.state, names[key], portable, known_trigger)
	Roi.queue(clock)
	return admitted
end

--- @param replay_terminator string|nil Already typed delimiter erased and replayed after the replacement.
function M.record_hotstring(app_id, trigger, replacement, timestamp_ms, h_type, deletes, is_private, replay_terminator)
	if not may_record() or type(app_id) ~= "string" or app_id == "" then return end
	if M.is_unrecorded_app(app_id) then return end
	if type(replacement) ~= "string" then return end
	local clock = capture_input_clock()
	Roi.record_hotstring(app_id, trigger, replacement, timestamp_ms, is_private, clock)
	if replacement == "" then return end
	local live, dated = app_pair(app_id, timestamp_ms, clock)
	for _, app in ipairs({ live, dated }) do
		app.hs_chars = app.hs_chars + char_count(replacement)
		app.hs_triggers = app.hs_triggers + 1
		app.hs_input_chars = app.hs_input_chars + char_count(type(trigger) == "string" and trigger or "")
	end
	local erased = deletes ~= nil and deletes or char_count(type(trigger) == "string" and trigger or "")
	append_synthetic_events(app_id, replacement, "hotstring", erased, is_private, clock)
	-- This public delimiter already exists in the physical input journal. Keep
	-- its replay in the ordered stream without changing the logical replacement.
	if type(replay_terminator) == "string" and replay_terminator ~= "" then
		append_synthetic_events(app_id, replay_terminator, "hotstring", 0, false, clock)
	end
	if type(timestamp_ms) == "number" then
		-- The group names the colour the readouts take; a private expansion
		-- still colours them — the colour says a hotstring fired, not what it typed.
		-- The live speed counts the produced text: the erased trigger leaves it
		-- and the replayed delimiter comes back (MET-17, as on macOS).
		local replayed = type(replay_terminator) == "string" and char_count(replay_terminator) or 0
		LiveWpm.retract(_live, erased, timestamp_ms)
		LiveWpm.record(_live, char_count(replacement) + replayed, timestamp_ms)
		LiveWpm.mark_source(_live, "hotstring", h_type, timestamp_ms)
	end
	if is_private then
		Logger.debug(LOG, "Private expansion fired (content withheld).")
		return
	end
	_pending_hotstring_events[#_pending_hotstring_events + 1] = {
		ts = clock.ts,
		date = clock.date,
		app = dashboard_app_name(app_id),
		kind = "fired",
		trigger = trigger or "",
		replacement = replacement,
		h_type = h_type or "static",
		net_saved_chars = char_count(replacement) - char_count(trigger),
	}
end

--- Records a shortcut firing — an action the user triggered that types no text.
---
--- CapsWord, the selection transforms, the wrapping pairs and every action an
--- extension registers all end here. They produced nothing measurable before, so
--- "what did I actually use" — the question the dashboard exists to answer —
--- could only be answered about hotstrings on this driver.
---
--- Deliberately NOT counted as synthetic output: these actions type nothing of
--- their own. Adding them to the character totals would inflate the saved-
--- keystrokes figure with keystrokes nobody saved.
--- @param app_id string Focused application identifier.
--- @param key string What fired, e.g. "caps_word" or "wrap_selection".
--- @param timestamp_ms number|nil Event timestamp; unused today, taken for
---   symmetry with its siblings and so a caller need not know which of them
---   stamps its own time.
function M.record_shortcut(app_id, key, timestamp_ms)  -- luacheck: ignore 212
	if not may_record() then return end
	if M.is_unrecorded_app(app_id) then return end
	if type(key) ~= "string" or key == "" then
		Logger.warn(LOG, "record_shortcut(): no key name — the event would say only that "
			.. "something fired, so it is dropped.")
		return
	end
	local clock = observe_calendar()
	_pending_shortcut_events[#_pending_shortcut_events + 1] = {
		ts = clock.ts,
		date = clock.date,
		app  = dashboard_app_name(type(app_id) == "string" and app_id or "unknown"),
		key  = key,
	}
end

--- Binds the cursor position the pointer distance is measured from, in the
--- screen pixels Windows and macOS store, or no source with the reason.
--- @param read function|nil Returns x, y, or nil with a reason.
--- @param clock function|nil Monotonic milliseconds.
--- @param reason string|nil i18n key of why the distance is not measured.
function M.bind_pointer_position(read, clock, reason)
	_pointer.bind_position(read, clock, reason)
end

--- Whether the pointer distance is measured, for the menu and diagnostics.
--- @return table { measured, unit?, reason? }
function M.pointer_distance_availability()
	return _pointer.availability()
end

--- Binds what counting the touchpad's tap-to-click needs (pointer_metrics).
--- @param describe function|nil (source) -> { path, name, units_x, units_y } | nil, reason
--- @param read_setting function|nil (device) -> tap_to_click_setting answer
--- @param clock function|nil Monotonic milliseconds.
function M.bind_touchpads(describe, read_setting, clock)
	_pointer.bind_touchpads(describe, read_setting, clock)
end

--- Re-reads the tap-to-click setting of the touchpads in use, from the tick.
function M.refresh_tap_settings()
	_pointer.refresh_tap_settings()
end

--- Whether the touchpad taps are counted with the clicks, for the menu.
--- @return table { measured, reason? }
function M.tap_click_availability()
	return _pointer.tap_click_availability()
end

--- Records one report of an observed pointer for the mouse columns of
--- events_typing. The clicks, wheel turns and distance accumulate under the
--- focused application and are written with its next typing row, as macOS
--- carries them to the next flushed run. Gated like every recording entry
--- point, and never for an application whose input stays out of the metrics.
--- @param kind string "press", "motion", "frame", "dropped", "reset" or "contact" (pointer_metrics).
--- @param code integer|nil evdev code.
--- @param value integer|nil evdev value.
--- @param source any|nil Pointer device identity.
--- @param at_us number|nil Kernel time of a frame, in microseconds.
function M.record_pointer(kind, code, value, source, at_us)
	local admitted = may_record() and not M.is_unrecorded_app(_focused_app_id)
	-- A touch carries the context it lands in: its landing runs the click
	-- callback, which withdraws the field's verdict, and the tap-to-click it
	-- becomes ends on a later frame, as a clickpad press follows the landing.
	-- A mouse press is counted before that withdrawal
	-- (pointer-press-before-click); a touch's clicks are counted where it
	-- began (tap-click-touch-context), while no other verdict has been
	-- delivered since. false is a context in which nothing is recorded.
	local context = false
	if admitted and type(_focused_app_id) == "string" then
		context = { app = _focused_app_id, epoch = _verdict.epoch }
		-- A press or a touch begins a gesture: its own withdrawal of the field
		-- leaves the wheel turns, the travel and the next press or touch of a
		-- double-click or double tap counted here (pointer-span-context).
		if kind == "press" or kind == "contact" then _verdict.gesture = context end
	end
	-- A gesture's context outlives only the pointer's own withdrawals: a
	-- verdict delivered since, another focused application (on_app_focus), a
	-- pause or an exclusion ends it, and nothing is recorded under an ended
	-- one. The withdrawal forgot the focused application; the gesture keeps it.
	local gesture = nil
	if not admitted and _verdict.gesture then
		local began_in = _verdict.gesture
		if began_in.epoch == _verdict.epoch and may_record(true) and not M.is_unrecorded_app(began_in.app) then
			gesture, context = began_in, began_in
		else
			_verdict.gesture = nil
		end
	end
	local delta
	if not admitted and not gesture then
		_pointer.discard_frames()
		_pointer.forget_position()
		-- Keep device lifecycle, queue-loss and touch state in sync while
		-- collection is off; only the clicks of a touch begun admitted remain.
		if kind == "reset" or kind == "dropped" or kind == "frame" or kind == "contact" or kind == "press" then
			delta = _pointer.observe(kind, code, value, source, at_us, context)
		end
		if not (delta and delta.touch_context) then return end
	else
		delta = _pointer.observe(kind, code, value, source, at_us, context)
		if not delta then return end
	end
	local clicks, touch_clicks = delta.clicks, 0
	local began = delta.touch_context
	if began ~= nil then
		clicks = 0
		if began and began.epoch == _verdict.epoch and may_record(true) and not M.is_unrecorded_app(began.app) then
			touch_clicks = delta.clicks
		elseif admitted or gesture then
			-- A verdict read since the touch began is the one the click meets.
			clicks = delta.clicks
		end
	end
	if touch_clicks == 0 and not admitted and not gesture then return end
	local clock = capture_input_clock()
	queue_session_events(forward_session(clock, "input", clock.mono_ms, false), clock)
	local function credit(app_id, added_clicks, scrolls, distance)
		local pending = ensure_pending(app_id, clock)
		local mouse = pending.mouse or { clicks = 0, scrolls = 0, distance = 0 }
		mouse.clicks = mouse.clicks + added_clicks
		mouse.scrolls = mouse.scrolls + scrolls
		mouse.distance = mouse.distance + distance
		pending.mouse = mouse
	end
	if touch_clicks > 0 then credit(began.app, touch_clicks, 0, 0) end
	local app_id = admitted and _focused_app_id or (gesture and gesture.app)
	if type(app_id) ~= "string" or M.is_unrecorded_app(app_id) then return end
	if clicks > 0 or delta.scrolls > 0 or delta.distance > 0 then credit(app_id, clicks, delta.scrolls, delta.distance) end
end

--- Runs a pointer press's withdrawal of the focused field's verdict, the
--- click callback's. A touch keeps the context it began in through it, as
--- its clicks are counted there, and so does the gesture a press or a touch
--- begins, whose wheel turns, travel and next click are counted there too;
--- every other verdict, delivered or withdrawn, ends both (record_pointer).
--- @param withdraw function The withdrawal.
function M.withdraw_for_pointer(withdraw)
	assert(type(withdraw) == "function", "a pointer withdrawal is a function")
	assert(not _verdict.withdrawing, "a pointer withdrawal does not nest")
	_verdict.withdrawing = true
	local ok, failure = pcall(withdraw)
	_verdict.withdrawing = false
	if not ok then
		-- Whatever it left half done is no withdrawal a touch may cross.
		_verdict.epoch = _verdict.epoch + 1
		error(failure, 0)
	end
end

-- The events_llm kinds, with the fields each may carry. The table's CHECK constraint
-- knows only these four; anything else would be dropped silently by INSERT OR IGNORE.
local LLM_EVENT_FIELDS = {
	generation = { "count", "prompt_tokens", "completion_tokens", "total_tokens", "est_cost_usd" },
	suggested = { "count" },
	dismissed = { "all_predictions" },
	accepted = { "prediction", "all_predictions", "chosen_index", "deletes", "deleted_text", "net_saved_chars" },
}

--- Records one LLM prediction event in the canonical events_llm shape macOS and Windows write.
---
--- generation: a request answered (how many predictions, and the tokens the backend
--- reported). suggested: predictions were offered. dismissed: the offer went unused.
--- accepted: the user took one. The dashboard's AI tab reads exactly these rows; before
--- this existed only the per-application counters were kept, so the tab stayed empty.
--- @param app_id string Application identifier.
--- @param kind string "generation", "suggested", "dismissed" or "accepted".
--- @param fields table|nil The fields of that kind (LLM_EVENT_FIELDS).
function M.record_llm_event(app_id, kind, fields)
	if not may_record() or type(app_id) ~= "string" or app_id == "" then return end
	if M.is_unrecorded_app(app_id) then return end
	local allowed = LLM_EVENT_FIELDS[kind]
	if not allowed then
		Logger.error(LOG, "record_llm_event(): '%s' is not an events_llm kind; the event is dropped.", tostring(kind))
		return
	end
	fields = type(fields) == "table" and fields or {}
	local clock = observe_calendar()
	local row = {
		ts = clock.ts, date = clock.date,
		app = dashboard_app_name(app_id), kind = kind,
	}
	for _, name in ipairs(allowed) do row[name] = fields[name] end
	if kind == "accepted" and row.net_saved_chars == nil and type(row.prediction) == "string" then
		row.net_saved_chars = char_count(row.prediction) - math.max(0, tonumber(row.deletes) or 0)
	end
	_pending_llm_events[#_pending_llm_events + 1] = row
end

--- Records one connectivity transition (network_metrics) in events_network.
--- @param kind string One of keystats.network_transitions.KINDS.
--- @param fields table|nil Metadata; only the kind's own keys are kept.
function M.record_network_event(kind, fields)
	if not may_record() then return end
	local allowed = require("metrics.engine.system.network_transitions").KINDS[kind]
	assert(allowed, "not an events_network kind: " .. tostring(kind))
	-- Windows' KL_AppendLog refuses every entry while the focused app is
	-- filtered, connectivity included: the row would name that app.
	local app = M.last_app() or "unknown"
	if M.is_unrecorded_app(app) then return end
	fields = type(fields) == "table" and fields or {}
	local clock = observe_calendar()
	local meta = {}
	for _, name in ipairs(allowed) do meta[name] = fields[name] end
	_raw_pending.network[#_raw_pending.network + 1] = {
		ts = clock.ts, date = clock.date, kind = kind, app = dashboard_app_name(app), meta = meta,
	}
end

--- Records one physical copy or paste chord forwarded to the focused
--- application (keystats.clipboard_events), with the burst it completes. A copy
--- refused by a filter clears the copy provenance a later paste would carry.
--- @param app_id string Focused application identifier.
--- @param action string "copy" or "paste" (ClipboardEvents.classify_chord).
--- @param now_ms number Monotonic milliseconds.
--- @param excluded boolean|nil The daemon's own gate (script pause, privacy
---   admission, secure field) refused the chord's context.
function M.record_clipboard_chord(app_id, action, now_ms, excluded)
	assert(action == "copy" or action == "paste", "not a clipboard chord: " .. tostring(action))
	assert(type(now_ms) == "number", "a clipboard chord needs its time")
	local ClipboardEvents = require("metrics.engine.capture.clipboard_events")
	_clipboard.tracker = _clipboard.tracker
		or ClipboardEvents.new({ window_ms = Timings.ms("keystats", "paste_burst_window_ms") })
	if excluded == true or not may_record() or type(app_id) ~= "string" or app_id == ""
		or M.is_unrecorded_app(app_id) then
		if action == "copy" then _clipboard.tracker.invalidate() end
		return
	end
	local app = dashboard_app_name(app_id)
	local rows = action == "copy" and _clipboard.tracker.copy(now_ms, app) or _clipboard.tracker.paste(now_ms, app)
	local clock = observe_calendar()
	for _, row in ipairs(rows) do
		_clipboard.pending[#_clipboard.pending + 1] = {
			ts = clock.ts, date = clock.date, kind = row.kind, app = app, meta = row.meta,
		}
	end
end

--- Records one window-topology or capture-presence transition (topology_metrics).
--- The row carries the focused application, as Windows' Keystats.session_app.
--- @param kind string One of window_topology.KINDS or capture_presence.KINDS.
--- @param fields table|nil Metadata; only the kind's own keys are kept.
function M.record_topology_event(kind, fields)
	if not may_record() then return end
	-- The raw family of each kind: events_window_topo or events_av.
	local family, allowed = "window_topo", require("metrics.engine.system.window_topology").KINDS[kind]
	if not allowed then family, allowed = "av", require("metrics.engine.capture_presence").KINDS[kind] end
	assert(allowed, "not a window-topology or capture-presence kind: " .. tostring(kind))
	local app = M.last_app() or "unknown"
	if M.is_unrecorded_app(app) then return end
	fields = type(fields) == "table" and fields or {}
	local clock = observe_calendar()
	local meta = {}
	for _, name in ipairs(allowed) do meta[name] = fields[name] end
	local buffer = _raw_pending[family]
	buffer[#buffer + 1] = { ts = clock.ts, date = clock.date, kind = kind, app = dashboard_app_name(app), meta = meta }
end

--- Records successful automated output that is not a static hotstring (LLM,
--- clipboard expansion, etc.) in the same portable event format. It is called
--- only after the producer confirms success, so cancelled streamed output never
--- appears as a false logical keystroke.
function M.record_synthetic_output(app_id, text, source, timestamp_ms, deletes, input_chars)
	Roi.owner.discard(Roi.state)
	if not may_record() or type(app_id) ~= "string" or app_id == "" then return end
	if M.is_unrecorded_app(app_id) then return end
	if type(text) ~= "string" or text == "" then return end
	local kind = type(source) == "string" and source or "other"
	local live, dated, clock = app_pair(app_id, timestamp_ms, capture_input_clock())
	if kind == "llm" then
		for _, app in ipairs({ live, dated }) do
			app.llm_chars = app.llm_chars + char_count(text)
			app.llm_triggers = app.llm_triggers + 1
			app.llm_input_chars = app.llm_input_chars + math.max(0, math.floor(tonumber(input_chars) or 0))
		end
	end
	append_synthetic_events(app_id, text, kind, deletes, false, clock)
	if type(timestamp_ms) == "number" then
		LiveWpm.retract(_live, deletes, timestamp_ms)
		LiveWpm.record(_live, char_count(text), timestamp_ms)
		LiveWpm.mark_source(_live, kind, kind, timestamp_ms)
	end
end

--- Records a foreground application transition from the process lifecycle port.
--- @param app_id string|nil New focused application identifier.
--- @param timestamp_ms number|nil Monotonic transition timestamp in milliseconds.
function M.on_app_focus(app_id, timestamp_ms)
	if type(app_id) ~= "string" or app_id == "" then return end
	if _focused_app_id ~= app_id then _pointer.discard_frames(); _pointer.reseed() end
	-- Another application is news of the field: the pointer's activity is no
	-- longer the gesture's (record_pointer).
	if _verdict.gesture and _verdict.gesture.app ~= app_id then _verdict.gesture = nil end
	M.observe_hold_focus(app_id)
	local clock = observe_calendar()
	-- Gated like every other recording entry point: focus time and app
	-- switches are records too, and tracking them while recording is
	-- forbidden would persist them on the next flush. The in-flight interval
	-- is forgotten rather than closed — time that must not be recorded
	-- cannot be credited later without backfilling the forbidden gap.
	if not may_record() or M.is_unrecorded_app(app_id) then
		_focused_app_id, _focused_app_started_at = nil, nil
		_current_title, _title_since, _current_title_app = nil, nil, nil
		return
	end
	local now = type(timestamp_ms) == "number" and timestamp_ms or math.floor(Monotonic.now_ms())
	if _focused_app_id == app_id then return end
	-- A switch orphans the previous window: close its interval under the
	-- application that owned it. Left open, the next title change would
	-- close it against the incoming application and credit nothing — and
	-- every keystroke until then would miss its count the same way. Kept
	-- when the title was just reported for this same application: the daemon
	-- always sends title-then-focus together, and clearing there would
	-- orphan the window it just named.
	if _current_title and type(_title_since) == "number"
		and _current_title_app ~= nil and _current_title_app ~= app_id then
		local owner = _app_stats[_current_title_app]
		if owner then
			local row = owner.titles[_current_title]
			if row then
				local elapsed = math.max(0, now - _title_since)
				row.ms = row.ms + elapsed
				local dated = dated_title(clock.date, _current_title_app, _current_title, now)
				dated.ms = dated.ms + elapsed
			end
		end
		_current_title, _title_since, _current_title_app = nil, nil, nil
	end
	if _focused_app_id and type(_focused_app_started_at) == "number" then
		local elapsed = math.max(0, now - _focused_app_started_at)
		local previous = ensure_app_stats(_focused_app_id, _focused_app_started_at)
		previous.focus_time_ms = previous.focus_time_ms + elapsed
		local dated = daily_stats.app(clock.date, _focused_app_id, _focused_app_started_at)
		dated.focus_time_ms = dated.focus_time_ms + elapsed
		if focus_prefix then focus_prefix.closed = true end
		_pending_app_switch_events[#_pending_app_switch_events + 1] = {
			-- The instant is UTC and the day is local, which is the convention every
			-- other table here follows: a timestamp has to be comparable across
			-- machines, and a "day" is the user's day. Both were UTC until
			-- 2026-08-06, so for anyone east of Greenwich an evening application
			-- switch was filed under tomorrow while the keystrokes either side of it
			-- were filed under today.
			ts = clock.ts,
			date = clock.date,
			prev_app = dashboard_app_name(_focused_app_id),
			next_app = dashboard_app_name(app_id),
			duration_ms = elapsed,
		}
	end
	ensure_app_stats(app_id, now)
	_focused_app_id         = app_id
	_focused_app_started_at = now
	focus_prefix = focus_part(clock.date, app_id, now)
	Logger.debug(LOG, "Foreground application: %s.", app_id)
end

--- Returns per-app statistics.
--- @return table { [appId] = { keystrokes, first_seen } }
function M.get_app_stats()
	local result = {}
	local now = observe_calendar().mono_ms
	for app_id, stats in pairs(_app_stats) do
		local focus_time_ms = stats.focus_time_ms or 0
		local physical_scancodes = {}
		for code, count in pairs(stats.physical_scancodes or {}) do physical_scancodes[code] = count end
		if app_id == _focused_app_id and type(_focused_app_started_at) == "number" then
			focus_time_ms = focus_time_ms + math.max(0, now - _focused_app_started_at)
		end
		result[app_id] = {
			keystrokes = stats.keystroke_count,
			first_seen = stats.first_seen,
			typing_time_ms = stats.typing_time_ms or 0,
			focus_time_ms  = focus_time_ms,
			hs_chars       = stats.hs_chars or 0,
			hs_triggers    = stats.hs_triggers or 0,
			hs_input_chars = stats.hs_input_chars or 0,
			llm_chars = stats.llm_chars or 0,
			llm_triggers = stats.llm_triggers or 0,
			llm_input_chars = stats.llm_input_chars or 0,
			-- Named here as well as in the accumulator and the flush. This
			-- projection is the boundary the flush reads, and a field the
			-- accumulator increments but this does not copy is lost between the
			-- two with nothing to show for it — which is precisely how the three
			-- LLM counters above spent their existence.
			hs_suggested = stats.hs_suggested or 0,
			llm_suggested = stats.llm_suggested or 0,
			physical_scancodes = physical_scancodes,
		}
	end
	return result
end

--- Projects only the fields that own SQLite deltas and live n-gram overlays.
local function project_day(stats, date, app, clock)
	local focus = stats.focus_time_ms
	if focus_prefix and not focus_prefix.closed and not focus_prefix.dropped
		and focus_prefix.date == date and focus_prefix.app == app then
		focus = focus + math.max(0, clock.mono_ms - focus_prefix.started)
	end
	return {
		totals = {
			chars = stats.keystroke_count, time_ms = stats.typing_time_ms, app_time_ms = focus,
			hs_chars = stats.hs_chars, hs_triggers = stats.hs_triggers, hs_input_chars = stats.hs_input_chars,
			llm_chars = stats.llm_chars, llm_triggers = stats.llm_triggers, llm_input_chars = stats.llm_input_chars,
			hs_suggested = stats.hs_suggested, llm_suggested = stats.llm_suggested,
		},
		titles = stats.titles, kc_hold = stats.kc_hold, ngrams = stats.ngrams,
		ngram_sources = stats.ngram_sources, physical_scancodes = stats.physical_scancodes,
	}
end

--- Captures the exact dated owners without advancing their committed watermarks.
local function snapshot_calendar(clock)
	clock = observe_calendar(clock)
	-- A foreground interval is data even before its first character.
	if focus_prefix and not focus_prefix.closed and not focus_prefix.dropped then
		daily_stats.app(focus_prefix.date, focus_prefix.app, focus_prefix.started)
	end
	local snapshot = daily_stats.snapshot(function(stats, date, app) return project_day(stats, date, app, clock) end)
	if focus_prefix then
		snapshot.focus = { owner = focus_prefix, duration = math.max(0, clock.mono_ms - focus_prefix.started) }
	end
	return snapshot
end

--- Retires closed-day RAM only when the exact source covered by COMMIT is unchanged.
local function prune_calendar(snapshot)
	local clock = calendar_observation
	local retired = daily_stats.prune(snapshot,
		function(stats, date, app) return project_day(stats, date, app, clock) end, clock.date)
	for _, date in ipairs(retired) do
		_flushed_app_totals[date], _flushed_app_titles[date], _flushed_app_holds[date] = nil, nil, nil
		_flushed_app_ngrams[date], _flushed_app_scancodes[date], _flushed_app_sources[date] = nil, nil, nil
	end
end

--- Adds each unflushed dated counter to its own persisted calendar day.
local function add_live_manifest_delta(manifest)
	local result = TableUtil.shallow_copy(manifest)
	for date, apps in pairs(snapshot_calendar().values) do
		result[date] = TableUtil.shallow_copy(manifest[date] or {})
		for app, state in pairs(apps) do
			local previous = (_flushed_app_totals[date] or {})[app] or {}
			local app_key = ManifestKeys.encode(app)
			local entry = TableUtil.shallow_copy(result[date][app_key] or { category = "Unknown" })
			for field, value in pairs(state.totals) do
				local output = field == "time_ms" and "time" or field
				entry[output] = (entry[output] or 0) + math.max(0, value - (previous[field] or 0))
			end
			result[date][app_key] = entry
		end
	end
	return result
end

--- @return table manifest Persisted manifest, partial when a query failed.
--- @return boolean complete Whether every native query was accepted.
local function persisted_manifest()
	-- An unavailable store cannot certify that no historical rows exist.
	if not (sqlite_available() and SqliteReader) then return {}, false end
	local revision = SqliteWriter.get_revision and SqliteWriter.get_revision() or nil
	local cached = _projection_cache.manifest
	if cached.manifest and revision ~= nil and cached.revision == revision then
		return cached.manifest, true
	end
	local fresh, complete = SqliteReader.read_manifest(_sqlite_path)
	-- A partial manifest is shown but never cached, so the next read retries
	if complete then
		_projection_cache.manifest = { revision = revision, manifest = fresh }
	end
	return fresh, complete == true
end

--- Drops the cached projection so the next read rebuilds from the database.
--- @return boolean True once it is dropped; false while a flush owes the store.
function M.forget_manifest()
	if M.has_flush_debt() or _flush_stopping then return false end
	_projection_cache = { manifest = {}, today = {} }
	return true
end

--- The dashboard's reset control: the cached projection, and Ergopti Studio's
--- saved « My typing » read, derived from the same store (Windows retires both
--- on the same reset).
---
--- The reset clears the filters and expects the next payload to be a clean
--- rebuild. Linux answered nothing at all, so the button reset the page and
--- left the backend serving the same cached manifest it had before — the one
--- visible symptom being that a reset changed nothing.
--- @return boolean True once neither remains.
function M.clear_cache()
	if not M.forget_manifest() then return false end
	if _sqlite_path ~= nil and not require("metrics.engine.studio_snapshot").retire(_sqlite_path) then
		Logger.error(LOG, "The saved Ergopti Studio read could not be retired; caches were not fully purged.")
		return false
	end
	Logger.info(LOG, "Dashboard cache cleared at the user's request.")
	return true
end

-- An editor retains the exact file image observed before its native dialogs.
local app_category_edits = setmetatable({}, { __mode = "k" })

--- Captures an opaque, single-use category source for an interactive edit.
--- @return table|nil receipt Source authority, or nil when capture is refused.
function M.capture_app_category_edit()
	if M.has_flush_debt() or _flush_stopping then return nil end
	local model, _, source = AppCategoryFile.load_owned()
	if not model or not source then return nil end
	local receipt = {}
	app_category_edits[receipt] = { model = model, source = source }
	return receipt
end

--- Stores a category in the shared dashboard file, optionally against an interactive edit receipt.
--- @param app_name string
--- @param category string
--- @param score number|nil
--- @param receipt table|nil Single-use receipt from capture_app_category_edit().
--- @return boolean persisted
function M.set_app_category(app_name, category, score, receipt)
	local edit
	if receipt ~= nil then
		edit = app_category_edits[receipt]
		if not edit then return false end
		app_category_edits[receipt] = nil
	end
	if M.has_flush_debt() or _flush_stopping then return false end
	if type(app_name) ~= "string" or app_name == "" then
		Logger.error(LOG, "set_app_category(): an application name is required.")
		return false
	end
	if type(category) ~= "string" or category == "" then
		Logger.error(LOG, "set_app_category(): a category is required for '%s'.", app_name)
		return false
	end
	local model, source
	if edit then
		model, source = edit.model, edit.source
	else
		local reason
		model, reason, source = AppCategoryFile.load()
	end
	if not model then return false end
	local stored, reason = AppCategoryStore.set(model, app_name, category, tonumber(score) or 0)
	if not stored then
		Logger.error(LOG, "set_app_category(): refused for '%s': %s.", app_name, tostring(reason))
		return false
	end
	if not AppCategoryFile.save(model, source) then return false end
	-- The cached manifest was built before the edit, and the page re-reads
	-- immediately after it. Without this the user sees their change reverted and
	-- tries again. The Studio's saved read holds no category: it stays.
	M.forget_manifest()
	Logger.debug(LOG, "Category for '%s': %s (score %s).", app_name, category, tostring(score))
	return true
end

local function empty_ngrams()
	return { c = {}, bg = {}, tg = {}, qg = {}, pg = {}, hx = {}, hp = {}, w = {}, sc = {}, sc_bg = {}, w_bg = {}, kc = {}, sc_kb = {} }
end

--- Adds a capture-dated character/source/physical-key delta to one destination.
local function add_app_ngram_delta(target, stats, date, app)
	local previous = (_flushed_app_ngrams[date] or {})[app] or {}
	local sources = (_flushed_app_sources[date] or {})[app] or {}
	for token, count in pairs(stats.ngrams) do
		local delta = math.max(0, count - (previous[token] or 0))
		if delta > 0 then
			local item = target.c[token] or { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			item.c = item.c + delta
			local current, old = stats.ngram_sources[token] or {}, sources[token] or {}
			item.hs = item.hs + math.max(0, (current.hotstring or 0) - (old.hotstring or 0))
			item.llm = item.llm + math.max(0, (current.llm or 0) - (old.llm or 0))
			for label, value in pairs(current) do
				if Utils.is_other_synthetic_source(label) then item.o = item.o + math.max(0, value - (old[label] or 0)) end
			end
			target.c[token] = item
		end
	end
	local physical = (_flushed_app_scancodes[date] or {})[app] or {}
	for code, count in pairs(stats.physical_scancodes) do
		local delta = math.max(0, count - (physical[code] or 0))
		if delta > 0 then
			local key = tostring(code)
			local item = target.sc_kb[key] or { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			item.c = item.c + delta
			target.sc_kb[key] = item
		end
	end
end

--- Layers unflushed source into its requested historical or current-day slice.
local function add_live_ngram_delta(payload, apps, start_date, end_date, clock)
	local selected = {}
	for _, app in ipairs(type(apps) == "table" and apps or {}) do
		if type(app) == "string" and app ~= "" then selected[app] = true end
	end
	local unrestricted = next(selected) == nil
	local future_requested = SqliteReader.includes_future(start_date, end_date, clock.date)
	for date, entries in pairs(snapshot_calendar(clock).values) do
		if (date <= clock.date or future_requested) and SqliteReader.includes_date(date, start_date, end_date) then
			for app, stats in pairs(entries) do
				if unrestricted or app == "Unknown" or selected[app] then
					local target = payload.historical
					if date == clock.date then
						payload.today[app] = payload.today[app] or empty_ngrams()
						target = payload.today[app]
					end
					add_app_ngram_delta(target, stats, date, app)
				end
			end
		end
	end
end

--- Builds the shared manifest/prefetch contract consumed by both metrics UIs.
--- Historical rows come from SQLite; only the unflushed in-memory delta is
--- layered on top, so refreshing a dashboard never double-counts a session.
--- A failed SQLite query still yields the rows that were read, flagged with
--- `metrics_manifest_incomplete` or `_prefetch_data.incomplete`.
--- @return table Metrics prefetch payload matching the macOS/Windows schema.
function M.get_dashboard_payload(opts)
	if M.is_flush_pending() then return nil, "SQLite flush pending" end
	if not SqliteReader then return nil, "SQLite projection unavailable" end
	local options = type(opts) == "table" and opts or {}
	local categories = {}
	if sqlite_available() then
		local model = AppCategoryFile.load()
		if model == nil then return nil, "app category file unavailable" end
		categories = AppCategoryStore.projection(model)
	end
	local persisted, manifest_complete = persisted_manifest()
	local manifest = add_live_manifest_delta(persisted)
	local prefetch = nil
	if options.include_prefetch ~= false then
		prefetch = M.get_range_payload(nil, nil, nil)
	end
	return {
		metrics_manifest = manifest,
		user_categories  = categories,
		app_icons        = {},
		_prefetch_data   = prefetch,
		metrics_manifest_incomplete = not manifest_complete or nil,
		driver_meta      = { os = "linux", heatmap_id = "sc_kb", unmeasured = M.unmeasured_kpis() },
	}
end

--- The dashboard KPIs this session cannot measure, each with the i18n key of
--- its reason, so the page shows « — » and why instead of a zero that reads as
--- measured. The Metrics menu names the same ones.
--- @return table { [kpi] = reason_key }
function M.unmeasured_kpis()
	local out = {}
	if SystemMetrics and type(SystemMetrics.space_change_availability) == "function" then
		local availability = SystemMetrics.space_change_availability()
		if type(availability) == "table" and availability.measured == false then
			out.space_switches = assert(availability.reason, "an unmeasured metric names its reason")
		end
	end
	return out
end

--- Returns n-grams for one UI-selected range without rebuilding the manifest.
--- @param start_date string|nil Inclusive range start.
--- @param end_date string|nil Inclusive range end.
--- @param apps table|nil Selected application IDs.
function M.get_range_payload(start_date, end_date, apps)
	if M.is_flush_pending() then return nil, "SQLite flush pending" end
	if not SqliteReader then return nil, "SQLite projection unavailable" end
	local clock = observe_calendar()
	local bounds = SqliteReader.split_bounds(start_date, end_date, clock.date)
	-- RAM remains useful, but unavailable SQLite history is not a complete range.
	local payload, complete = { historical = empty_ngrams(), today = {} }, false
	if sqlite_available() then
		payload, complete = SqliteReader.read_range_split_today(_sqlite_path, start_date, end_date, apps, bounds.today)
	end
	-- The page shows the partial counts and says the history is incomplete
	payload.incomplete = not complete or nil
	payload.historical = payload.historical or empty_ngrams()
	payload.today = payload.today or {}
	add_live_ngram_delta(payload, apps, start_date, end_date, clock)
	return payload
end

--- Today's n-grams of every app, for the typing dashboard's live refresh.
--- The page keeps the history it holds, so only today's rows are projected:
--- the persisted ones, read from SQLite once per revision and day, plus the
--- unflushed delta, layered on a copy as in a range read.
--- @return table|nil payload { today, today_date, incomplete? }; nil, reason
---   while a flush is pending or the projection is unavailable.
function M.get_today_payload()
	if M.is_flush_pending() then return nil, "SQLite flush pending" end
	if not SqliteReader then return nil, "SQLite projection unavailable" end
	local clock = observe_calendar()
	local date = clock.date
	local revision = sqlite_available() and SqliteWriter.get_revision and SqliteWriter.get_revision() or nil
	local persisted, complete
	local cached = _projection_cache.today
	if cached.today and revision ~= nil and cached.revision == revision and cached.date == date then
		persisted, complete = cached.today, true
	else
		-- An unavailable store cannot certify that today has no persisted rows.
		persisted, complete = {}, false
		if sqlite_available() then
			local bounds = SqliteReader.split_bounds(date, date, date)
			local read
			read, complete = SqliteReader.read_range_split_today(_sqlite_path, date, date, nil, bounds.today)
			persisted, complete = read.today or {}, complete == true
		end
		-- A partial read is shown but never kept, so the next refresh retries
		_projection_cache.today = { revision = complete and revision or nil, date = date,
			today = complete and persisted or nil }
	end
	local payload = { historical = empty_ngrams(), today = TableUtil.deep_copy(persisted) }
	add_live_ngram_delta(payload, nil, date, date, clock)
	return { today = payload.today, today_date = date, incomplete = not complete or nil }
end


-- =========================================
-- =========================================
-- ======= 5/ Password Detection ===========
-- =========================================
-- =========================================

--- Checks whether an app ID indicates a password/secure field.
--- @param app_id string|nil
--- @return boolean
function M.is_password_app(app_id)
	if type(app_id) ~= "string" then return false end
	local lower = app_id:lower()

	-- Two lists, two flags, matching the "secure_field" and "system_auth"
	-- categories of the shared no-persist corpus. With both flags at their
	-- manifest default (true) the union is exactly the flat list this replaced,
	-- so coverage is unchanged unless the user deliberately turns a filter off.
	if _secure_filter_enabled then
		for _, pattern in ipairs(_secure_apps) do
			if lower:find(pattern, 1, true) then return true end
		end
	end
	if _system_auth_filter_enabled then
		for _, pattern in ipairs(_SYSTEM_AUTH_APPS) do
			if lower:find(pattern, 1, true) then return true end
		end
	end
	return false
end

--- Whether the user excluded this application from recording. Unlike a password
--- application this blocks the metrics only: hotstrings and predictions work there.
--- @param app_id string|nil Application identifier.
--- @return boolean
function M.is_app_excluded(app_id)
	return type(app_id) == "string" and _disabled_apps[app_id:lower()] == true
end

--- Whether anything typed in this application must stay out of the metrics.
--- @param app_id string|nil Application identifier.
--- @return boolean
function M.is_unrecorded_app(app_id)
	return M.is_password_app(app_id) or M.is_app_excluded(app_id)
end

--- Applies the live application/window privacy filters to a joined context.
--- Reads only in-memory policy; native metadata must already belong to its field.
--- @param app_id string Exact current application's identifier.
--- @param title string Exact current native frame title.
--- @return boolean protected
function M.is_context_protected(app_id, title)
	-- A password manager is a secure field as a whole, as on macOS and Windows,
	-- whatever the metrics filters say: the verdict also gates hotstrings, AI
	-- requests and clipboard borrowers through the focus guard (ADD-1).
	if require("apps.engine.secure_apps").is_secure_app("linux", app_id) then return true end
	return M.is_password_app(app_id) or (_private_filter_enabled and PrivateWindow.matches(title))
end

local hold_password_app = M.is_unrecorded_app
settle_capture_policy = function()
	if not may_record() then _capture_boundary = _capture_boundary + 1 end
	if not may_record() or hold_password_app(_hold_focus_app) then
		Roi.owner.discard(Roi.state)
		-- A pointer press's own withdrawal keeps the travel of its gesture,
		-- which is counted where it began (record_pointer).
		if not _verdict.withdrawing then
			_pointer.discard_frames()
			_pointer.forget_position()
		end
		retire_focus_prefix()
		_hold_token = {}
		-- Privacy can close while the same window stays focused. Retire its
		-- open intervals now: waiting for a focus callback lets the periodic
		-- flush credit forbidden time, and reopening backfills the old title.
		_focused_app_id, _focused_app_started_at = nil, nil
		_current_title, _title_since, _title_entered_at, _current_title_app = nil, nil, nil, nil
		observe_calendar()
		return false
	end
	observe_calendar()
	return true
end

--- Publishes focus to the hold producer before reentrant UI callbacks.
--- @param app_id string|nil Current foreground application, retained only in memory.
function M.observe_hold_focus(app_id)
	_hold_focus_app = type(app_id) == "string" and app_id ~= "" and app_id or nil
	settle_capture_policy()
end

--- Returns the current admission identity for physical hold measurements.
--- @return table|nil token Opaque authority, never a duration or input payload.
function M.hold_accounting_token()
	if not settle_capture_policy() then return nil end
	return _hold_token
end

--- Retires in-flight measurements when the daemon owner excludes input.
function M.cancel_hold_intervals()
	_hold_token = {}
end

--- Records how long one key was held.
---
--- The threshold between a tap and a hold is the shared tap-hold activation
--- time, so this driver's idea of the difference is the same one the tap-hold
--- engine acts on. A second number here would let the dashboard call something a tap that
--- the keyboard treated as a hold.
--- @param app_id string|nil
--- @param scancode number evdev code.
--- @param held_ms number
function M.record_hold(app_id, scancode, held_ms)
	if not may_record() then return end
	if type(app_id) ~= "string" or app_id == "" then return end
	local code = tonumber(scancode)
	local duration = tonumber(held_ms)
	if not code or not duration or code <= 0 or duration < 0 then return end

	local live, dated = app_pair(app_id, nil)
	for _, app in ipairs({ live, dated }) do
		local row = app.kc_hold[code]
		if not row then
			row = { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 }
			app.kc_hold[code] = row
		end
		row.sum_ms = row.sum_ms + duration
		row.count = row.count + 1
		if duration > row.max_ms then row.max_ms = duration end
		local threshold = tap_hold_threshold_ms()
		if threshold then
			if duration >= threshold then
				row.hold_count = row.hold_count + 1
			else
				row.tap_count = row.tap_count + 1
			end
		end
	end
end

--- Records that the focused window's title changed.
---
--- Gated by exactly the filters a keystroke is: a private window, a secure
--- field, a disabled application or metrics being off all mean this title is
--- not recorded. A title is often MORE revealing than the keystrokes — a browser
--- tab names the page — so a weaker gate here would leak past every filter the
--- user set on the text itself.
--- @param app_id string|nil
--- @param title string|nil
--- @param timestamp_ms number|nil
function M.set_window_title(app_id, title, timestamp_ms)
	local clock = observe_calendar()
	local now = type(timestamp_ms) == "number" and timestamp_ms or math.floor(Monotonic.now_ms())

	if not may_record() or type(app_id) ~= "string" or app_id == "" then
		_current_title, _title_since, _current_title_app = nil, nil, nil
		return
	end

	-- The title change itself, attributed to the application that owned the
	-- outgoing title (Windows' rule), with the time that title was in front.
	-- Neither title is recorded for an application kept out of the metrics.
	local owner_app = _current_title_app or app_id
	if _current_title and type(_title_entered_at) == "number" and type(title) == "string" and title ~= ""
		and title ~= _current_title and not M.is_unrecorded_app(owner_app) and not M.is_unrecorded_app(app_id) then
		_pending_window_switch_events[#_pending_window_switch_events + 1] = {
			ts = clock.ts, date = clock.date,
			app = dashboard_app_name(owner_app), prev_title = _current_title, next_title = title,
			duration_ms = math.max(0, now - _title_entered_at),
		}
	end

	-- Close the previous title's interval under the application that owned
	-- it, never the incoming one: the time already spent under it was earned
	-- while recording was allowed, and the incoming application's titles
	-- table has no such row, so closing there credits nothing. It used to
	-- run before the gate above, crediting forbidden time on flush.
	if _current_title and type(_title_since) == "number" then
		local owner = _app_stats[_current_title_app or app_id]
		if owner then
			local row = owner.titles[_current_title]
			if row then
				local elapsed = math.max(0, now - _title_since)
				row.ms = row.ms + elapsed
				local dated = dated_title(clock.date, _current_title_app or app_id, _current_title, now)
				dated.ms = dated.ms + elapsed
			end
		end
	end

	if type(title) ~= "string" or title == "" then
		_current_title, _title_since, _current_title_app = nil, nil, nil
		return
	end

	local app = ensure_app_stats(app_id, now)
	app.titles[title] = app.titles[title] or new_title_row()
	dated_title(clock.date, app_id, title, now)
	if title ~= _current_title then _title_entered_at = now end
	_current_title = title
	_title_since = now
	_current_title_app = app_id
end

--- Reports whether a window title marks a private/incognito browser session.
--- @param title string|nil Focused window title.
--- @return boolean
function M.is_private_window(title)
	return PrivateWindow.matches(title)
end

--- Enables password suppression for the current focused app.
--- Call this when the window_info adapter detects a secure field.
function M.suppress()
	if not _suppressed then
		_suppressed = true
		settle_capture_policy()
		Logger.debug(LOG, "Keystroke logging suppressed (password field detected).")
	end
end

--- Disables password suppression.
function M.unsuppress()
	if _suppressed then
		_suppressed = false
		Logger.debug(LOG, "Keystroke logging resumed.")
	end
end

--- Returns whether logging is currently suppressed.
--- @return boolean
function M.is_suppressed()
	return _suppressed
end

--- Pauses metrics collection at the user's request. Idempotent. The pause is
--- independent of the password flag: leaving a secure field does not end it.
function M.suspend_collection()
	if not _pause.user then
		_pause.user = true
		_live = new_live_tracker()
		settle_capture_policy()
		Logger.info(LOG, "Metrics collection suspended by the user.")
	end
end

--- Ends the user's pause. Nothing typed meanwhile is recovered.
function M.resume_collection()
	if _pause.user then
		_pause.user = false
		Logger.info(LOG, "Metrics collection resumed by the user.")
	end
end

--- Follows the driver's pause: nothing is recorded while it lasts, and the
--- intervals open at the pause are retired, never credited later.
--- @param paused boolean The driver's settled pause state.
function M.set_script_paused(paused)
	if type(paused) ~= "boolean" then
		error("keystats.set_script_paused() needs a boolean pause state", 2)
	end
	if _pause.script == paused then return end
	_pause.script = paused
	if paused then _live = new_live_tracker() end
	settle_capture_policy()
	Logger.info(LOG, "Metrics collection %s with the driver.", paused and "paused" or "resumed")
end

--- Returns whether the user paused metrics collection.
--- @return boolean
function M.is_collection_suspended()
	return _pause.user
end

--- Turns keystroke collection on or off. The Linux driver had no off switch at
--- all; the other two drivers have had one since they shipped.
--- @param enabled boolean
function M.set_enabled(enabled)
	if not Preferences.admit() then return false end
	local wanted = (enabled == true)
	if not store_bool(KEY.METRICS_ENABLED, wanted) then
		Logger.error(LOG, "Metrics collection state was not persisted — it was not changed.")
		return false
	end
	_enabled = wanted
	if not wanted then _live = new_live_tracker() end
	settle_capture_policy()
	Logger.debug(LOG, "Metrics collection: %s.", tostring(_enabled))
	return true
end

--- Returns whether keystroke collection is enabled.
--- @return boolean
function M.is_enabled()
	return _enabled
end

--- Records whether the focused window is a private/incognito browser session.
--- @param is_private boolean
function M.set_private_window(is_private)
	_verdict.private_window = (is_private == true)
	_verdict.epoch = _verdict.epoch + 1
	settle_capture_policy()
	Logger.debug(LOG, "Private browsing window: %s.", tostring(_verdict.private_window))
end

--- Records the AT-SPI adapter's secure-field verdict for the focused window.
--- Consulted IN ADDITION to the app-name list, never instead of it.
--- @param is_secure boolean
--- @param read boolean|nil true for a verdict read from the field, a password
--- role included; false for a withdrawal that carries no news of the field
--- (focus_guard INVARIANTS 5); nil for any other withdrawal. A read, and a
--- withdrawal made outside a pointer press's own, end the context a touch
--- began in (record_pointer).
function M.set_secure_field(is_secure, read)
	local was = _verdict.secure_field
	_verdict.secure_field = (is_secure == true)
	if read == true or (read == nil and not _verdict.withdrawing) then _verdict.epoch = _verdict.epoch + 1 end
	settle_capture_policy()
	-- Logged on a change, one sentence per state: the logger folds repeats of
	-- one format, so a single « %s » line hid every admission behind the
	-- withdrawals around it (run_pointer_metrics_live.lua waits on these).
	if _verdict.secure_field == was then return end
	if _verdict.secure_field then
		Logger.debug(LOG, "Focused field unknown or secure: metrics paused.")
	else
		Logger.debug(LOG, "Focused field admitted: metrics recorded.")
	end
end

--- Admits one privacy-filter change, or says why it was refused. A metrics
--- scope that still owes a rollback holds the preferences; the click then
--- changes nothing, and it must not do so silently.
--- @param label string Filter name for the log.
--- @return boolean
local function admit_filter_change(label)
	if Preferences.admit() then return true end
	Logger.error(LOG, "%s filter change refused: a metrics configuration transaction still owns the preferences. Nothing was changed.", label)
	return false
end

--- Toggles the private-browsing filter.
--- @param enabled boolean
function M.set_private_filter_enabled(enabled)
	if not admit_filter_change("Private-browsing") then return false end
	local wanted = (enabled == true)
	if not store_bool(KEY.METRICS_PRIVATE_FILTER_ENABLED, wanted) then
		Logger.error(LOG, "Private-browsing filter state was not persisted — it was not changed.")
		return false
	end
	_private_filter_enabled = wanted
	_verdict.epoch = _verdict.epoch + 1
	settle_capture_policy()
	Logger.debug(LOG, "Private-browsing filter: %s.", tostring(_private_filter_enabled))
	return true
end

--- The application last reported in the foreground, for the exclusion menu.
--- @return string|nil app_id
function M.last_app()
	return _hold_focus_app
end

--- Returns the configured exclusion list, in its stored order.
--- @return table apps A detached list.
function M.get_disabled_apps()
	local copy = {}
	for index, app in ipairs(_disabled_list) do copy[index] = app end
	return copy
end

--- Replaces the list of applications excluded from recording.
--- @param apps table Application identifiers.
--- @return boolean persisted
function M.set_disabled_apps(apps)
	if not admit_filter_change("Excluded-applications") then return false end
	if type(apps) ~= "table" then return false end
	for _, app in ipairs(apps) do
		if type(app) ~= "string" or app == "" then return false end
	end
	if not Preferences.set(KEY.METRICS_DISABLED_APPS, apps) then
		Logger.error(LOG, "The excluded applications were not persisted — the list was not changed.")
		return false
	end
	_disabled_list = {}
	for index, app in ipairs(apps) do _disabled_list[index] = app end
	_disabled_apps = exclusion_set(_disabled_list)
	settle_capture_policy()
	Logger.debug(LOG, "Excluded applications: %d.", #apps)
	return true
end

--- Toggles the secure-field / password-manager filter.
--- @param enabled boolean
function M.set_secure_filter_enabled(enabled)
	if not admit_filter_change("Secure-field") then return false end
	local wanted = (enabled == true)
	if not store_bool(KEY.METRICS_SECURE_FILTER_ENABLED, wanted) then
		Logger.error(LOG, "Secure-field filter state was not persisted — it was not changed.")
		return false
	end
	_secure_filter_enabled = wanted
	_verdict.epoch = _verdict.epoch + 1
	settle_capture_policy()
	Logger.debug(LOG, "Secure-field filter: %s.", tostring(_secure_filter_enabled))
	return true
end

--- Toggles the OS authentication-prompt filter.
--- @param enabled boolean
function M.set_system_auth_filter_enabled(enabled)
	if not admit_filter_change("System-auth") then return false end
	local wanted = (enabled == true)
	if not store_bool(KEY.METRICS_SYSTEM_AUTH_FILTER_ENABLED, wanted) then
		Logger.error(LOG, "System-auth filter state was not persisted — it was not changed.")
		return false
	end
	_system_auth_filter_enabled = wanted
	settle_capture_policy()
	Logger.debug(LOG, "System-auth filter: %s.", tostring(_system_auth_filter_enabled))
	return true
end

--- Toggles at-rest encryption of the typed-text columns.
--- Refuses to report success when no key can be derived on this machine: a
--- setting that claims to encrypt and does not is the defect this replaced.
--- @param enabled boolean
--- @return boolean The posture actually in force after the call.
function M.set_encrypt_enabled(enabled)
	local want = (enabled == true)
	if want then Roi.activation_blocked = true; Roi.close_text() end
	if M.has_flush_debt() or _flush_stopping then return false end
	if not Preferences.admit() then return false end
	if want and not TextCipher.is_available() then
		Logger.error(LOG, "At-rest encryption requested but no key can be derived — keeping the current posture.")
		Roi.sync(true)
		return false
	end
	if not store_bool(KEY.METRICS_ENCRYPT, want) then
		Logger.error(LOG, "At-rest encryption state was not persisted — it was not changed.")
		Roi.sync(true)
		return false
	end
	local changed = (want ~= _encrypt_enabled)
	_encrypt_enabled = want
	-- The cipher is flipped BEFORE the migration starts: encrypt() returns the
	-- plaintext untouched while the toggle is off, so an encrypting pass launched
	-- first would convert nothing and report success.
	TextCipher.set_enabled(want)
	Roi.sync(true)
	-- Persisted like its siblings. This one matters most of the three: a user who
	-- turned encryption ON and found it off after a reboot would have a database
	-- half encrypted and half not, with nothing saying when the posture changed.
	Logger.debug(LOG, "At-rest encryption: %s.", tostring(_encrypt_enabled))
	if changed then M.migrate_stored_text() end
	return _encrypt_enabled
end

--- Starts (or resumes) the conversion of rows written before the current
--- posture. Idempotent: a pass over an already-converted table skips every row.
--- @return boolean True when a pass is in flight.
function M.migrate_stored_text()
	if M.has_flush_debt() or _flush_stopping or not sqlite_available() then return false end
	if not Preferences.admit() then return false end
	TextMigration.cancel()
	return TextMigration.start(
		_encrypt_enabled and MigrationPlan.MODE_ENCRYPT or MigrationPlan.MODE_DECRYPT,
		_device_id)
end

--- Advances the at-rest migration by one bounded batch.
--- Driven from the daemon's periodic tick rather than from flush(): the work is
--- one openssl spawn per value, and the flush path runs on the keystroke side of
--- the daemon where that cost would be felt as input lag.
function M.pump_migration()
	if M.has_flush_debt() or not sqlite_available() then return end
	TextMigration.pump()
end

--- Exports the next bounded slice of committed rows to this device's ledger.
--- Driven from the daemon's periodic tick, between flushes: the export reads
--- only committed rows and must not race the flush owner's transaction. A
--- finished at-rest migration rewrote stored text, so it regenerates the file.
--- The ledger lives in <config>/metrics and the tick shares the daemon's one
--- thread with the keyboard, so nothing runs while keys arrive: on a network
--- share each file call held the next key for a round trip. The store stays
--- the authority, so a later export loses nothing and the cursor keeps the order.
function M.pump_ledger()
	if not _ledger.exporter or M.has_flush_debt() or _flush_stopping or not sqlite_available() then return end
	local migrating = TextMigration.is_running()
	if migrating then _ledger.saw_migration = true; return end
	-- After the migration check, so a migration that ends while keys arrive
	-- still requests its rebuild at the first quiet tick.
	if not InputActivity.config_folder_quiet() then return end
	if _ledger.saw_migration then
		_ledger.saw_migration = false
		_ledger.exporter:request_rebuild()
		_ledger.pending = true
	end
	if not _ledger.pending then
		M.pump_import()
		return
	end
	local status, reason = _ledger.exporter:step()
	if status == "idle" then _ledger.pending = false end
	if status == "failed" and reason ~= _ledger.refusal then
		_ledger.refusal = reason
		Logger.error(LOG, "Metrics ledger export failed: %s.", tostring(reason))
	elseif status ~= "failed" and _ledger.refusal ~= nil then
		_ledger.refusal = nil
	end
end

--- Imports the next bounded slice of the other devices' ledgers. Runs only
--- from pump_ledger, so only while the keyboard is quiet and once this
--- device's own export is idle; while every device is caught up it rescans
--- every ledger_import_interval_ms (a scan lists and stats <config>/metrics).
function M.pump_import()
	if not _ledger.importer or M.has_flush_debt() or _flush_stopping or not sqlite_available() then return end
	if TextMigration.is_running() then return end
	local now = Monotonic.now_ms()
	if now < _ledger.import_after then return end
	local status = _ledger.importer:step()
	_ledger.import_after = status == "more" and 0 or now + Timings.ms("keystats", "ledger_import_interval_ms")
end

--- The ledger's state, for diagnostics.
--- @return table { available, path?, device_id, refusal? }
function M.ledger_status()
	if not _ledger.exporter then return { available = false, device_id = _device_id, refusal = _ledger.refusal } end
	local status = _ledger.exporter:status()
	status.available = true
	status.refusal = _ledger.refusal
	return status
end

--- Snapshot of the at-rest migration, for the menu and for diagnostics.
--- @return table
function M.get_migration_progress()
	return TextMigration.get_progress()
end

--- Stops the at-rest migration. Converted rows stay converted and the stored
--- cursor lets a later run pick up from there, so this is a pause, not a revert.
function M.cancel_migration()
	TextMigration.cancel()
end

--- Returns whether at-rest encryption is active.
--- @return boolean
function M.is_encrypt_enabled()
	return _encrypt_enabled
end

--- Captures configuration without transient focus state or historical data.
--- @return table|nil Detached posture; nil during conversion, owned flush or shutdown.
function M.configuration_snapshot()
	if M.has_flush_debt() or _flush_stopping then return nil end
	if TextMigration.is_running() then
		Logger.error(LOG, "Collector configuration is owned by an active historical conversion.")
		return nil
	end
	return {
		enabled = _enabled,
		private_filter_enabled = _private_filter_enabled,
		secure_filter_enabled = _secure_filter_enabled,
		system_auth_filter_enabled = _system_auth_filter_enabled,
		encrypt = _encrypt_enabled,
		cipher_enabled = TextCipher.is_enabled(),
		disabled_apps = M.get_disabled_apps(),
	}
end

--- Applies future capture policy without persistence or historical conversion.
--- The scope owner retains the inverse if a cipher call mutates before refusal.
--- @param candidate table Configuration snapshot to apply or restore.
--- @return boolean acknowledged
function M.apply_configuration(candidate)
	if type(candidate) == "table" and (candidate.encrypt == true or candidate.cipher_enabled == true) then
		Roi.activation_blocked = true
		Roi.close_text()
	end
	if M.has_flush_debt() or _flush_stopping then return false end
	if type(candidate) ~= "table" or TextMigration.is_running() then return false end
	for _, key in ipairs({ LEAF.ENABLED, LEAF.PRIVATE_FILTER_ENABLED, LEAF.SECURE_FILTER_ENABLED,
		LEAF.SYSTEM_AUTH_FILTER_ENABLED, LEAF.ENCRYPT, "cipher_enabled" }) do
		if type(candidate[key]) ~= "boolean" then return false end
	end
	if type(candidate.disabled_apps) ~= "table" then return false end
	for _, app in ipairs(candidate.disabled_apps) do
		if type(app) ~= "string" then return false end
	end
	if TextCipher.is_enabled() ~= candidate.cipher_enabled then
		if candidate.cipher_enabled and not TextCipher.is_available() then
			Logger.error(LOG, "Collector configuration requires an unavailable cipher.")
			return false
		end
		local called, acknowledged = pcall(TextCipher.set_enabled, candidate.cipher_enabled)
		if not called or acknowledged ~= true or TextCipher.is_enabled() ~= candidate.cipher_enabled then
			Logger.error(LOG, "Collector configuration cipher transition was not acknowledged.")
			return false
		end
	end
	_enabled = candidate.enabled
	_private_filter_enabled = candidate.private_filter_enabled
	_secure_filter_enabled = candidate.secure_filter_enabled
	_system_auth_filter_enabled = candidate.system_auth_filter_enabled
	_encrypt_enabled = candidate.encrypt
	Roi.sync(true)
	_disabled_list = {}
	for index, app in ipairs(candidate.disabled_apps) do _disabled_list[index] = app end
	_disabled_apps = exclusion_set(_disabled_list)
	settle_capture_policy()
	Logger.debug(LOG, "Collector configuration applied without historical conversion.")
	return true
end

--- Snapshot of the active privacy posture, for the menu and for diagnostics.
--- @return table
function M.get_privacy_state()
	return {
		enabled                    = _enabled,
		storage_blocked            = _storage_blocked,
		private_filter_enabled     = _private_filter_enabled,
		secure_filter_enabled      = _secure_filter_enabled,
		system_auth_filter_enabled = _system_auth_filter_enabled,
		encrypt                    = _encrypt_enabled,
		private_window             = _verdict.private_window,
		secure_field               = _verdict.secure_field,
		suppressed                 = _suppressed,
		suspended                  = _pause.user,
	}
end


-- =========================================
-- =========================================
-- ======= 6/ JSON Export ==================
-- =========================================
-- =========================================

--- Exports the current session as a JSON-serializable table.
--- All timestamps in milliseconds for unit consistency.
--- @return table
function M.export_session()
	local stats = { keystrokes = 0, words = 0, start_time = 0, duration_ms = 0 }
	local wpm = 0.0
	if Metrics then
		stats = Metrics.get_session_stats()
		wpm   = Metrics.get_wpm(Monotonic.now_ms())
	end
	local apps  = M.get_app_stats()

	return {
		session_started_ms = _session_started_at,
		exported_at_ms     = os.time() * 1000,
		keystrokes         = stats.keystrokes,
		words              = stats.words,
		duration_ms        = stats.duration_ms,
		wpm                = wpm,
		apps               = apps,
		suppressed         = _suppressed,
		suspended          = _pause.user,
	}
end

--- Serialises the session only when the result is valid UTF-8 JSON.
--- @return string|nil json JSON text, or nil when native bytes are not UTF-8.
--- @return string|nil reason Refusal reason when no JSON could be published.
function M.export_json()
	local data = M.export_session()
	-- Application ids and evdev codes are maps even when empty or when their
	-- numeric keys happen to form an array prefix.
	local objects = { [data.apps] = true }
	for _, app in pairs(data.apps) do objects[app.physical_scancodes] = true end
	local json = _to_json(data, objects)
	if not StrictUtf8.len(json) then return nil, "session contains invalid UTF-8" end
	return json
end

--- Copies only caller-owned RAM data; no I/O or persistence is implied.
local copy_flush_value = TableUtil.deep_copy

-- The numeric cursor fields an open-walk record keeps, in their fixed order.
-- No typed text: the open word and sequence are not persisted.
-- One table, not two locals: this chunk is at LuaJIT's 200-local limit.
local OPEN_WALK_FIELDS = {
	session = { "char_count", "total_ms" },
	burst = { "char_count", "sum_delays", "sum_delays_sq", "max_delay" },
}

--- Encodes the sessions and bursts the walk contexts hold open, canonically, so
--- an unchanged state encodes to the same text and causes no write.
--- @param contexts table Walk contexts by application id.
--- @return string encoded JSON array without raw NUL or newline.
local function encode_open_walk(contexts)
	local Json = require("core.text.engine.json")
	local function cursor(value, fields)
		if type(value) ~= "table" then return "null" end
		local parts = {}
		for index, field in ipairs(fields) do parts[index] = Json.encode(value[field] or 0) end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	local records = {}
	for _, ctx in pairs(contexts) do
		-- The shared walk context names its cursors current_session and
		-- current_burst; the persisted record keeps its own field names.
		local session, burst = ctx.current_session, ctx.current_burst
		if type(ctx.date) == "string" and type(ctx.app) == "string" and (session or burst) then
			records[#records + 1] = { date = ctx.date, app = ctx.app, text = "{\"date\":" .. Json.encode(ctx.date)
				.. ",\"app\":" .. Json.encode(ctx.app) .. ",\"session\":" .. cursor(session, OPEN_WALK_FIELDS.session)
				.. ",\"burst\":" .. cursor(burst, OPEN_WALK_FIELDS.burst) .. "}" }
		end
	end
	table.sort(records, function(a, b) return a.date < b.date or (a.date == b.date and a.app < b.app) end)
	local texts = {}
	for index, record in ipairs(records) do texts[index] = record.text end
	return "[" .. table.concat(texts, ",") .. "]"
end

--- Decodes an open-walk record into settle-ready contexts.
--- @param encoded string Record text read from the database.
--- @return table|nil contexts { date, app, current_session?, current_burst? } list; nil when malformed.
decode_open_walk = function(encoded)
	local Json = require("core.text.engine.json")
	local ok, records = pcall(Json.decode, encoded)
	if not ok or type(records) ~= "table" or (next(records) ~= nil and #records == 0) then return nil end
	local function cursor(value, fields)
		-- The decoder reads JSON null as an empty table.
		if value == nil or (type(value) == "table" and next(value) == nil) then return true, nil end
		if type(value) ~= "table" or #value ~= #fields then return false end
		local result = {}
		for index, field in ipairs(fields) do
			if type(value[index]) ~= "number" or value[index] ~= value[index] or value[index] < 0 then return false end
			result[field] = value[index]
		end
		return true, result
	end
	local contexts = {}
	for index, record in ipairs(records) do
		if type(record) ~= "table" or type(record.date) ~= "string"
			or not record.date:match("^%d%d%d%d%-%d%d%-%d%d$") or type(record.app) ~= "string" then return nil end
		local session_ok, session = cursor(record.session, OPEN_WALK_FIELDS.session)
		local burst_ok, burst = cursor(record.burst, OPEN_WALK_FIELDS.burst)
		if not session_ok or not burst_ok then return nil end
		contexts[index] = { date = record.date, app = record.app, current_session = session, current_burst = burst }
	end
	return contexts
end

--- Composes one immutable snapshot without advancing public watermarks.
local function capture_flush(close_session)
	Roi.sync(true)
	local clock = observe_calendar()
	local date = clock.date
	local calendar_snapshot = snapshot_calendar(clock)
	local payload = { raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {}, llm = {}, windows = {},
		sessions = {}, system = {}, media = {}, network = {}, clipboard = {}, window_topo = {}, av = {}, roi = {} }, upserts = {} }
	local add = setmetatable({}, { __index = function(_, kind)
		return function(_, ...)
			payload.upserts[#payload.upserts + 1] = { kind = kind, args = copy_flush_value({ ... }) }
		end
	end })
	local buffers = {
		typing = _pending_typing_events, hotstrings = _pending_hotstring_events,
		shortcuts = _pending_shortcut_events, switches = _pending_app_switch_events,
		llm = _pending_llm_events, windows = _pending_window_switch_events, sessions = _pending_session_events,
		network = _raw_pending.network, clipboard = _clipboard.pending, roi = Roi.pending,
		window_topo = _raw_pending.window_topo, av = _raw_pending.av,
		system = _pending_system_events, media = _pending_media_events,
	}
	local _pending_typing_events, _pending_hotstring_events = buffers.typing, buffers.hotstrings
	local _pending_shortcut_events, _pending_app_switch_events = buffers.shortcuts, buffers.switches
	local _pending_llm_events = buffers.llm
	local _pending_clipboard_events = buffers.clipboard
	local _pending_window_switch_events = buffers.windows
	local _pending_session_events = buffers.sessions
	local _pending_system_events = buffers.system
	local _pending_media_events = buffers.media
	local _flushed_app_totals = copy_flush_value(_flushed_app_totals)
	local _flushed_app_titles = copy_flush_value(_flushed_app_titles)
	local _flushed_app_holds = copy_flush_value(_flushed_app_holds)
	local _flushed_app_ngrams = copy_flush_value(_flushed_app_ngrams)
	local _flushed_app_scancodes = copy_flush_value(_flushed_app_scancodes)
	local _flushed_app_sources = copy_flush_value(_flushed_app_sources)
	local walker_contexts = copy_flush_value(_walker_contexts)
	-- 1. Compose buffered physical key events and their matching aggregates. This is
	-- the canonical, replayable source shared with the macOS/AHK drivers.
	local typing_batch = {}
	local pointer_fractions = _pointer.snapshot_fractions()
	-- The nine n-gram families, walked from the SAME buffered stream the raw
	-- events are built from. Built here rather than accumulated per keystroke
	-- because a sequence is only knowable in context — a bigram needs the
	-- character before it, and a long pause has to be able to un-make one.
	local ngram_batch = nil
	-- Producer captures retain elapsed stamps and matching wall instants. The
	-- histogram therefore keeps the input hour even when flush is delayed or
	-- the native wall offset changes while the stream remains buffered.
	for app_id, stream in pairs(_pending_typing_events) do
		for _, pending in ipairs(stream.runs) do
			local date = pending.date
			-- Pointer activity alone is a row too, with no text, as macOS flushes it.
			local mouse = pending.mouse
			if #pending.events > 0 or mouse then
				local distance = 0
				if mouse then
					pointer_fractions[date] = pointer_fractions[date] or {}
					local exact = mouse.distance + (pointer_fractions[date][app_id] or 0)
					distance = math.floor(exact)
					pointer_fractions[date][app_id] = exact - distance
				end
				local total_time_ms = 0
				for _, event in ipairs(pending.events) do total_time_ms = total_time_ms + (event[2] or 0) end
				typing_batch[#typing_batch + 1] = {
					ts = pending.ts, date = date, app = dashboard_app_name(app_id),
					layout = pending.layout,
					text = table.concat(pending.text),
					wpm = SharedMetrics.compute_wpm_from_events(#pending.events, total_time_ms),
					events_json = _to_json(pending.events),
					mouse_clicks = mouse and mouse.clicks or 0,
					mouse_scrolls = mouse and mouse.scrolls or 0,
					mouse_distance_px = distance,
				}
			end
			if #pending.events > 0 then
				walker_contexts[app_id] = walker_contexts[app_id] or {}
				if pending.after_exclusion then
					local ok_settle, settled = pcall(AggregateWalker.settle, walker_contexts[app_id], nil, ngram_batch, true)
					if not ok_settle then
						return nil, "Typing aggregate settlement failed; pending source remains unacknowledged"
					end
					ngram_batch = settled
				end
				local ok_walk, walked = pcall(AggregateWalker.walk,
					pending.events, date, dashboard_app_name(app_id), ngram_batch,
					{ times = pending.times, wall_times = pending.wall_times,
						layout = pending.layout, physical_layout = pending.layout }, walker_contexts[app_id])
				if ok_walk then
					ngram_batch = walked
				else
					-- Loudly, and without taking the raw events down with it: the
					-- replayable stream is the source of truth and the aggregates are
					-- derived from it, so losing the derivation must never lose the source.
					return nil, "Typing aggregate derivation failed; pending source remains unacknowledged"
				end
			end
		end	end
	-- What each context still holds is credited once its own gap has passed,
	-- and all of it on a new day or at shutdown, so a session ends where the
	-- user stopped rather than where a flush happened to land.
	local now_ms = math.floor(Monotonic.now_ms())
	for _, context in pairs(walker_contexts) do
		local ok_settle, settled = pcall(AggregateWalker.settle, context, now_ms, ngram_batch,
			_flush_stopping or close_session == true or (context.date ~= nil and context.date ~= date))
		if not ok_settle then
			return nil, "Typing aggregate settlement failed; pending source remains unacknowledged"
		end
		ngram_batch = settled
	end
	-- The sessions and bursts a crashed process left open ended with it: each is
	-- credited once, to its own day, and this flush's COMMIT clears the record.
	local recovered = _recovered_walks
	for _, context in ipairs(recovered or {}) do
		local ok_recover, credited = pcall(AggregateWalker.settle, copy_flush_value(context), nil, ngram_batch, true)
		if not ok_recover then
			return nil, "Recovered open session settlement failed; its record remains retained"
		end
		ngram_batch = credited
	end
	-- What stays open after this flush is recorded in the same transaction, so a
	-- crash before the next one no longer loses the session in progress.
	local open_walk = encode_open_walk(walker_contexts)
	if open_walk ~= _persisted_open_walk then add.open_walk(_device_id, open_walk) end
	payload.raw.typing = typing_batch
	if ngram_batch then
		for _, group in ipairs(AggregateWalker.batches_for_writer(ngram_batch)) do
			add.ngrams(_device_id, group.date, group.app, group.ngrams, group.table_name)
		end
		local methods = {
			chars_class = "chars_class", errors = "errors", hourly = "hourly", hourly_min5 = "hourly_min5",
			app_buckets = "app_bucket", bursts = "burst", sessions = "session", ergo = "ergo", layouts = "layout",
		}
		for family, rows in pairs(AggregateWalker.daily_rows(ngram_batch)) do
			for _, row in ipairs(rows) do add[assert(methods[family])](_device_id, row) end
		end
	end
	if #_pending_hotstring_events > 0 then
		payload.raw.hotstrings = _pending_hotstring_events
		_pending_hotstring_events = {}
	end
	if #_pending_shortcut_events > 0 then
		payload.raw.shortcuts = _pending_shortcut_events
		_pending_shortcut_events = {}
	end
	payload.raw.roi = buffers.roi
	payload.raw.network = buffers.network
	if #_pending_clipboard_events > 0 then
		payload.raw.clipboard = _pending_clipboard_events
		_pending_clipboard_events = {}
	end
	payload.raw.window_topo, payload.raw.av = buffers.window_topo, buffers.av
	if #_pending_llm_events > 0 then
		payload.raw.llm = _pending_llm_events
		_pending_llm_events = {}
	end
	if #_pending_window_switch_events > 0 then
		payload.raw.windows = _pending_window_switch_events
		_pending_window_switch_events = {}
	end
	if #_pending_session_events > 0 then
		payload.raw.sessions = _pending_session_events
		_pending_session_events = {}
	end
	if #_pending_system_events > 0 then
		payload.raw.system = _pending_system_events
		_pending_system_events = {}
	end
	-- Media waits for a database whose media store was admitted; until then it
	-- stays pending, and the wait is said once.
	buffers.media = {}
	if #_pending_media_events > 0 then
		if SqliteWriter.media_available() == true then
			payload.raw.media = _pending_media_events
			payload.media_threshold_ms = MEDIA_TAP_THRESHOLD_MS
			buffers.media = _pending_media_events
		elseif not _media_unavailable_warned then
			_media_unavailable_warned = true
			Logger.warn(LOG, "The media key store is not open; %d media key event(s) wait in memory.",
				#_pending_media_events)
		end
	end
	-- The machine's own state, which the dashboard puts beside the typing to
	-- explain a quiet afternoon. Sampled on the daemon's tick, written here.
	local system_snapshot
	if SystemMetrics then
		system_snapshot = SystemMetrics.snapshot()
		for _, day in pairs(system_snapshot.values) do add.system_day(_device_id, day) end
	end

	if #_pending_app_switch_events > 0 then
		-- Count the transitions from this exact immutable raw snapshot. Its
		-- source remains retained until the whole transaction is acknowledged.
		local transitions = {}
		for _, event in ipairs(_pending_app_switch_events) do
			-- A midnight interval closure has no destination and is not a switch.
			if type(event.next_app) == "string" and event.next_app ~= "" then
				local key = event.date .. "\1" .. event.prev_app .. "\1" .. event.next_app
				local row = transitions[key]
				if not row then
					row = { date = event.date, app_from = event.prev_app, app_to = event.next_app, count = 0 }
					transitions[key] = row
				end
				row.count = row.count + 1
			end
		end
		payload.raw.switches = _pending_app_switch_events
		_pending_app_switch_events = {}
		for _, row in pairs(transitions) do add.switch_to(_device_id, row) end
	end

	-- 2. Upsert only new per-app daily aggregate values.
	for date, apps in pairs(calendar_snapshot.values) do
		_flushed_app_totals[date] = _flushed_app_totals[date] or {}
		_flushed_app_titles[date] = _flushed_app_titles[date] or {}
		_flushed_app_holds[date] = _flushed_app_holds[date] or {}
		for app_id, app_stats in pairs(apps) do
			-- The dashboard and both other drivers retain the complete desktop
			-- identifier (for example org.mozilla.firefox). Truncating at the first
			-- dot silently merged unrelated applications in the persisted database.
			local app_name = dashboard_app_name(app_id)
			local current = app_stats.totals
			local previous = _flushed_app_totals[date][app_id] or {}
			local delta = {}
			local changed = false
			for field, value in pairs(current) do
				local increment = math.max(0, value - (previous[field] or 0))
				delta[field] = increment
				changed = changed or increment > 0
			end
			if changed then add.app_day(_device_id, date, app_name, delta) end
			_flushed_app_totals[date][app_id] = current

			-- Hold durations, as deltas: the row sums on conflict.
			local flushed_holds = _flushed_app_holds[date][app_id] or {}
			for code, row in pairs(app_stats.kc_hold or {}) do
				local before = flushed_holds[code]
					or { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 }
				local delta_count = math.max(0, row.count - before.count)
				if delta_count > 0 then
					add.kc_hold(_device_id, {
						date = date, app = app_name, keycode = code,
						sum_ms = math.max(0, row.sum_ms - before.sum_ms),
						count = delta_count,
						-- The longest hold is a record, not a delta: sending the running
						-- maximum is right because the column takes a MAX on conflict.
						max_ms = row.max_ms,
						tap_count = math.max(0, row.tap_count - before.tap_count),
						hold_count = math.max(0, row.hold_count - before.hold_count),
					})
				end
				flushed_holds[code] = {
					sum_ms = row.sum_ms, count = row.count, max_ms = row.max_ms,
					tap_count = row.tap_count, hold_count = row.hold_count,
				}
			end
			_flushed_app_holds[date][app_id] = flushed_holds

			-- Window titles, as deltas like everything else on this table: the rows
			-- add on conflict, so writing the cumulative counters again would count
			-- every earlier keystroke once more per flush.
			local flushed_titles = _flushed_app_titles[date][app_id] or {}
			for title, row in pairs(app_stats.titles or {}) do
				local before = flushed_titles[title] or { c = 0, ms = 0 }
				local delta_c = math.max(0, (row.c or 0) - before.c)
				local delta_ms = math.max(0, (row.ms or 0) - before.ms)
				if delta_c > 0 or delta_ms > 0 then
					add.title(_device_id, {
						date = date, app = app_name, title = title,
						c = delta_c, ms = delta_ms,
					})
				end
				flushed_titles[title] = { c = row.c or 0, ms = row.ms or 0 }
			end
			_flushed_app_titles[date][app_id] = flushed_titles
		end
	end
	-- 3. Record which per-app character counts are now persisted, so the
	-- live view adds only what came after. They were also written here, as a
	-- delta, on top of the aggregate walker's rows for the same characters:
	-- both upserts add, so every stored character count was doubled. The
	-- walker's rows, which carry the sources too, are the only write.
	for date, apps in pairs(calendar_snapshot.values) do
		_flushed_app_ngrams[date] = _flushed_app_ngrams[date] or {}
		_flushed_app_sources[date] = _flushed_app_sources[date] or {}
		_flushed_app_scancodes[date] = _flushed_app_scancodes[date] or {}
		for app_id, app_stats in pairs(apps) do
			_flushed_app_ngrams[date][app_id] = {}
			for token, count in pairs(app_stats.ngrams or {}) do _flushed_app_ngrams[date][app_id][token] = count end
			_flushed_app_sources[date][app_id] = {}
			for token, sources in pairs(app_stats.ngram_sources or {}) do
				_flushed_app_sources[date][app_id][token] = {}
				for source, count in pairs(sources) do _flushed_app_sources[date][app_id][token][source] = count end
			end

			local previous_scancodes = _flushed_app_scancodes[date][app_id] or {}
			local scancode_delta = {}
			for scancode, count in pairs(app_stats.physical_scancodes or {}) do
				local increment = math.max(0, count - (previous_scancodes[scancode] or 0))
				if increment > 0 then scancode_delta[scancode] = increment end
			end
			if next(scancode_delta) ~= nil then
				add.scancodes(_device_id, date, dashboard_app_name(app_id), scancode_delta)
			end
			_flushed_app_scancodes[date][app_id] = {}
			for scancode, count in pairs(app_stats.physical_scancodes or {}) do
				_flushed_app_scancodes[date][app_id][scancode] = count
			end
		end
	end

	return {
		payload = payload, buffers = buffers, calendar = calendar_snapshot, system = system_snapshot,
		watermarks = {
			totals = _flushed_app_totals, titles = _flushed_app_titles, holds = _flushed_app_holds,
			ngrams = _flushed_app_ngrams, scancodes = _flushed_app_scancodes, sources = _flushed_app_sources,
			walker = walker_contexts, open_walk = open_walk, recovered = recovered ~= nil,
			pointer_fractions = pointer_fractions,
		},
	}
end

--- Returns a RAM-only description of native ownership and logical flush debt.
--- Known rollback permits coherent last-COMMIT + complete RAM projections;
--- unresolved COMMIT and running writes must defer such merged projections.
--- @return table
function M.get_flush_status()
	local state = _flush_state
	local safe = state == nil or (state.operation ~= nil and state.operation:is_read_safe() == true)
	return {
		phase = state and (state.operation and state.operation:phase() or "uncertain") or "idle",
		pending = not safe, has_debt = state ~= nil, read_safe = safe,
		committed = state == nil and _last_flush_committed == true,
		stopping = _flush_stopping, generation = _flush_generation,
		retryable = state ~= nil and state.operation ~= nil and state.operation:is_retryable() == true,
		error = state and state.operation and state.operation.result and state.operation.result.error or nil,
	}
end

--- Returns whether a merged persisted/live projection must wait for a verdict.
--- @return boolean
function M.is_flush_pending() return M.get_flush_status().pending end

--- Returns whether a captured snapshot is still unacknowledged.
--- @return boolean
function M.has_flush_debt() return _flush_state ~= nil end

--- Subscribes to the next conclusive commit/rollback observation from pump().
--- @param callback function Receives the RAM-only status; may run inline if safe.
--- @return boolean
function M.when_flush_settled(callback)
	if type(callback) ~= "function" or _flush_stopping then return false end
	local status = M.get_flush_status()
	if status.read_safe then pcall(callback, status) else _flush_listeners[#_flush_listeners + 1] = callback end
	return true
end

local function publish_flush_observation()
	if _flush_stopping or not M.get_flush_status().read_safe then return end
	local listeners = _flush_listeners
	_flush_listeners = {}
	local status = M.get_flush_status()
	for _, callback in ipairs(listeners) do pcall(callback, status) end
end

--- Completes one accepted user request with an opaque source-bound receipt.
local function finish_reset_request(request, success)
	if _reset_request ~= request then return end
	_reset_request = nil
	local receipt = {}
	_reset_receipts[receipt] = { origin = request.origin, generation = _flush_generation, success = success }
	local called, err = pcall(request.complete, success, receipt)
	if not called then
		Logger.error(LOG, "Metrics session reset completion callback raised: %s.", ErrorDescription.describe(err))
	end
end

--- Drives only the reset request that owns the current closing transaction.
local function advance_reset_request(allow_dispatch)
	local request = _reset_request
	if not request or _reset_request_running then return end
	if _flush_stopping then finish_reset_request(request, false); return end
	if _flush_state then
		if request.native and request.native ~= _flush_state then
			Logger.error(LOG, "Metrics session reset lost its native transaction owner.")
			finish_reset_request(request, false)
		end
		return
	end
	-- Idle pumping only consumes receipts. Fresh successor capture belongs to
	-- the periodic dispatcher, and a waiting request needs no repeated fork.
	if request.native and allow_dispatch ~= true then
		if request.awaiting_dispatch then return end
		if has_reset_input() or #_session.fork().stop() > 0 then
			request.awaiting_dispatch = true
			return
		end
	end
	request.awaiting_dispatch = nil
	_reset_request_running = true
	local called, complete = pcall(reset_session_step)
	_reset_request_running = false
	if _reset_request ~= request then return end
	if not called then
		Logger.error(LOG, "Metrics session reset request raised: %s.", ErrorDescription.describe(complete))
	end
	if called and complete == true then
		finish_reset_request(request, true)
	elseif _flush_state and _session_reset_flush == _flush_state then
		request.native = _flush_state
	else
		finish_reset_request(request, false)
	end
end

--- Consumes staged native receipts off the input callback, without running luv.
--- @return boolean Whether no captured snapshot remains.
function M.pump_flush()
	if _flush_pumping then return _flush_state == nil end
	local state = _flush_state
	if not state then
		advance_reset_request(); _maintenance.advance(); publish_flush_observation()
		return _flush_state == nil
	end
	if not state.operation then return false end
	_flush_pumping = true
	local called, settled = pcall(state.operation.pump, state.operation)
	if not called then
		Logger.error(LOG, "SQLite flush observation failed; exact ownership remains retained.")
		_flush_pumping = false
		return false
	end
	if settled == true then
		local result = state.operation.result
		if type(result) == "table" and result.committed == true then
			-- The reset owner observes this exact source after native cleanup ACK.
			state.committed = true
			local marks = state.snapshot.watermarks
			_flushed_app_totals, _flushed_app_titles, _flushed_app_holds = marks.totals, marks.titles, marks.holds
			_flushed_app_ngrams, _flushed_app_scancodes, _flushed_app_sources = marks.ngrams, marks.scancodes, marks.sources
			_pointer.commit_fractions(marks.pointer_fractions)
			_walker_contexts = marks.walker
			_persisted_open_walk = marks.open_walk
			if marks.recovered then _recovered_walks = nil end
			_projection_cache = { manifest = {}, today = {} }
			_last_flush_committed, _flush_state = true, nil
			-- Committed rows wait for the ledger's next bounded export.
			_ledger.pending = true
			prune_calendar(state.snapshot.calendar)
			if state.snapshot.system then SystemMetrics.acknowledge(state.snapshot.system) end
			Logger.info(LOG, "Session flush received its SQLite COMMIT and native cleanup acknowledgement.")
		elseif not state.failure_reported then
			state.failure_reported = true
			Logger.error(LOG, "SQLite persistence did not receive a conclusive successful COMMIT; pending source remains retained.")
		end
	end
	_flush_pumping = false
	advance_reset_request()
	_maintenance.advance()
	publish_flush_observation()
	return _flush_state == nil
end

local function restore_flush_buffers(buffers)
	local function prepend(older, newer)
		local values = {}
		for _, value in ipairs(older) do values[#values + 1] = value end
		for _, value in ipairs(newer) do values[#values + 1] = value end
		return values
	end
	for app, older in pairs(buffers.typing) do
		local newer = _pending_typing_events[app]
		if newer then
			local tail, head = older.runs[#older.runs], newer.runs[1]
			if tail and head and tail.date == head.date and tail.layout == head.layout and not head.after_exclusion then
				for _, field in ipairs({ "text", "events", "times", "wall_times" }) do
					tail[field] = prepend(tail[field], head[field])
				end
				if head.mouse then
					local mouse = tail.mouse or { clicks = 0, scrolls = 0, distance = 0 }
					for _, field in ipairs({ "clicks", "scrolls", "distance" }) do mouse[field] = mouse[field] + head.mouse[field] end
					tail.mouse = mouse
				end
				for index = 2, #newer.runs do older.runs[#older.runs + 1] = newer.runs[index] end
			else
				older.runs = prepend(older.runs, newer.runs)
			end
		end
		_pending_typing_events[app] = older
	end
	_pending_hotstring_events = prepend(buffers.hotstrings, _pending_hotstring_events)
	_pending_shortcut_events = prepend(buffers.shortcuts, _pending_shortcut_events)
	_pending_llm_events = prepend(buffers.llm, _pending_llm_events)
	_raw_pending.network = prepend(buffers.network, _raw_pending.network)
	_raw_pending.window_topo = prepend(buffers.window_topo, _raw_pending.window_topo)
	_raw_pending.av = prepend(buffers.av, _raw_pending.av)
	_clipboard.pending = prepend(buffers.clipboard, _clipboard.pending)
	-- A reentrant activation can retire text while this source is detached.
	-- Nil acquisition owns no append: purge before clearing the reservation or
	-- a subsequent known-OFF observation would resurrect the revoked source.
	if not Roi.sync(true) then
		for index = #buffers.roi, 1, -1 do
			if buffers.roi[index].kind ~= "roi_snapshot" then table.remove(buffers.roi, index) end
		end
	end
	Roi.pending = prepend(buffers.roi, Roi.pending)
	_pending_window_switch_events = prepend(buffers.windows, _pending_window_switch_events)
	_pending_session_events = prepend(buffers.sessions, _pending_session_events)
	_pending_system_events = prepend(buffers.system, _pending_system_events)
	_pending_media_events = prepend(buffers.media, _pending_media_events)
	_pending_app_switch_events = prepend(buffers.switches, _pending_app_switch_events)
end

local function warn_flush_unavailable()
	if not _flush_unavailable_warned then
		_flush_unavailable_warned = true
		Logger.warn(LOG, "SQLite flush transport unavailable; pending source stays in memory and was not saved.")
	end
end

local function dispatch_flush(close_session)
	if SqliteWriter.flush_transport_available() ~= true then
		_last_flush_committed = false
		warn_flush_unavailable()
		return false
	end
	local captured, snapshot, reason = pcall(capture_flush, close_session)
	if not captured or not snapshot then
		Logger.error(LOG, "SQLite flush preparation refused; pending source remains retained.")
		return false
	end
	local payload = snapshot.payload
	if #payload.raw.typing == 0 and #payload.raw.hotstrings == 0 and #payload.raw.shortcuts == 0
		and #payload.raw.llm == 0 and #payload.raw.switches == 0 and #payload.raw.windows == 0
		and #payload.raw.sessions == 0 and #payload.raw.system == 0 and #payload.raw.media == 0
		and #payload.raw.network == 0 and #payload.raw.clipboard == 0 and #payload.raw.roi == 0
		and #payload.raw.window_topo == 0 and #payload.raw.av == 0
		and #payload.upserts == 0 then
		_last_flush_committed = true
		prune_calendar(snapshot.calendar)
		return true
	end
	_flush_generation = _flush_generation + 1
	_last_flush_committed = false
	local state = { snapshot = snapshot }
	if close_session == true then _session_reset_flush = state end
	_flush_state = state -- Reserve before any reentrant external allocation.
	_pending_typing_events, _pending_hotstring_events = {}, {}
	_pending_shortcut_events, _pending_app_switch_events = {}, {}
	_pending_llm_events = {}
	_raw_pending.network, _raw_pending.window_topo, _raw_pending.av = {}, {}, {}
	_clipboard.pending = {}
	Roi.pending = {}
	_pending_window_switch_events = {}
	_pending_session_events = {}
	_pending_system_events = {}
	-- Media left out of this flush (no media store yet) stays pending.
	if #payload.raw.media > 0 then _pending_media_events = {} end
	state.constructing = true
	local called, operation = pcall(SqliteWriter.start_flush, _device_id, payload)
	state.constructing = false
	if not called then
		Logger.error(LOG, "SQLite dispatch raised; uncertain ownership and source remain retained.")
		return false
	end
	if not operation then
		-- Refusal acquires nothing, but a port may have synchronously admitted
		-- another input callback. Restore the old prefix without losing arrivals.
		restore_flush_buffers(snapshot.buffers)
		if state == _session_reset_flush then _session_reset_flush = nil end
		_flush_state = nil
		return false
	end
	state.operation = operation
	accept_calendar(snapshot.calendar)
	return M.pump_flush()
end

local function flush_json()
	local date = os.date("%Y-%m-%d")
	-- A summary is useful while SQLite is unavailable, but it contains neither
	-- raw rows nor complete daily aggregates. Its ACK cannot consume SQL source.
	if not _log_dir then
		Logger.warn(LOG, "flush(): no log directory configured.")
		return false
	end

	os.execute(string.format("mkdir -p %s 2>/dev/null", TextUtils.shell_quote(_log_dir)))

	local path = _log_dir .. "/keystrokes_" .. date .. ".json"

	local FileSystem = require("core.fs.adapters.file_system")
	local previous, status, read_err = FileSystem.read_with_status(path)
	if status ~= "ok" and status ~= "absent" then
		Logger.error(LOG, "flush(): cannot read the previous summary at '%s' — %s.", path, tostring(read_err or status))
		return false
	end
	local json, export_err = M.export_json()
	if not json then
		Logger.error(LOG, "flush(): cannot encode session summary — %s.", tostring(export_err))
		return false
	end
	local written, write_err = FileSystem.write_if_unchanged(path, json .. "\n", { status = status, content = previous })
	if written ~= true then
		Logger.error(LOG, "flush(): cannot publish the summary at '%s' — %s.", path, tostring(write_err))
		return false
	end
	Logger.info(LOG, "Session summary saved; SQLite source remains retained: %s.", path)
	return true
end

--- The flush body: retries a retained snapshot, else dispatches a new one.
--- @return boolean
local function flush_dispatch(close_session)
	if _flush_state then
		local operation = _flush_state.operation
		if operation and operation:is_retryable() then
			_flush_generation = _flush_generation + 1
			operation:retry()
		end
		return M.pump_flush()
	end
	if sqlite_available() then return dispatch_flush(close_session) end
	_last_flush_committed = false
	-- The summary lives in <config>/logs: written while the keyboard is quiet,
	-- and at stop(), never between two keys (it holds session totals, so a
	-- skipped tick loses nothing).
	if InputActivity.config_folder_quiet() then flush_json() end
	return false
end

--- Dispatches or retries one immutable flush snapshot; false never means saved.
--- Counted and, at DEBUG, timed.
--- @return boolean True only after durable COMMIT and native cleanup ACK.
function M.flush()
	if _flush_stopping then return false end
	Roi.sync(true)
	local clock = observe_calendar()
	-- The periodic flush is the session's idle check (timings ingest_tick_ms).
	if may_record() then
		queue_session_events(forward_session(clock, "tick", clock.mono_ms), clock)
		Roi.owner.tick(Roi.state, clock.mono_ms, _focused_app_id or "Unknown", clock.ts)
		Roi.queue(clock)
	end
	-- The sampler admits raw transitions at capture, independently of machine
	-- aggregates. Retain the existing conservative drain gate as well: reopening
	-- recording cannot authorize a forbidden sample, and closing it drops queues.
	if SystemMetrics then
		local transitions = SystemMetrics.take_events()
		if may_record() then
			for _, transition in ipairs(transitions) do
				_pending_system_events[#_pending_system_events + 1] = {
					ts = assert(transition.ts, "Missing system event capture timestamp"),
					date = assert(transition.date, "Missing system event capture date"),
					action = transition.action, metadata = transition.metadata,
				}
			end
		end
	end
	local started = Perf.clock()
	Perf.count("keystats.flushes")
	local result
	if _reset_request and not _flush_state then
		advance_reset_request(true)
		result = _reset_request == nil and _flush_state == nil
	else
		result = flush_dispatch()
	end
	Perf.span("keystats.flush", started)
	return result
end

--- Quiesces producers and waits for exact native retirement, independently of
--- business success. Failed persistence remains retained and is reported; it
--- must never be mistaken for a resource still owned after its cleanup ACK.
--- @return boolean True only when no native flush work remains acquired.
function M.stop()
	if not _flush_stopping then
		Roi.sync(true)
		local clock = observe_calendar()
		-- The open session ends with the daemon, before the final flush takes it.
		if may_record() then queue_session_events(forward_session(clock, "stop"), clock) end
		Roi.owner.finish(Roi.state, _focused_app_id or "Unknown", clock.ts)
		Roi.queue(clock)
		_flush_stopping = true
		_live = new_live_tracker()
		if _reset_request then finish_reset_request(_reset_request, false) end
		_maintenance.advance()
		_flush_generation = _flush_generation + 1
		_flush_listeners = {}
	end
	M.pump_flush()
	if SqliteWriter and SqliteWriter.has_private_file_debt() then return false end
	if _flush_state then
		local operation = _flush_state.operation
		if not operation then return false end
		-- A failed, physically settled attempt is not retried during shutdown.
		-- A live attempt keeps its original deadline and can finish normally.
		if operation:is_retryable() then operation:cancel(); M.pump_flush() end
		if operation:is_settled() then
			local result = operation.result
			if type(result) == "table" and result.committed ~= true then return true end
		end
		if _flush_state then return false end
	end
	if _stop_final_dispatched then return true end
	_stop_final_dispatched = true
	if sqlite_available() then
		if dispatch_flush() then return true end
		if _flush_state then return M.stop() end
		if SqliteWriter.flush_transport_available() then
			Logger.error(LOG, "Final SQLite persistence was refused before acquisition; source remains retained.")
		end
		return true
	end
	if not _stop_fallback_attempted then
		_stop_fallback_attempted = true
		_last_flush_committed = false
		if flush_json() ~= true then Logger.error(LOG, "Final session summary publication failed before shutdown.") end
		Logger.error(LOG, "Final SQLite history remains uncommitted; summary publication cannot acknowledge its source.")
	end
	return true
end


-- =========================================
-- =========================================
-- ======= 7/ Delegate Methods =============
-- =========================================
-- =========================================

--- Returns the rolling WPM (delegates to metrics_collector).
--- Returns 0 when metrics_collector is unavailable.
--- @return number
function M.get_wpm()
	if not Metrics then return 0.0 end
	return Metrics.get_wpm(Monotonic.now_ms())
end

--- The readouts' live numbers: { wpm, source, source_variant, source_time (s) }.
--- @param now_ms number|nil Monotonic milliseconds; now when nil.
--- @return table
function M.get_live_stats(now_ms)
	return LiveWpm.stats(_live, now_ms or Monotonic.now_ms())
end

--- Returns session statistics.
--- Returns a safe empty table when metrics_collector is unavailable.
--- @return table
function M.get_session_stats()
	if not Metrics then return { keystrokes = 0, words = 0, start_time = 0, duration_ms = 0 } end
	return Metrics.get_session_stats()
end

--- Returns top N n-grams.
--- Returns empty table when metrics_collector is unavailable.
--- @param n number
--- @return table
function M.get_ngrams(n)
	if not Metrics then return {} end
	return Metrics.get_ngrams(n)
end

--- Whether fresh capture still needs a durable reset boundary.
has_reset_input = function()
	return next(_pending_typing_events) ~= nil or #_pending_hotstring_events > 0
		or #_pending_shortcut_events > 0 or #_pending_llm_events > 0 or #_raw_pending.network > 0
		or #_clipboard.pending > 0 or #Roi.pending > 0
		or #_raw_pending.window_topo > 0 or #_raw_pending.av > 0
		or #_pending_window_switch_events > 0 or #_pending_session_events > 0
		or #_pending_system_events > 0 or #_pending_app_switch_events > 0
end

--- Ends the typing session after its source and closing rows are committed.
--- Daily history and input arriving during an outstanding reset remain owned.
--- @return boolean acknowledged False while persistence is refused or pending.
reset_session_step = function()
	if _session_reset_attempt or M.has_flush_debt() or _flush_stopping then return false end
	if not (sqlite_available()) then
		Logger.error(LOG, "Metrics session reset refused: durable SQLite persistence is unavailable.")
		return false
	end
	local generation = _flush_generation
	local closing = _session.fork().stop()
	local committed = _session_reset_flush and _session_reset_flush.committed == true
	if not committed or has_reset_input() or #closing > 0 then
		local attempt = { original = _session, successor = new_session_tracker(),
			rollback_events = copy_flush_value(_pending_session_events) }
		local candidate_events = copy_flush_value(_pending_session_events)
		local previous_receipt = _session_reset_flush
		_session_reset_attempt = attempt
		_session, _pending_session_events = attempt.successor, candidate_events
		local called, persisted = pcall(function()
			local clock = observe_calendar()
			queue_session_events(closing, clock)
			return flush_dispatch(true)
		end)
		local current = _session_reset_attempt == attempt and _session == attempt.successor
		local receipt = _session_reset_flush
		local acquired = _flush_state ~= nil or (called and persisted == true)
			or (receipt ~= previous_receipt and receipt ~= nil and receipt.committed == true)
		-- Only an actual native owner or its completed receipt admits the close.
		-- On refusal the original branch already includes reentrant input/ticks,
		-- so restoring it removes the provisional close without replaying keys.
		if current and not acquired then
			_session, _pending_session_events = attempt.original, attempt.rollback_events
		end
		if _session_reset_attempt == attempt then _session_reset_attempt = nil end
		assert(current, "Metrics session reset lost its original construction owner")
		if not called then
			Logger.error(LOG, "Metrics session reset construction raised after capture ownership settled: %s.",
				ErrorDescription.describe(persisted))
			error(persisted, 0)
		end
		if persisted ~= true then
			if _flush_state then
				Logger.info(LOG, "Metrics session reset awaits its SQLite COMMIT and native cleanup acknowledgement.")
			else
				Logger.error(LOG, "Metrics session reset persistence was refused; source and live figures remain retained.")
			end
			return false
		end
	end
	if has_reset_input() then
		Logger.info(LOG, "Metrics session reset awaits input admitted during its persistence boundary.")
		return false
	end
	-- A synchronous flush already advances the UI generation. An acknowledged
	-- asynchronous request instead retires its generation on this final retry.
	if _flush_generation == generation then _flush_generation = generation + 1 end
	_session_reset_flush = nil
	_hold_token = {}
	if Metrics then Metrics.reset_session() end
	-- App/day accumulators and their COMMIT watermarks are historical data,
	-- not live session figures. Clearing them also erased pending input and
	-- made a later flush lose or duplicate what the user had already typed.
	for _, app in pairs(_app_stats) do
		app.last_key_at, app.wpm_ring, app.char_window = nil, {}, {}
	end
	_typing_last_key_at = {}
	_typing_boundary, _app_key_boundary = {}, {}
	_live = new_live_tracker()
	_session = new_session_tracker()
	_session_started_at = os.time() * 1000
	return true
end

--- Performs a synchronous reset step without borrowing another user's request.
--- @return boolean acknowledged
function M.reset_session()
	if _reset_request then return false end
	return reset_session_step()
end

--- Owns one user reset through native completion without blocking the loop.
--- @param complete function Receives success and an opaque completion receipt.
--- @return boolean accepted Whether this request owns its continuation.
function M.request_session_reset(complete)
	if type(complete) ~= "function" then
		Logger.error(LOG, "Metrics session reset requires a completion callback.")
		return false
	end
	if _reset_request or _session_reset_attempt or _flush_state or _flush_stopping then return false end
	_reset_request = { complete = complete, origin = _flush_generation }
	advance_reset_request(true)
	return true
end

--- Completes the dashboard request once, with its receipt.
--- @param request table The owned request.
--- @param success boolean Whether the operation committed.
--- @param path string|nil The Export copy.
function _maintenance.finish(request, success, path)
	if _maintenance.request ~= request then return end
	_maintenance.request = nil
	if success then
		Logger.success(LOG, "Metrics %s done.", request.kind)
	else
		Logger.error(LOG, "Metrics %s refused; the store is unchanged.", request.kind)
	end
	local called, err = pcall(request.complete, success, path)
	if not called then
		Logger.error(LOG, "Metrics %s completion callback raised: %s.", request.kind, ErrorDescription.describe(err))
	end
end

--- Takes the Export copy of the settled store.
--- @param request table The owned request.
function _maintenance.export(request)
	local Maintenance = require("metrics.engine.maintenance")
	local folder, reason = Maintenance.downloads_dir(os.getenv)
	if not folder then
		Logger.error(LOG, "Metrics export has no destination: %s.", reason)
		return _maintenance.finish(request, false)
	end
	if not require("core.fs.adapters.file_system").exists(folder) then
		Logger.error(LOG, "Metrics export destination %s does not exist.", folder)
		return _maintenance.finish(request, false)
	end
	local path = folder .. "/" .. Maintenance.export_file_name(os.time(), require("core.timing.host_zone"))
	local sql = require("metrics.engine.queries").render("export.vacuum_into", "cli_json", { path = path })
	local copied = SqliteWriter.exec_sql(sql) == true
	_maintenance.finish(request, copied, copied and path or nil)
end

--- Drives the dashboard request: it waits for the flush to settle, then the
--- Export copies the store, or the Purge flushes its tombstone and completes
--- once that flush commits.
function _maintenance.advance()
	local request = _maintenance.request
	if not request or _maintenance.running then return end
	if _flush_stopping or not sqlite_available() then return _maintenance.finish(request, false) end
	if _flush_state then return end
	_maintenance.running = true
	local called, err = pcall(function()
		if request.kind == "export" then return _maintenance.export(request) end
		if request.tombstone then
			-- A failed COMMIT retains its snapshot in _flush_state, so a settled
			-- store after the tombstone's dispatch is that tombstone committed.
			_projection_cache = { manifest = {}, today = {} }
			if _last_flush_committed ~= true then
				-- Never let a refused purge commit later with a later flush.
				for index, event in ipairs(_pending_system_events) do
					if event == request.tombstone then table.remove(_pending_system_events, index); break end
				end
			end
			if _last_flush_committed ~= true then return _maintenance.finish(request, false) end
			-- Ergopti Studio shows its saved read at once: it must not show what was purged.
			if not require("metrics.engine.studio_snapshot").retire(_sqlite_path) then
				Logger.error(LOG, "Metrics purge applied, but the saved Ergopti Studio read could not be removed.")
				return _maintenance.finish(request, false)
			end
			return _maintenance.finish(request, true)
		end
		local Maintenance = require("metrics.engine.maintenance")
		request.tombstone = Maintenance.tombstone(Calendar.capture().wall_ms / 1000,
			require("core.timing.host_zone"))
		-- Linux rows stamp ts in UTC; the writer stores the offset of that
		-- instant, from which the purge reads the tombstone's local time (KMD-1).
		request.tombstone.ts = request.tombstone.metadata.utc
		_pending_system_events[#_pending_system_events + 1] = request.tombstone
		flush_dispatch()
	end)
	_maintenance.running = false
	if not called then
		Logger.error(LOG, "Metrics %s raised: %s.", request.kind, ErrorDescription.describe(err))
		return _maintenance.finish(request, false)
	end
	if request.tombstone and _maintenance.request == request and not _flush_state then _maintenance.advance() end
end

--- Owns one dashboard Export or Purge through this single writer. Both wait
--- for the flush to settle; a Purge appends a tombstone to the ledger that
--- every device applies while replaying (purge_schema.sql).
--- @param kind string "export" or "purge".
--- @param complete function Receives success and, for an Export, its path.
--- @return boolean accepted Whether this request owns its completion.
function M.request_metrics_maintenance(kind, complete)
	if not require("metrics.engine.maintenance").KINDS[kind] or type(complete) ~= "function" then
		Logger.error(LOG, "Metrics maintenance needs a known kind and a completion callback.")
		return false
	end
	if _maintenance.request or _reset_request or _flush_stopping or not sqlite_available() then return false end
	_maintenance.request = { kind = kind, complete = complete }
	Logger.start(LOG, "Metrics %s requested; waiting for the flush to settle.", kind)
	if _flush_state then flush_dispatch() else _maintenance.advance() end
	return true
end

--- Resolves only this collector's exact completed reset and source generation.
--- @param receipt table Opaque completion identity, never caller-owned fields.
--- @param origin_generation number Generation at request admission.
--- @return number|nil generation Current generation authorized by that receipt.
--- @return boolean|nil success The acknowledged business outcome.
function M.reset_receipt_generation(receipt, origin_generation)
	if type(receipt) ~= "table" or type(origin_generation) ~= "number" then return nil end
	local record = _reset_receipts[receipt]
	if not record or record.origin ~= origin_generation or record.generation ~= _flush_generation
		or _flush_state or _flush_stopping then return nil end
	return record.generation, record.success
end



-- =========================================
-- =========================================
-- ======= 8/ JSON Serialiser ==============
-- =========================================
-- =========================================

--- Minimal JSON encoder for export (no external dependency).
--- NOTE: assigned (not "local function") so it writes to the forward-declared
--- upvalue.  Using "local function" would create a shadow local and leave the
--- upvalue nil for closures defined between the forward-decl and this point.
_to_json = function(val, objects)
	if type(val) == "nil" then return "null" end
	if type(val) == "boolean" then return val and "true" or "false" end
	if type(val) == "number" then
		-- Handle NaN/Inf gracefully.
		if val ~= val then return "0" end  -- NaN
		if val == math.huge or val == -math.huge then return "0" end
		return tostring(val)
	end
	if type(val) == "string" then
		-- Every U+0000-U+001F byte must travel escaped: a raw control inside
		-- the quotes is not JSON, and a strict decoder on another driver
		-- rejects the whole events_json row carrying it.
		return '"' .. val:gsub('[%z\1-\31\\"]', function(ch)
			if ch == '\\' then return '\\\\' end
			if ch == '"' then return '\\"' end
			if ch == '\n' then return '\\n' end
			if ch == '\r' then return '\\r' end
			if ch == '\t' then return '\\t' end
			if ch == '\b' then return '\\b' end
			if ch == '\f' then return '\\f' end
			return string.format('\\u%04x', string.byte(ch))
		end) .. '"'
	end
	if type(val) == "table" then
		local is_array = not (objects and objects[val]) and (#val > 0 or next(val) == nil)
		if is_array then
			local parts = {}
			for _, v in ipairs(val) do parts[#parts + 1] = _to_json(v, objects) end
			return "[" .. table.concat(parts, ",") .. "]"
		else
			local parts = {}
			for k, v in pairs(val) do
				parts[#parts + 1] = _to_json(tostring(k), objects) .. ":" .. _to_json(v, objects)
			end
			return "{" .. table.concat(parts, ",") .. "}"
		end
	end
	return "null"
end


--- How many raw-event buffers are waiting for a flush (tests). Session events
--- are left out: the clock ticks them on its own, whatever a test types.
--- @return integer
function M._pending_buffer_count_for_test()
	local count = #_pending_hotstring_events + #_pending_shortcut_events + #_pending_llm_events
		+ #_raw_pending.network + #_clipboard.pending + #Roi.pending + #_raw_pending.window_topo + #_raw_pending.av
		+ #_pending_app_switch_events + #_pending_window_switch_events
	for _, stream in pairs(_pending_typing_events) do
		for _, pending in ipairs(stream.runs) do count = count + #pending.events end
	end
	if _flush_state then
		local held = _flush_state.snapshot.buffers
		count = count + #held.hotstrings + #held.shortcuts + #held.llm + #held.switches + #held.windows + #held.roi
		for _, stream in pairs(held.typing) do
			for _, pending in ipairs(stream.runs) do count = count + #pending.events end
		end
	end
	return count
end

return M
