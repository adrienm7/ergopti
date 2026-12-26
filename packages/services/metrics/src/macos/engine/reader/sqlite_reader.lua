--- metrics/engine/reader/sqlite_reader.lua

--- ==============================================================================
--- MODULE: Keystats SQLite Reader
--- DESCRIPTION:
--- Read-only projection layer that translates the new schema (agg_app_day,
--- agg_app_day_*, ngram_*) into the JSON shape historically consumed by the
--- metrics_apps and metrics_typing webview frontends. Lets the existing JS
--- code keep working while the storage backend has changed completely.
---
--- FEATURES & RATIONALE:
--- 1. Cross-device aggregation: rows from every `devices` row are summed by
---    (date, app) so the user sees a single global stat regardless of the
---    machine that produced it.
--- 2. View-cache aware: results computed for the "all-time → today" common
---    range are stored in `view_cache` so subsequent opens are instantaneous.
---    The cache is invalidated on every `meta.rev` bump (handled by the
---    ingest tick).
--- 3. Format-stable: emits dictionaries shaped like the legacy `manifest`
---    and `today_idx` so the metrics_apps / metrics_typing webview JS does
---    not need to be rewritten in this iteration.
--- 4. Paced mode: every projection accepts an optional `infra.paced_job`
---    pacer. Each statement is then drained and finalized before its rows are
---    handled with pauses, and the all-time n-gram projection is read one day
---    at a time, so no step blocks the run loop for long and no SQLite read
---    lock is held across a pause (the rollback-journal ingest would fail its
---    COMMIT with SQLITE_BUSY). Both modes share the SQL and row handlers.
---
--- DEPENDENCIES:
--- - hs.sqlite3, hs.json.
--- ==============================================================================

local M = {}
local ManifestKeys = require("metrics.engine.view.manifest_keys")

local hs      = hs
local json    = require("hs.json")
local sqlite3 = require("hs.sqlite3")

local Logger = require("core.logger.engine.logger")
local Literal = require("core.fs.engine.sqlite.literal")
local Queries = require("metrics.engine.queries")
local KUtils = require("metrics.engine.utils")
local LOG    = "keystats.sqlite_reader"
local BUSY_TIMEOUT_MS = require("core.timing.engine.timings").ms("keystats", "sqlite_read_busy_timeout_ms")





-- ==========================
-- ==========================
-- ======= 1/ Helpers =======
-- ==========================
-- ==========================

--- Open the canonical db.sqlite cache. Returns a sqlite3 handle or nil.
--- The open itself is read-only: the default flags are READWRITE|CREATE, which
--- created an absent cache (or a dangling link's target) before query_only.
--- @param sqlite_path string Absolute path to db.sqlite.
local function _open(sqlite_path)
	local db, err = sqlite3.open(sqlite_path, sqlite3.OPEN_READONLY)
	if not db then
		Logger.error(LOG, "Cannot open SQLite at %s: %s.", sqlite_path, tostring(err))
		return nil
	end
	db:exec("PRAGMA query_only = 1;")
	-- Rollback-journal store: the writer's COMMIT locks readers out for
	-- milliseconds. Wait for it instead of refusing at once (a partial
	-- projection). A hot journal is not waited for: only the writer recovers it.
	db:exec(string.format("PRAGMA busy_timeout = %d;", BUSY_TIMEOUT_MS))
	return db
end

--- Quote a string for safe SQL embedding.
local function _q(s) return "'" .. Literal.escape(tostring(s)) .. "'" end

--- Runs a db:nrows() query loop under pcall so a schema mismatch or corrupt-db
--- exception never propagates out of the reader into the metrics-dashboard
--- timer callbacks that call it (F-MED-28). _open() already guards the initial
--- connect, but nothing downstream guarded the 15+ query loops that follow —
--- an exception raised while stepping through `nrows()` (mid-iteration, not
--- just at prepare time) used to escape all the way to the HS Console.
--- @param label string Short description of the query, for the error log.
--- @param fn function Zero-argument function that runs the `for r in
--- db:nrows(...) do ... end` loop body. Its side effects (writes into the
--- caller's result table) are safe to leave partially applied on failure —
--- an aborted projection pass still returns whatever prior passes populated.
--- @param pacer table|nil Pacer from `infra.paced_job`; pauses after the query.
local function _safe_query(label, fn, pacer)
	local ok, err = pcall(fn)
	if not ok then
		local formatted, detail = pcall(tostring, err)
		Logger.error(LOG, "Query failed (%s): %s.", label,
			formatted and detail or "unprintable query error")
	end
	if pacer then pacer.pause() end
	return ok
end

--- Rows handled between two pause checks in paced mode.
local PACED_ROWS_PER_PAUSE = 256

--- Iterates one query's rows. Without a pacer this is `db:nrows(sql)`. With a
--- pacer the statement is drained and finalized first, then its rows are
--- handed out with pauses, so a yield never keeps a read lock on db.sqlite.
--- @param db userdata Open handle.
--- @param sql string Statement.
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @return function iterator Yields one row table per call.
local function _rows(db, sql, pacer)
	if not pacer then return db:nrows(sql) end
	local rows = {}
	for r in db:nrows(sql) do rows[#rows + 1] = r end
	local index = 0
	return function()
		index = index + 1
		if index % PACED_ROWS_PER_PAUSE == 0 then pacer.pause() end
		return rows[index]
	end
end

--- Builds the filter of a range over a table with `date` and `app` columns.
--- @param start_date string|nil Inclusive first day.
--- @param end_date string|nil Inclusive last day.
--- @param apps table|nil Selected applications; none or an empty list means all.
--- @return string where Empty, or " WHERE …".
local function range_filter(start_date, end_date, apps)
	local clauses = {}
	if start_date and start_date ~= "" then clauses[#clauses + 1] = "date >= " .. _q(start_date) end
	if end_date and end_date ~= "" then clauses[#clauses + 1] = "date <= " .. _q(end_date) end
	if apps and #apps > 0 then
		local quoted = {}
		for _, app in ipairs(apps) do quoted[#quoted + 1] = _q(app) end
		-- A transport bucket the page cannot select: it follows every selection
		quoted[#quoted + 1] = _q("Unknown")
		clauses[#clauses + 1] = "app IN (" .. table.concat(quoted, ",") .. ")"
	end
	return #clauses > 0 and (" WHERE " .. table.concat(clauses, " AND ")) or ""
end

--- Shifts an ISO calendar date without using the current machine's timezone.
--- Device data can include dates skipped by a local timezone transition.
local function shift_day(date_str, direction)
	local y, m, d = tostring(date_str):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	if not y then error("sqlite_reader: invalid date " .. tostring(date_str), 3) end
	y, m, d = tonumber(y), tonumber(m), tonumber(d)
	local function month_days(year, month)
		local leap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
		local days = {31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
		return days[month]
	end
	local limit = month_days(y, m)
	if not limit or d < 1 or d > limit then error("sqlite_reader: invalid date " .. date_str, 3) end
	d = d + direction
	if d > limit then
		d, m = 1, m + 1
		if m > 12 then y, m = y + 1, 1 end
	elseif d < 1 then
		m = m - 1
		if m < 1 then y, m = y - 1, 12 end
		d = month_days(y, m)
	end
	if y < 0 or y > 9999 then error("sqlite_reader: date outside supported range", 3) end
	return string.format("%04d-%02d-%02d", y, m, d)
end

--- Returns the calendar day after `date_str` (YYYY-MM-DD).
--- @param date_str string Day.
--- @return string next_day
function M.next_day(date_str)
	return shift_day(date_str, 1)
end

--- Reset a per-app manifest entry with all numeric counters at 0.
local function _new_app_entry()
	return {
		chars = 0, pauses = 0, time = 0, think_time = 0,
		hs_chars = 0, llm_chars = 0,
		hs_triggers = 0, llm_triggers = 0,
		hs_suggested = 0, llm_suggested = 0,
		hs_input_chars = 0, llm_input_chars = 0,
		app_time_ms = 0,
		category = nil,
		-- Sub-aggregates populated lazily by the projection passes.
		burst_count_total           = 0,
		burst_max_cpm               = 0,
		burst_max_chars             = 0,
		burst_length_buckets        = {},
		burst_inter_delay_count     = 0,
		burst_inter_delay_sum       = 0,
		burst_inter_delay_sumsq     = 0,
		session_count_total         = 0,
		session_longest_ms          = 0,
		session_longest_chars       = 0,
		session_total_active_ms     = 0,
		session_durations           = {},
		bs_total                    = 0,
		cascade_count_total         = 0,
		cascade_max_len             = 0,
		recovery_time_sum_ms        = 0,
		recovery_time_count         = 0,
		same_finger_streak_max      = 0,
		same_hand_streak_max        = 0,
		auto_repeat_count           = 0,
		char_letter = 0, char_digit = 0, char_punct = 0,
		char_space  = 0, char_other = 0,
		first_typed_min = nil, last_typed_min = nil,
		layouts_seen = {},
		kc_hold      = {},
		media_keys   = {},
		media_hold   = {},
		win_titles   = {},
		hourly       = {},
		hourly_min5  = {},
		time_buckets = {}, credited_buckets = {},
		hs_input_time_buckets = {}, hs_input_credited_buckets = {},
		llm_input_time_buckets = {}, llm_input_credited_buckets = {},
	}
end

--- Get-or-create a (date, app) cell in `manifest`.
local function _get(manifest, date_str, app)
	app = ManifestKeys.encode(app)
	local d = manifest[date_str]
	if not d then d = {}; manifest[date_str] = d end
	local a = d[app]
	if not a then a = _new_app_entry(); d[app] = a end
	return a
end





-- ======================================
-- ======================================
-- ======= 2/ Manifest projection =======
-- ======================================
-- ======================================

--- Columns of the system-day row published under `manifest[date]._system`.
--- The two battery extrema are nil when no device sampled the battery.
local SYSTEM_DAY_FIELDS = {
	"wifi_changes", "space_switches", "battery_sum", "battery_count", "audio_muted_ms",
	"locked_ms", "sleep_ms", "awake_ms", "passive_count", "night_wake_count",
	"battery_min", "battery_max",
}

--- Adds one date window of every manifest table into `manifest`.
--- @param db userdata Open handle.
--- @param manifest table Dict being accumulated.
--- @param start_date string|nil Inclusive lower bound (YYYY-MM-DD), or nil.
--- @param end_date   string|nil Inclusive upper bound (YYYY-MM-DD), or nil.
--- @param pacer      table|nil Pacer from `infra.paced_job`.
local function _accumulate_manifest(db, manifest, start_date, end_date, pacer)
	local complete = true
	local function query(label, fn, query_pacer)
		if _safe_query(label, fn, query_pacer) ~= true then complete = false end
	end
	local function date_filter()
		local clauses = {}
		if start_date and start_date ~= "" then
			table.insert(clauses, "date >= " .. _q(start_date))
		end
		if end_date and end_date ~= "" then
			table.insert(clauses, "date <= " .. _q(end_date))
		end
		return (#clauses > 0) and (" WHERE " .. table.concat(clauses, " AND ")) or ""
	end
	-- The SQL is the shared catalogue's (_shared/metrics/data/db/queries.sql) in the
	-- in-process dialect, the same statements the Windows and Linux readers run.
	local function manifest_sql(name)
		return Queries.render(name, "native", { where = date_filter() })
	end

	-- Core agg_app_day: sum across devices.
	query("agg_app_day", function()
		for r in _rows(db, manifest_sql("manifest.app_day"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.chars            = r.chars or 0
			a.pauses           = r.pauses or 0
			a.time             = r.time_ms or 0
			a.think_time       = r.think_time_ms or 0
			a.hs_chars         = r.hs_chars or 0
			a.llm_chars        = r.llm_chars or 0
			a.hs_triggers      = r.hs_triggers or 0
			a.llm_triggers     = r.llm_triggers or 0
			a.hs_suggested     = r.hs_suggested or 0
			a.llm_suggested    = r.llm_suggested or 0
			a.hs_input_chars   = r.hs_input_chars or 0
			a.llm_input_chars  = r.llm_input_chars or 0
			a.app_time_ms      = r.app_time_ms or 0
			a.category         = r.category
		end
	end, pacer)

	-- agg_app_day_buckets → time/credited/hs_input/llm_input bucket maps.
	query("agg_app_day_buckets", function()
		for r in _rows(db, manifest_sql("manifest.buckets"), pacer) do
			local a = _get(manifest, r.date, r.app)
			local k = tostring(r.bucket_ms)
			a.time_buckets[k]               = (a.time_buckets[k]               or 0) + (r.time_sum  or 0)
			a.credited_buckets[k]           = (a.credited_buckets[k]           or 0) + (r.credited  or 0)
			a.hs_input_time_buckets[k]      = (a.hs_input_time_buckets[k]      or 0) + (r.hs_in_t   or 0)
			a.hs_input_credited_buckets[k]  = (a.hs_input_credited_buckets[k]  or 0) + (r.hs_in_c   or 0)
			a.llm_input_time_buckets[k]     = (a.llm_input_time_buckets[k]     or 0) + (r.llm_in_t  or 0)
			a.llm_input_credited_buckets[k] = (a.llm_input_credited_buckets[k] or 0) + (r.llm_in_c  or 0)
		end
	end, pacer)

	-- agg_app_day_burst.
	-- GROUP BY date, app, length_buckets_json — accumulate scalars and merge
	-- histogram buckets in Lua to avoid MIN(length_buckets_json) losing data
	-- when multiple devices contribute rows for the same (date, app). Retain
	-- source multiplicity so byte-identical blobs contribute once per device.
	query("agg_app_day_burst", function()
		for r in _rows(db, manifest_sql("manifest.burst"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.burst_count_total       = (a.burst_count_total       or 0) + (r.count_total or 0)
			a.burst_max_cpm           = math.max(a.burst_max_cpm   or 0,   r.max_cpm   or 0)
			a.burst_max_chars         = math.max(a.burst_max_chars or 0,   r.max_chars or 0)
			a.burst_inter_delay_count = (a.burst_inter_delay_count or 0) + (r.inter_count or 0)
			a.burst_inter_delay_sum   = (a.burst_inter_delay_sum   or 0) + (r.inter_sum   or 0)
			a.burst_inter_delay_sumsq = (a.burst_inter_delay_sumsq or 0) + (r.inter_sumsq or 0)
			local ok, lb = pcall(json.decode, r.length_buckets_json or "{}")
			if ok and type(lb) == "table" then
				if not a.burst_length_buckets then a.burst_length_buckets = {} end
				for k, v in pairs(lb) do
					a.burst_length_buckets[k] = (a.burst_length_buckets[k] or 0) + (v or 0) * r.source_rows
				end
			end
		end
	end, pacer)

	-- agg_app_day_session.
	query("agg_app_day_session", function()
		for r in _rows(db, manifest_sql("manifest.session"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.session_count_total      = (a.session_count_total      or 0) + (r.count_total or 0)
			if (r.longest_ms or 0)    > (a.session_longest_ms or 0)    then a.session_longest_ms    = r.longest_ms end
			if (r.longest_chars or 0) > (a.session_longest_chars or 0) then a.session_longest_chars = r.longest_chars end
			a.session_total_active_ms  = (a.session_total_active_ms or 0) + (r.total_active_ms or 0)
			local ok, durs = pcall(json.decode, r.durations_json or "[]")
			if ok and type(durs) == "table" then
				for _, d in ipairs(durs) do table.insert(a.session_durations, d) end
			end
		end
	end, pacer)

	-- agg_app_day_chars_class.
	query("agg_app_day_chars_class", function()
		for r in _rows(db, manifest_sql("manifest.chars_class"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.char_letter = r.letter or 0
			a.char_digit  = r.digit  or 0
			a.char_punct  = r.punct  or 0
			a.char_space  = r.space  or 0
			a.char_other  = r.other  or 0
			a.first_typed_min = r.first_min
			a.last_typed_min  = r.last_min
		end
	end, pacer)

	-- agg_app_day_errors.
	query("agg_app_day_errors", function()
		for r in _rows(db, manifest_sql("manifest.errors"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.bs_total              = r.bs_total or 0
			a.cascade_count_total   = r.cascade_count or 0
			a.cascade_max_len       = r.cascade_max_len or 0
			a.recovery_time_sum_ms  = r.recovery_sum or 0
			a.recovery_time_count   = r.recovery_count or 0
		end
	end, pacer)

	-- agg_app_day_ergo.
	query("agg_app_day_ergo", function()
		for r in _rows(db, manifest_sql("manifest.ergo"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.same_finger_streak_max = r.f_max or 0
			a.same_hand_streak_max   = r.h_max or 0
			a.auto_repeat_count      = r.ar_count or 0
			-- Written by the focus_first_key walker branch; the page reads both.
			a.focus_to_first_key_sum_ms = r.focus_sum or 0
			a.focus_to_first_key_count  = r.focus_count or 0
		end
	end, pacer)

	-- agg_app_day_layouts.
	query("agg_app_day_layouts", function()
		for r in _rows(db, manifest_sql("manifest.layouts"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.layouts_seen[r.layout] = (a.layouts_seen[r.layout] or 0) + (r.count or 0)
		end
	end, pacer)

	-- agg_app_day_kc_hold.
	query("agg_app_day_kc_hold", function()
		for r in _rows(db, manifest_sql("manifest.kc_hold"), pacer) do
			local a = _get(manifest, r.date, r.app)
			-- The shared dashboard reads s/n/m, as the Windows and Linux readers
			-- project them; any other key reads as a zero hold time.
			a.kc_hold[tostring(r.keycode)] = {
				s = r.s or 0, n = r.c or 0, m = r.mx or 0,
				tap = r.t or 0, hold = r.h or 0,
			}
		end
	end, pacer)

	-- Semantic keys have labelled rows, never fabricated numeric positions.
	query("ngram_media_keys", function()
		for r in _rows(db, manifest_sql("manifest.media_keys"), pacer) do
			_get(manifest, r.date, r.app).media_keys[r.media_id] = require("metrics.engine.media.store").project_press(r)
		end
	end, pacer)
	query("agg_app_day_media_hold", function()
		for r in _rows(db, manifest_sql("manifest.media_hold"), pacer) do
			_get(manifest, r.date, r.app).media_hold[r.media_id] = require("metrics.engine.media.store").project_hold(r)
		end
	end, pacer)

	-- agg_app_day_titles.
	query("agg_app_day_titles", function()
		for r in _rows(db, manifest_sql("manifest.titles"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.win_titles[r.title] = { c = r.c or 0, ms = r.ms or 0 }
		end
	end, pacer)

	-- agg_app_day_hourly.
	-- GROUP BY date, app, hour, e_buckets_json to avoid MIN(e_buckets_json) loss
	-- on multi-device installs; accumulate scalars and merge buckets in Lua.
	query("agg_app_day_hourly", function()
		for r in _rows(db, manifest_sql("manifest.hourly"), pacer) do
			local a = _get(manifest, r.date, r.app)
			local h = a.hourly[r.hour]
			if not h then
				h = { c = 0, e = 0, em = 0, es = 0, e_buckets = {} }
				a.hourly[r.hour] = h
			end
			h.c  = h.c  + (r.c  or 0)
			h.e  = h.e  + (r.e  or 0)
			h.em = h.em + (r.em or 0)
			h.es = h.es + (r.es or 0)
			local ok, buckets = pcall(json.decode, r.e_buckets_json or "{}")
			if ok and type(buckets) == "table" then
				for k, v in pairs(buckets) do
					h.e_buckets[k] = (h.e_buckets[k] or 0) + (v or 0) * r.source_rows
				end
			end
		end
	end, pacer)

	-- agg_app_day_hourly_min5.
	-- Same multi-device fix: GROUP BY slot, e_buckets_json; accumulate in Lua.
	query("agg_app_day_hourly_min5", function()
		for r in _rows(db, manifest_sql("manifest.hourly_min5"), pacer) do
			local a = _get(manifest, r.date, r.app)
			local h = a.hourly_min5[r.slot]
			if not h then
				h = { c = 0, e = 0, es = 0, e_buckets = {} }
				a.hourly_min5[r.slot] = h
			end
			h.c  = h.c  + (r.c  or 0)
			h.e  = h.e  + (r.e  or 0)
			h.es = h.es + (r.es or 0)
			local ok, buckets = pcall(json.decode, r.e_buckets_json or "{}")
			if ok and type(buckets) == "table" then
				for k, v in pairs(buckets) do
					h.e_buckets[k] = (h.e_buckets[k] or 0) + (v or 0) * r.source_rows
				end
			end
		end
	end, pacer)

	-- agg_app_day_switches_to → switches_to[destination], keyed by source app.
	-- The shared pages read it for app-pair affinity; it stays absent for an app
	-- without transitions, and destinations outside the selection are kept.
	query("agg_app_day_switches_to", function()
		for r in _rows(db, manifest_sql("manifest.switches_to"), pacer) do
			local a = _get(manifest, r.date, r.app)
			a.switches_to = a.switches_to or {}
			a.switches_to[r.app_to] = r.count or 0
		end
	end, pacer)

	-- agg_system_day → manifest[date]._system, the machine's own day that both
	-- pages read, as the Windows reader publishes it. Battery extrema stay
	-- absent on a day no device sampled; the query already ignores the zeroes
	-- a device without a battery stores.
	query("agg_system_day", function()
		for r in _rows(db, manifest_sql("manifest.system_day"), pacer) do
			local day = manifest[r.date]
			if not day then day = {}; manifest[r.date] = day end
			local system = {}
			for _, field in ipairs(SYSTEM_DAY_FIELDS) do system[field] = r[field] end
			day._system = system
		end
	end, pacer)

	return complete

end

--- Manifest source tables whose MIN/MAX(date) bound a paced manifest read.
local MANIFEST_TABLES = {
	"agg_app_day", "agg_app_day_buckets", "agg_app_day_burst", "agg_app_day_session",
	"agg_app_day_chars_class", "agg_app_day_errors", "agg_app_day_ergo", "agg_app_day_layouts",
	"agg_app_day_kc_hold", "agg_app_day_titles", "agg_app_day_hourly", "agg_app_day_hourly_min5",
	"ngram_media_keys", "agg_app_day_media_hold", "agg_app_day_switches_to", "agg_system_day",
}

--- Days per paced manifest window. The largest per-(date, app) tables return
--- tens of thousands of rows for all time; a month keeps each drained
--- statement to a fraction of that.
local MANIFEST_WINDOW_DAYS = 30

--- Returns the inclusive windows a paced manifest read visits.
--- @param db userdata Open handle.
--- @param start_date string|nil Inclusive lower bound.
--- @param end_date string|nil Inclusive upper bound.
--- @return table windows Array of { lo, hi } day pairs.
local function _manifest_windows(db, start_date, end_date)
	local lo, hi = nil, nil
	local complete = true
	for _, tbl in ipairs(MANIFEST_TABLES) do
		local accepted = _safe_query(tbl .. "(bounds)", function()
			for r in db:nrows(string.format(
				"SELECT (SELECT MIN(date) FROM %s) AS lo, (SELECT MAX(date) FROM %s) AS hi", tbl, tbl)) do
				if r.lo and (not lo or r.lo < lo) then lo = r.lo end
				if r.hi and (not hi or r.hi > hi) then hi = r.hi end
			end
		end)
		if accepted ~= true then complete = false end
	end
	-- Filters cannot create rows in an empty database. Avoid visiting every
	-- calendar window when a bounded empty read has no source dates.
	if not lo and not hi then return {}, complete end
	if not lo or not hi then return {}, false end
	if start_date and start_date ~= "" and (not lo or start_date > lo) then lo = start_date end
	if end_date and end_date ~= "" and (not hi or end_date < hi) then hi = end_date end
	local windows = {}
	if not lo or not hi or lo > hi then return windows, complete end
	-- Validate even a single-day window before the iterator accepts it.
	if not pcall(shift_day, lo, 0) or not pcall(shift_day, hi, 0) then
		Logger.error(LOG, "Cannot read manifest history: invalid date bound.")
		return windows, false
	end
	local window_lo = lo
	while window_lo <= hi do
		local window_hi = window_lo
		for _ = 2, MANIFEST_WINDOW_DAYS do
			if window_hi == hi then break end
			local following = M.next_day(window_hi)
			if following > hi then break end
			window_hi = following
		end
		windows[#windows + 1] = { window_lo, window_hi }
		if window_hi == hi then break end
		window_lo = M.next_day(window_hi)
	end
	return windows, complete
end

--- Build a manifest dict matching the legacy shape: `manifest[date][app] =
--- { chars, time, think_time, … }` summed across every device.
--- @param sqlite_path string Path to db.sqlite.
--- @param start_date  string|nil Inclusive lower bound (YYYY-MM-DD), or nil.
--- @param end_date    string|nil Inclusive upper bound (YYYY-MM-DD), or nil.
--- @param pacer       table|nil Pacer from `infra.paced_job`; reads month windows.
--- @return table The manifest dict.
--- @return boolean complete True only when all manifest queries and bounds succeeded.
function M.read_manifest(sqlite_path, start_date, end_date, pacer)
	local manifest = {}
	local complete = true
	local db = _open(sqlite_path)
	if not db then return manifest, false end
	if pacer then
		-- Every manifest cell belongs to exactly one day, so disjoint windows
		-- partition the rows without changing any cell.
		local windows, bounds_accepted = _manifest_windows(db, start_date, end_date)
		if bounds_accepted ~= true then complete = false end
		for _, window in ipairs(windows) do
			if _accumulate_manifest(db, manifest, window[1], window[2], pacer) ~= true then complete = false end
		end
	else
		if _accumulate_manifest(db, manifest, start_date, end_date, nil) ~= true then complete = false end
	end
	db:close()
	return manifest, complete
end





-- ====================================
-- ====================================
-- ======= 3/ N-gram projection =======
-- ====================================
-- ====================================

--- Map "type code" used by legacy today_idx to the underlying SQLite table.
local NGRAM_TYPE_TABLE = {
	c     = "ngram_chars",
	bg    = "ngram_bigrams",
	tg    = "ngram_trigrams",
	qg    = "ngram_quadgrams",
	pg    = "ngram_pentagrams",
	hx    = "ngram_hexagrams",
	hp    = "ngram_heptagrams",
	w     = "ngram_words",
	w_bg  = "ngram_word_bigrams",
}

--- Standalone tables whose dates also contribute to a paced n-gram read.
local NGRAM_STANDALONE_TABLES = { "ngram_shortcuts", "ngram_shortcut_bigrams", "ngram_keycodes" }

--- Returns an empty n-gram dict in the legacy `today_idx[app]` shape.
--- @return table
local function _new_ngram_dict()
	return { c = {}, bg = {}, tg = {}, qg = {}, pg = {}, hx = {}, hp = {}, w = {}, sc = {}, sc_bg = {}, w_bg = {}, kc = {},
		kc_physical = {} }
end

--- The physical presses of a window, keyed by the macOS keycode of the key.
--- Only the admitted physical capture writes a physical_press event
--- (log_manager.log_physical_press). ngram_keycodes cannot stand in for it: it
--- also counts the keycodes the Quartz event tap saw after Karabiner remapped
--- them, so a left Command sent as Backspace would show as Backspace.
--- @param start_date string|nil Inclusive lower bound.
--- @param end_date string|nil Inclusive upper bound.
--- @param apps table|nil Allowed apps (nil = all); "Unknown" is always allowed.
--- @param by_app boolean Whether to group by application too.
--- @return string sql One SELECT returning keycode, c (and app when by_app).
local function _physical_press_sql(start_date, end_date, apps, by_app)
	local clauses = { "action = 'physical_press'" }
	if start_date and start_date ~= "" then clauses[#clauses + 1] = "date >= " .. _q(start_date) end
	if end_date and end_date ~= "" then clauses[#clauses + 1] = "date <= " .. _q(end_date) end
	-- The press's app lives in its metadata: the inner select names it `app`, so
	-- the application filter is the same `app IN (…, 'Unknown')` every n-gram
	-- read applies, and the date bounds stay on the (date, action) index.
	local app_filter = ""
	if apps and #apps > 0 then
		local quoted = {}
		for _, a in ipairs(apps) do quoted[#quoted + 1] = _q(a) end
		quoted[#quoted + 1] = _q("Unknown")
		app_filter = " WHERE app IN (" .. table.concat(quoted, ",") .. ")"
	end
	return "SELECT " .. (by_app and "app, " or "") .. "keycode, COUNT(*) AS c FROM ("
		.. "SELECT json_extract(metadata_json, '$.app') AS app, json_extract(metadata_json, '$.keycode') AS keycode"
		.. " FROM events_system WHERE " .. table.concat(clauses, " AND ") .. ")" .. app_filter
		.. " GROUP BY " .. (by_app and "app, keycode" or "keycode")
end

--- Whether a stored physical keycode is a key the heatmap can name.
--- @param keycode any Value json_extract returned.
--- @return boolean
local function _physical_keycode(keycode)
	return math.type(keycode) == "integer" and keycode >= 0
end

--- Refuses non-finite SQL totals rather than certifying an unusable projection.
local function finite_number(value, fallback)
	local number = tonumber(value) or fallback
	assert(number == number and number ~= math.huge and number ~= -math.huge,
		"non-finite n-gram aggregate")
	return number
end

local function finite_sum(left, right)
	if math.type(left) == "integer" and math.type(right) == "integer" then
		assert(not (right > 0 and left > math.maxinteger - right)
			and not (right < 0 and left < math.mininteger - right), "n-gram integer overflow")
	end
	return finite_number(left + right, 0)
end


--- Adds one row of the catalogue's n-gram read into a dictionary item. TOTAL
--- returns floats, and a row whose counters are not numbers comes back raw:
--- it reads as zero rather than as the number its text happens to start with,
--- as on Linux. Identical source maps count once per contributing row.
--- @param item table { c, t, e, hs, llm, o } accumulated in place.
--- @param r table A ngram.tokens or ngram.tokens_by_app row.
local function _merge_ngram_row(item, r)
	item.c = finite_sum(item.c, finite_number(r.c, 0))
	item.t = finite_sum(item.t, finite_number(r.td, 0))
	item.e = finite_sum(item.e, finite_number(r.e, 0))
	local copies = finite_number(r.source_rows, 1)
	-- An empty source map contributes nothing; skipping its decode is exact
	local raw = r.esrc_json or "{}"
	local ok, src = true, nil
	if raw ~= "{}" then ok, src = pcall(json.decode, raw) end
	if ok and type(src) == "table" then
		item.hs  = finite_sum(item.hs, finite_number(src.hotstring, 0) * copies)
		item.llm = finite_sum(item.llm, finite_number(src.llm, 0) * copies)
		for k, v in pairs(src) do
			if KUtils.is_other_synthetic_source(k) then
				item.o = finite_sum(item.o, finite_number(v, 0) * copies)
			end
		end
	end
end


--- Runs one short read on a handle of its own.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param sql string
--- @param take function Called with each row.
--- @return boolean read
local function _read_once(sqlite_path, sql, take)
	local db = _open(sqlite_path)
	if not db then return false end
	local read = _safe_query("words", function()
		for row in db:nrows(sql) do take(row) end
	end)
	db:close()
	return read == true
end

--- The days that hold words from one on, for the completions of the dictionary.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param since string Inclusive first day.
--- @return table|nil days The newest first, or nil when the read failed.
function M.read_word_days(sqlite_path, since)
	local days = {}
	local read = _read_once(sqlite_path, Queries.render("words.days", "native", { since = since }),
		function(row) days[#days + 1] = row.date end)
	return read and days or nil
end

--- How often each word was typed in one day.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @param date string The day.
--- @return table|nil words { { token, count }, … }, or nil when the read failed.
function M.read_day_words(sqlite_path, date)
	local words = {}
	local read = _read_once(sqlite_path, Queries.render("words.of_day", "native", { date = date }),
		function(row) words[#words + 1] = { row.token, row.c } end)
	return read and words or nil
end

--- Lists only present days in the requested range across all n-gram families.
--- @param db userdata Open handle.
--- @param start_date string|nil Inclusive lower bound.
--- @param end_date string|nil Inclusive upper bound.
--- @return table days Ascending YYYY-MM-DD strings.
--- @return boolean complete False when any bounds query failed.
local function _ngram_days(db, start_date, end_date)
	local found = {}
	local complete = true
	local tables = { table.unpack(NGRAM_STANDALONE_TABLES) }
	for _, tbl in pairs(NGRAM_TYPE_TABLE) do tables[#tables + 1] = tbl end
	local clauses = {}
	if start_date and start_date ~= "" then clauses[#clauses + 1] = "date >= " .. _q(start_date) end
	if end_date and end_date ~= "" then clauses[#clauses + 1] = "date <= " .. _q(end_date) end
	local where = #clauses > 0 and (" WHERE " .. table.concat(clauses, " AND ")) or ""
	for _, tbl in ipairs(tables) do
		local accepted = _safe_query(tbl .. "(bounds)", function()
			for r in db:nrows("SELECT DISTINCT date FROM " .. tbl .. where .. " ORDER BY date") do
				-- Stored dates are untrusted: a calendar-invalid day must not
				-- certify a complete projection either.
				if type(r.date) ~= "string" or not r.date:match("^%d%d%d%d%-%d%d%-%d%d$")
					or not pcall(shift_day, r.date, 0) then
					error("invalid n-gram date in census")
				end
				found[r.date] = true
			end
		end)
		if accepted ~= true then complete = false end
	end
	return require("core.text.engine.table_util").sorted_keys(found), complete
end

--- Adds one date window of every n-gram table into `out`. The row handlers are
--- additive, so reading a range in one window or day by day gives the same dict.
--- @param db userdata Open handle.
--- @param out table Dict being accumulated.
--- @param start_date string|nil Inclusive lower bound.
--- @param end_date string|nil Inclusive upper bound.
--- @param selected_apps table|nil Array of allowed apps (nil = all).
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @return boolean complete False when any n-gram query failed.
local function _accumulate_ngrams(db, out, start_date, end_date, selected_apps, pacer)
	local complete = true
	local function query(label, fn, query_pacer)
		if _safe_query(label, fn, query_pacer) ~= true then complete = false end
	end
	local app_filter = (selected_apps and #selected_apps > 0) and selected_apps or nil
	local where = range_filter(start_date, end_date, app_filter)

	-- The catalogue's ngram.tokens (shared with Linux) groups by token and
	-- esrc_json, so multi-device rows are not collapsed via MIN(esrc_json): each
	-- distinct blob gets its own row and is merged in Lua. Wrapped per-table: a schema mismatch on one ngram table must not abort
	-- the projection for the other eight (F-MED-28).
	for code, tbl in pairs(NGRAM_TYPE_TABLE) do
		query(tbl, function()
			for r in _rows(db, Queries.render("ngram.tokens", "native",
				{ table = tbl, where = where, conjunction = where == "" and " WHERE " or " AND " }), pacer) do
				local item = out[code][r.token]
				if not item then
					item = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
					out[code][r.token] = item
				end
				_merge_ngram_row(item, r)
			end
		end, pacer)
	end

	-- Counts only. Accumulated rather than assigned so day windows add up.
	local function add_count(bucket, key, count)
		local item = bucket[key]
		if not item then
			item = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			bucket[key] = item
		end
		item.c = finite_sum(item.c, finite_number(count, 0))
	end

	-- Shortcuts (counts only).
	query("ngram_shortcuts", function()
		for r in _rows(db, string.format([[
			SELECT token, TOTAL(c) AS c FROM ngram_shortcuts %s GROUP BY token
		]], where), pacer) do
			add_count(out.sc, r.token, r.c)
		end
	end, pacer)
	query("ngram_shortcut_bigrams", function()
		for r in _rows(db, string.format([[
			SELECT token, TOTAL(c) AS c FROM ngram_shortcut_bigrams %s GROUP BY token
		]], where), pacer) do
			add_count(out.sc_bg, r.token, r.c)
		end
	end, pacer)
	-- Keycodes.
	query("ngram_keycodes", function()
		for r in _rows(db, string.format([[
			SELECT keycode, TOTAL(c) AS c FROM ngram_keycodes %s GROUP BY keycode
		]], where), pacer) do
			add_count(out.kc, tostring(r.keycode), r.c)
		end
	end, pacer)
	query("events_system(physical_press)", function()
		for r in _rows(db, _physical_press_sql(start_date, end_date, selected_apps, false), pacer) do
			if _physical_keycode(r.keycode) then add_count(out.kc_physical, tostring(r.keycode), r.c) end
		end
	end, pacer)
	return complete
end

--- Build a {c, bg, tg, …} dict matching the legacy `today_idx[app]` shape,
--- merged across every device for the requested date range and (optional)
--- app filter.
--- @param sqlite_path  string Path to db.sqlite.
--- @param start_date   string|nil Inclusive lower bound.
--- @param end_date     string|nil Inclusive upper bound.
--- @param selected_apps table|nil Array of allowed apps (nil = all).
--- @param pacer table|nil Pacer from `infra.paced_job`; reads one day per window.
--- @return table { c={tok→{c,t,e,hs,llm,o}}, bg=…, … }.
--- @return boolean complete True only when the open and every query succeeded;
---   a cache must never certify a partial dict.
function M.read_ngrams(sqlite_path, start_date, end_date, selected_apps, pacer)
	local out = _new_ngram_dict()
	local db = _open(sqlite_path)
	if not db then return out, false end
	local complete = true
	if pacer then
		-- One all-time GROUP BY sorts every row in its first step; a day keeps each
		-- statement short enough to sit between two pauses.
		local days, bounds_complete = _ngram_days(db, start_date, end_date)
		if bounds_complete ~= true then complete = false end
		for _, day in ipairs(days) do
			if _accumulate_ngrams(db, out, day, day, selected_apps, pacer) ~= true then complete = false end
		end
	else
		complete = _accumulate_ngrams(db, out, start_date, end_date, selected_apps, nil) == true
	end
	db:close()
	return out, complete
end

--- Reads the all-time character, bigram and trigram families Ergopti Studio
--- analyses (_shared/metrics/engine/view/studio_ngrams.lua), every device and app
--- summed. The open is read only; the other families are skipped so a large
--- store answers quickly.
--- @param sqlite_path string Absolute path to db.sqlite.
--- @return table ngrams { c, bg, tg } dictionaries.
--- @return boolean complete True only when the open and every query succeeded.
function M.read_studio_ngrams(sqlite_path)
	local out = { c = {}, bg = {}, tg = {} }
	local db = _open(sqlite_path)
	if not db then return out, false end
	local complete = true
	for _, family in ipairs(require("metrics.engine.view.studio_ngrams").FAMILIES) do
		local tbl = NGRAM_TYPE_TABLE[family.code]
		local ok = _safe_query(tbl, function()
			for r in _rows(db, Queries.render("ngram.tokens", "native",
				{ table = tbl, where = "", conjunction = " WHERE " })) do
				local item = out[family.code][r.token]
				if not item then
					item = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
					out[family.code][r.token] = item
				end
				_merge_ngram_row(item, r)
			end
		end)
		if ok ~= true then complete = false end
	end
	db:close()
	return out, complete
end

--- Adds every entry of `from` into `into`, using the same additive fields as
--- the row handlers. Used to extend a cached historical dict by new days.
--- An all-time history holds every distinct token, so the merge pauses at each
--- one when given a pacer: unpaced, one extension held the main thread 458 ms
--- (field report 2026-11-03 01:04).
--- @param into table Dict from read_ngrams, mutated.
--- @param from table Dict from read_ngrams.
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @return table into
function M.merge_ngrams(into, from, pacer)
	if pacer ~= nil and (type(pacer) ~= "table" or type(pacer.pause) ~= "function") then
		error("sqlite_reader.merge_ngrams: the pacer must come from core.timing.engine.paced_job", 2)
	end
	for code, tokens in pairs(from) do
		local bucket = into[code]
		if not bucket then bucket = {}; into[code] = bucket end
		for token, item in pairs(tokens) do
			if pacer then pacer.pause() end
			local target = bucket[token]
			if not target then
				target = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
				bucket[token] = target
			end
			local c = finite_sum(target.c, item.c)
			local t = finite_sum(target.t, item.t)
			local e = finite_sum(target.e, item.e)
			local hs_count = finite_sum(target.hs, item.hs)
			local llm = finite_sum(target.llm, item.llm)
			local other = finite_sum(target.o, item.o)
			target.c, target.t, target.e = c, t, e
			target.hs, target.llm, target.o = hs_count, llm, other
		end
	end
	return into
end

--- Splits a range request at today, the boundary between the historical
--- dict and the live per-app slice.
--- @param start_date string|nil Inclusive lower bound.
--- @param end_date   string|nil Inclusive upper bound.
--- @param today_str  string Current day (YYYY-MM-DD).
--- @return table { includes_today = boolean, historical_end = string }
function M.split_bounds(start_date, end_date, today_str)
	-- `today` is a separate per-app projection for the live dashboard.  It must
	-- only participate when the requested inclusive range actually covers today;
	-- otherwise changing the date filter to a historical day leaks current keys
	-- into the displayed totals.
	local includes_today = (not start_date or start_date == "" or start_date <= today_str)
		and (not end_date or end_date == "" or end_date >= today_str)
	-- Historical: anything strictly before today. Calendar arithmetic on the
	-- date string avoids invalid days (2026-01-00) and DST-length days.
	local yesterday_str = shift_day(today_str, -1)
	local historical_end = yesterday_str
	if end_date and end_date ~= "" and end_date < today_str then historical_end = end_date end
	return { includes_today = includes_today, historical_end = historical_end }
end

--- Builds today's per-app n-gram slice of a range request, shaped like the
--- legacy `today_idx[app] = {c, bg, …}`, empty when the range excludes today.
--- @param sqlite_path  string Path to db.sqlite.
--- @param start_date   string|nil
--- @param end_date     string|nil
--- @param selected_apps table|nil
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @param today_str string|nil Current day; defaults to the local date.
--- @return table today_idx {app→{c=,…}}.
--- @return boolean complete True when excluded or every requested today query succeeded.
function M.read_today_split(sqlite_path, start_date, end_date, selected_apps, pacer, today_str)
	today_str = today_str or os.date("%Y-%m-%d")
	local includes_today = M.split_bounds(start_date, end_date, today_str).includes_today
	-- Today: per-app ngram dict for each selected app, but never outside the
	-- caller's requested date interval.
	local today_idx = {}
	local db = includes_today and _open(sqlite_path) or nil
	local complete = not includes_today
	if db then
		complete = true
		local safe_query = _safe_query
		local function _safe_query(label, fn, query_pacer)
			if safe_query(label, fn, query_pacer) ~= true then complete = false end
		end
		local app_clause = ""
		if selected_apps and #selected_apps > 0 then
			local quoted = {}
			for _, a in ipairs(selected_apps) do table.insert(quoted, _q(a)) end
			table.insert(quoted, _q("Unknown"))
			app_clause = " AND app IN (" .. table.concat(quoted, ",") .. ")"
		end
		-- The catalogue's ngram.tokens_by_app groups by app, token and esrc_json,
		-- so each distinct blob is accumulated in Lua. Wrapped per-table: a schema mismatch on one ngram table must not abort
		-- the projection for the other eight (F-MED-28).
		for code, tbl in pairs(NGRAM_TYPE_TABLE) do
			_safe_query(tbl, function()
				local where = " WHERE date = " .. _q(today_str) .. app_clause
				for r in _rows(db, Queries.render("ngram.tokens_by_app", "native",
					{ table = tbl, where = where, conjunction = " AND " }), pacer) do
					if not today_idx[r.app] then
						today_idx[r.app] = { c={},bg={},tg={},qg={},pg={},hx={},hp={},w={},sc={},sc_bg={},w_bg={},kc={},
							kc_physical={} }
					end
					local item = today_idx[r.app][code] and today_idx[r.app][code][r.token]
					if not item then
						item = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 }
						if not today_idx[r.app][code] then today_idx[r.app][code] = {} end
						today_idx[r.app][code][r.token] = item
					end
					_merge_ngram_row(item, r)
				end
			end, pacer)
		end

		-- Physical keycodes and shortcuts live OUTSIDE NGRAM_TYPE_TABLE, so the loop
		-- above never touched them — but the keycode heatmap and both shortcut tabs
		-- read today's slice from here. Without these three passes those views showed
		-- only historical data and never moved while the user typed, which reads as
		-- "the heatmap is broken" rather than as missing data. The historical branch
		-- already covers all three; this is the today projection catching up (parity
		-- with the Windows reader).
		local function _today_bucket(app)
			if not today_idx[app] then
				today_idx[app] = { c={},bg={},tg={},qg={},pg={},hx={},hp={},w={},sc={},sc_bg={},w_bg={},kc={},
					kc_physical={} }
			end
			return today_idx[app]
		end

		_safe_query("ngram_keycodes(today)", function()
			for r in _rows(db, string.format([[
				SELECT app, keycode, TOTAL(c) AS c FROM ngram_keycodes
				WHERE date = %s %s GROUP BY app, keycode
			]], _q(today_str), app_clause), pacer) do
				_today_bucket(r.app).kc[tostring(r.keycode)] =
					{ c = finite_number(r.c, 0), t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			end
		end, pacer)

		_safe_query("events_system(physical_press, today)", function()
			for r in _rows(db, _physical_press_sql(today_str, today_str, selected_apps, true), pacer) do
				if type(r.app) == "string" and r.app ~= "" and _physical_keycode(r.keycode) then
					_today_bucket(r.app).kc_physical[tostring(r.keycode)] =
						{ c = finite_number(r.c, 0), t = 0, e = 0, hs = 0, llm = 0, o = 0 }
				end
			end
		end, pacer)

		_safe_query("ngram_shortcuts(today)", function()
			for r in _rows(db, string.format([[
				SELECT app, token, TOTAL(c) AS c FROM ngram_shortcuts
				WHERE date = %s %s GROUP BY app, token
			]], _q(today_str), app_clause), pacer) do
				_today_bucket(r.app).sc[r.token] =
					{ c = finite_number(r.c, 0), t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			end
		end, pacer)

		_safe_query("ngram_shortcut_bigrams(today)", function()
			for r in _rows(db, string.format([[
				SELECT app, token, TOTAL(c) AS c FROM ngram_shortcut_bigrams
				WHERE date = %s %s GROUP BY app, token
			]], _q(today_str), app_clause), pacer) do
				_today_bucket(r.app).sc_bg[r.token] =
					{ c = finite_number(r.c, 0), t = 0, e = 0, hs = 0, llm = 0, o = 0 }
			end
		end, pacer)

		db:close()
	end

	return today_idx, complete
end

--- Convenience wrapper: returns { historical = non-today rows, today = today_app_idx }
--- so the legacy metrics_typing JS can keep its split. `today_app_idx` is
--- shaped like `today_idx[app] = {c, bg, …}` for compatibility.
--- @param sqlite_path  string Path to db.sqlite.
--- @param start_date   string|nil
--- @param end_date     string|nil
--- @param selected_apps table|nil
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @return table { historical = {c=,…}, today = {app→{c=,…}} }.
--- @return boolean complete All requested historical and today reads succeeded.
function M.read_range_split_today(sqlite_path, start_date, end_date, selected_apps, pacer)
	local today_str = os.date("%Y-%m-%d")
	local bounds = M.split_bounds(start_date, end_date, today_str)
	local historical, history_complete = M.read_ngrams(sqlite_path, start_date, bounds.historical_end,
		selected_apps, pacer)
	local future_requested = (end_date and end_date ~= "" and end_date > today_str)
		or (start_date and start_date ~= "" and start_date > today_str and (not end_date or end_date == ""))
	if future_requested then
		local first = M.next_day(today_str)
		if start_date and start_date > first then first = start_date end
		local future, complete = M.read_ngrams(sqlite_path, first, end_date, selected_apps, pacer)
		M.merge_ngrams(historical, future, pacer)
		history_complete = history_complete == true and complete == true
	end
	local today_idx, today_complete = M.read_today_split(sqlite_path, start_date, end_date, selected_apps,
		pacer, today_str)
	return { historical = historical, today = today_idx }, history_complete == true and today_complete == true
end






--- Counts the hotstrings that fired in a range, by trigger and family. The result
--- holds the triggers in clear, so its owner must not write it to disk.
--- @param sqlite_path string Path to db.sqlite.
--- @param query table { start_date, end_date, apps } of the page's selection.
--- @param cipher table The text cipher { decrypt, vault_state }.
--- @param pacer table Pacer from `infra.paced_job`.
--- @return table usage { rows, unreadable, locked, incomplete }
function M.read_hotstring_usage(sqlite_path, query, cipher, pacer)
	local where = range_filter(query.start_date, query.end_date, query.apps)
	local read = require("metrics.engine.view.hotstring_usage").read({
		cipher = cipher,
		page_rows = require("core.timing.engine.timings").count("keystats", "hotstring_usage_page_rows"),
		page = function(after, page_rows)
			-- Opened per page: a pause must not keep a handle on a store the writer may replace
			local db = _open(sqlite_path)
			if not db then return {}, false end
			local rows = {}
			local accepted = _safe_query("hotstring usage", function()
				for row in db:nrows(Queries.render("hotstring.fired", "native", { where = where,
					conjunction = where == "" and " WHERE " or " AND ", after = after, page_rows = page_rows })) do
					rows[#rows + 1] = row
				end
			end)
			db:close()
			return rows, accepted
		end,
	})
	while read.step() do pacer.pause() end
	return read.usage()
end





-- ========================================
-- ========================================
-- ======= 4/ Past-data fingerprint =======
-- ========================================
-- ========================================

--- Tables and numeric expressions summed by the past-data fingerprint. Every
--- manifest source is covered directly. The bigram to heptagram tables are
--- covered through `ngram_chars`: the walker credits an n-gram only for the
--- character that ends it, and that character increments `ngram_chars` on the
--- same day in the same flush, so no n-gram row of a past day changes without
--- the chars witness changing too. Word n-grams and physical-key tables have
--- their own triggers (word boundaries, shortcuts, keycodes) and are listed.
local FINGERPRINT_SOURCES = {
	{ "ngram_chars",             "c", "td", "e", "length(esrc_json)" },
	{ "ngram_words",             "c" },
	{ "ngram_word_bigrams",      "c" },
	{ "ngram_keycodes",          "c" },
	{ "ngram_media_keys",        "c" },
	{ "ngram_shortcuts",         "c" },
	{ "ngram_shortcut_bigrams",  "c" },
	{ "agg_app_day",             "chars", "pauses", "time_ms", "think_time_ms", "app_time_ms",
		"hs_chars", "llm_chars", "hs_triggers", "llm_triggers", "hs_suggested", "llm_suggested",
		"hs_input_chars", "llm_input_chars" },
	{ "agg_app_day_buckets",     "time_sum", "credited", "hs_input_time_sum", "llm_input_time_sum" },
	{ "agg_app_day_burst",       "count_total", "inter_delay_sum", "length(length_buckets_json)" },
	{ "agg_app_day_session",     "count_total", "total_active_ms", "length(durations_json)" },
	{ "agg_app_day_chars_class", "letter", "digit", "punct", "space", "other" },
	{ "agg_app_day_errors",      "bs_total", "cascade_count", "recovery_sum_ms" },
	{ "agg_app_day_ergo",        "auto_repeat_count", "same_finger_streak_max", "same_hand_streak_max",
		"focus_to_first_key_sum_ms", "focus_to_first_key_count" },
	{ "agg_app_day_layouts",     "count" },
	{ "agg_app_day_kc_hold",     "count", "sum_ms", "hold_count" },
	{ "agg_app_day_media_hold",  "count", "sum_ms", "max_ms", "tap_count", "hold_count" },
	{ "agg_app_day_titles",      "c", "ms" },
	{ "agg_app_day_hourly",      "c", "e", "es", "length(e_buckets_json)" },
	{ "agg_app_day_hourly_min5", "c", "e", "es", "length(e_buckets_json)" },
	{ "agg_app_day_switches_to", "count" },
	{ "agg_system_day",          "wifi_changes", "space_switches", "locked_ms", "sleep_ms", "awake_ms", "passive_count" },
}

--- Summarizes every row the dashboards read for days up to `through_date`,
--- so a cached projection of those days can prove it is still current. Each
--- statement is one small aggregate scan and runs to completion before the
--- pacer may pause.
--- @param sqlite_path string Path to db.sqlite.
--- @param through_date string Inclusive last day (YYYY-MM-DD).
--- @param pacer table|nil Pacer from `infra.paced_job`.
--- @return string|nil fingerprint Nil when any source could not be read.
--- @return string|nil err Failure detail.
function M.fingerprint(sqlite_path, through_date, pacer)
	local db = _open(sqlite_path)
	if not db then return nil, "db.sqlite could not be opened" end
	local parts = {}
	local failure = nil
	for _, source in ipairs(FINGERPRINT_SOURCES) do
		local columns = { "COUNT(*) AS n" }
		for i = 2, #source do columns[#columns + 1] = string.format("TOTAL(%s) AS s%d", source[i], i) end
		local sql = string.format("SELECT %s FROM %s WHERE date <= %s",
			table.concat(columns, ", "), source[1], _q(through_date))
		local ok, err = pcall(function()
			for r in db:nrows(sql) do
				local values = { tostring(r.n) }
				for i = 2, #source do values[#values + 1] = string.format("%.17g", r["s" .. i] or 0) end
				parts[#parts + 1] = source[1] .. "=" .. table.concat(values, ":")
			end
		end)
		if not ok then
			failure = failure or string.format("%s: %s", source[1], tostring(err))
		end
		if pacer then pacer.pause() end
	end
	db:close()
	if failure then return nil, failure end
	return table.concat(parts, "|")
end


return M
