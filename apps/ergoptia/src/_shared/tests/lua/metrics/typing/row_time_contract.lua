--- _shared/tests/lua/metrics/typing/row_time_contract.lua

--- ==============================================================================
--- MODULE: Row Time, Ledger Values And Speed Helpers Contract
--- DESCRIPTION:
--- The calendar arithmetic of a row's instant at the edges of months, years and
--- leap days, the tombstone and export names of the dashboard, the offset
--- column migration and the shared speed and n-gram helpers.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers

local function fails(message, body)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil,
		"wanted: " .. message .. " got: " .. tostring(failure))
end

--- A zone a fixed number of minutes east of UTC.
local function zone(minutes)
	local LocalTime = require("metrics.engine.local_time")
	local function fields(seconds)
		local y, mo, d, h, mi, s = LocalTime.utc_ts(seconds + minutes * 60):match("(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)")
		return { year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi),
			sec = tonumber(s) }
	end
	return { local_fields = fields, local_epoch = function() return nil end }
end




-- ===============================
-- ===============================
-- ======= 1/ Calendar ===========
-- ===============================
-- ===============================

local INSTANTS = {
	{ 0, "1970-01-01 00:00:00" }, { -1, "1969-12-31 23:59:59" }, { 86399, "1970-01-01 23:59:59" },
	{ 951782400, "2000-02-29 00:00:00" }, { 951868800, "2000-03-01 00:00:00" }, { 946684799, "1999-12-31 23:59:59" },
	{ 1709164800, "2024-02-29 00:00:00" }, { 4107456000, "2100-02-28 00:00:00" }, { 4107542400, "2100-03-01 00:00:00" },
	{ 1735689599, "2024-12-31 23:59:59" }, { 1735689600, "2025-01-01 00:00:00" }, { -62135596800, "0001-01-01 00:00:00" },
	{ -2203891200, "1900-03-01 00:00:00" }, { -2203891201, "1900-02-28 23:59:59" },
	{ 13569465600, "2400-01-01 00:00:00" }, { -11670912000, "1600-03-01 00:00:00" },
	{ -62167219200, "0000-01-01 00:00:00" },
	{ 1774915200, "2026-03-31 00:00:00" },
}

local function calendar_cases()
	local LocalTime = require("metrics.engine.local_time")

	helpers.it("(metrics-time) tells a day and an hour that exist from a text that is no time", function()
		for _, ts in ipairs({ "2026-12-26 10:00:00", "2026-12-26 23:59:59.999", "2026-12-26T00:00:00", "2028-02-29 10:00:00",
			"2026-01-01 00:00:00", "2026-12-31 00:00:00 torn" }) do
			helpers.assert_eq(LocalTime.is_time(ts), true, ts)
		end
		for _, ts in ipairs({ "", "z", "now", "2026-12-26", "2026-00-10 10:00:00", "2026-13-01 10:00:00", "2026-12-00 10:00:00",
			"2026-12-32 10:00:00", "2027-02-29 10:00:00", "2026-04-31 10:00:00", "2026-12-26 24:00:00", "2026-12-26 10:60:00",
			"2026-12-26 10:00:60", " 2026-12-26 10:00:00" }) do
			helpers.assert_eq(LocalTime.is_time(ts), false, ts)
		end
		for _, value in ipairs({ 7, true, {} }) do helpers.assert_eq(LocalTime.is_time(value), false, type(value)) end
		helpers.assert_eq(LocalTime.is_time(nil), false)
	end)

	helpers.it("(metrics-time) writes each instant of the calendar's edges", function()
		for _, case in ipairs(INSTANTS) do
			helpers.assert_eq(LocalTime.utc_ts(case[1]), case[2], tostring(case[1]))
		end
		helpers.assert_eq(LocalTime.utc_ts(1.9), "1970-01-01 00:00:01")
	end)

	helpers.it("(metrics-time) reads each written instant back", function()
		for _, case in ipairs(INSTANTS) do
			helpers.assert_eq(LocalTime.local_ts(case[2], 0, false), case[2])
			helpers.assert_eq(LocalTime.offset_of_utc(case[2], zone(90)), 90, case[2])
		end
	end)

	helpers.it("(metrics-time) counts an offset across a day in both directions", function()
		for _, minutes in ipairs({ 0, 1499, -1499, 840, -720 }) do
			for _, epoch in ipairs({ 0, 86399, 1735689599.5 }) do
				helpers.assert_eq(LocalTime.offset_at(epoch, zone(minutes)), minutes)
			end
		end
		for _, value in ipairs({ 0, -1499, 1499 }) do helpers.assert_eq(LocalTime.valid_offset(value), true) end
		for _, value in ipairs({ 1500, -1500, 1.5, "0" }) do helpers.assert_eq(LocalTime.valid_offset(value), false) end
	end)

	helpers.it("(metrics-time) refuses an instant, a zone or a timestamp it cannot read", function()
		local here = zone(60)
		for _, call in ipairs({ function() LocalTime.offset_at("0", here) end, function() LocalTime.utc_ts(nil) end,
			function() LocalTime.local_fields("0", here) end }) do
			fails("an instant needs its epoch", call)
		end
		for _, broken in ipairs({ 5, { local_fields = print }, { local_epoch = print } }) do
			fails("local_time needs the device\x27s zone", function() LocalTime.offset_at(0, broken) end)
			fails("local_time needs the device\x27s zone", function() LocalTime.local_fields(0, broken) end)
			fails("local_time needs the device\x27s zone",
				function() LocalTime.from_local("2026-01-02 03:04:05", broken) end)
		end
		helpers.assert_eq(LocalTime.local_fields(61.7, here).min, 1)
		for _, ts in ipairs({ 5, "2026-01-02", "x" }) do
			fails("not a metrics timestamp: " .. tostring(ts), function() LocalTime.offset_of_utc(ts, here) end)
			fails("not a metrics timestamp: " .. tostring(ts), function() LocalTime.from_local(ts, here) end)
		end
		fails("the local timestamp has no instant: 2026-01-02 03:04:05", function()
			LocalTime.from_local("2026-01-02 03:04:05", { local_fields = here.local_fields, local_epoch = function() end })
		end)
		fails("a row\x27s offset must be whole minutes within +-18 h, got 1500",
			function() LocalTime.local_ts("2026-01-02 03:04:05", 1500, false) end)
	end)

	helpers.it("(metrics-time) keeps the fraction and each legacy reading", function()
		local ts = "2026-01-02 23:30:00.250"
		helpers.assert_eq(LocalTime.local_ts(ts, 60, false), "2026-01-03 00:30:00.250")
		helpers.assert_eq(LocalTime.local_ts("2026-01-02T23:30:00", nil, true, -30), "2026-01-02 23:00:00")
		helpers.assert_eq(LocalTime.local_ts(ts, nil, false), ts)
		helpers.assert_nil(LocalTime.local_ts("yesterday", 0, false))
		local utc, offset = LocalTime.from_local(ts, { local_fields = zone(60).local_fields,
			local_epoch = function() return LocalTime.MAX_OFFSET_MIN end })
		helpers.assert_eq({ utc, offset }, { "1970-01-01 00:24:59.250", 60 })
	end)
end





-- ====================================
-- ====================================
-- ======= 2/ Ledger values ===========
-- ====================================
-- ====================================

local function ledger_cases()
	local Maintenance = require("metrics.engine.maintenance")
	local Column = require("metrics.engine.utc_offset_column")

	helpers.it("(metrics-time) stamps a purge and names an export in local time", function()
		helpers.assert_eq(Maintenance.tombstone(86399.0625, zone(60)), {
			ts = "1970-01-02 00:59:59.062", date = "1970-01-02", action = "metrics_purge",
			metadata = { utc = "1970-01-01 23:59:59.062" },
		})
		helpers.assert_eq(Maintenance.tombstone(0, zone(0)).ts, "1970-01-01 00:00:00.000")
		helpers.assert_eq(Maintenance.tombstone(1023 / 1024, zone(0)).ts, "1970-01-01 00:00:00.999")
		helpers.assert_eq(Maintenance.export_file_name(0, zone(61)), "ergopti-metrics-1970-01-01_01-01-00.sqlite")
		helpers.assert_eq(Maintenance.KINDS, { export = true, purge = true })
		for _, epoch in ipairs({ "1", -1 }) do
			fails("a purge tombstone needs a wall-clock instant", function() Maintenance.tombstone(epoch, zone(0)) end)
			fails("an export name needs a wall-clock instant", function() Maintenance.export_file_name(epoch, zone(0)) end)
		end
	end)

	helpers.it("(metrics-time) finds the Downloads folder or says why not", function()
		local function folder(variables) return { Maintenance.downloads_dir(function(name) return variables[name] end) } end
		helpers.assert_eq(folder({ XDG_DOWNLOAD_DIR = "/d", HOME = "/h" }), { "/d" })
		helpers.assert_eq(folder({ XDG_DOWNLOAD_DIR = "", HOME = "/h" }), { "/h/Downloads" })
		helpers.assert_eq(folder({ XDG_DOWNLOAD_DIR = 5, HOME = "mutated" }), { "mutated/Downloads" })
		for _, home in ipairs({ "", 5 }) do
			helpers.assert_eq(folder({ HOME = home }), { nil, "HOME is not set" })
		end
		fails("the Downloads folder needs an environment reader", function() Maintenance.downloads_dir() end)
	end)

	helpers.it("(metrics-time) adds the offset column to each raw table that lacks it", function()
		helpers.assert_eq(Column.COLUMN, "utc_offset_min")
		helpers.assert_eq(Column.statements({}), {})
		local statements = Column.statements({ "events_typing", "events_roi" })
		local triggers = Column.purge_triggers()
		helpers.assert_eq(#statements, 2 + #triggers)
		helpers.assert_eq(statements[1], "ALTER TABLE events_typing ADD COLUMN utc_offset_min " .. Column.DEFINITION .. ";")
		helpers.assert_eq(statements[3], "DROP TRIGGER IF EXISTS metrics_purge_timed_apply;")
		helpers.assert_eq(triggers[2], "metrics_purge_timed_guard_typing")
		helpers.assert_eq(#triggers, 1 + #Column.TABLES)
		fails("the tables without the offset column are a list", function() Column.statements() end)
		fails("not a raw metrics table: events_other", function() Column.statements({ "events_other" }) end)
	end)

	helpers.it("(metrics-time) lists every raw table of the schema with its column definition", function()
		local path = require("core.fs.engine.paths").shared("metrics/data/db/schema.sql")
		local handle = assert(io.open(path, "rb"), "cannot open " .. path)
		local schema = handle:read("*a")
		handle:close()
		local raw = {}
		for name in schema:gmatch("CREATE TABLE IF NOT EXISTS (events_[%w_]+)") do raw[#raw + 1] = name end
		helpers.assert_eq(Column.TABLES, raw)
		helpers.assert_true(schema:find("utc_offset_min " .. Column.DEFINITION .. ",", 1, true) ~= nil
			or schema:find("utc_offset_min " .. Column.DEFINITION .. "\n", 1, true) ~= nil, Column.DEFINITION)
		helpers.assert_eq(Column.missing_query(), "SELECT m.name FROM sqlite_master m WHERE m.type = \x27table\x27 AND m.name IN (\x27"
			.. table.concat(raw, "\x27,\x27") .. "\x27) AND NOT EXISTS (SELECT 1 FROM pragma_table_info(m.name) p WHERE p.name = "
			.. "\x27utc_offset_min\x27) ORDER BY m.name;")
	end)
end





-- ==================================
-- ==================================
-- ======= 3/ Speed and grams =======
-- ==================================
-- ==================================

local function speed_cases()
	local Metrics = require("metrics.engine.metrics")

	helpers.it("(metrics-time) computes a speed only over two instants apart", function()
		helpers.assert_eq({ Metrics.DEFAULT_CHARS_PER_WORD, Metrics.DEFAULT_WPM_RING_CAPACITY }, { 5, 2000 })
		for _, ring in ipairs({ 5, {}, { 1 }, { 1, 1 }, { 2, 1 } }) do
			helpers.assert_eq(Metrics.compute_wpm_from_ring(ring), 0)
		end
		helpers.assert_eq(Metrics.compute_wpm_from_ring({ 0, 1000 }), 12)
		helpers.assert_eq(Metrics.compute_wpm_from_ring({ 0, 2000 }), 6)
		helpers.assert_eq(Metrics.compute_wpm_from_ring({ 0, 500, 1000 }, 2), 60)
		for _, bad in ipairs({ 0, -1, "x" }) do
			helpers.assert_eq(Metrics.compute_wpm_from_ring({ 0, 1000 }, bad), 12)
			helpers.assert_eq(Metrics.compute_wpm_from_events(5, 60000, bad), 1)
		end
		helpers.assert_eq(Metrics.compute_wpm_from_ring({ 0, 1000 }, 1), 60)
		helpers.assert_eq(Metrics.compute_wpm_from_events(10, 60000, 1), 10)
		helpers.assert_eq(Metrics.compute_wpm_from_events(1, 1), 12000)
		for _, case in ipairs({ { 0, 1 }, { 1, 0 }, { "1", 1 }, { 1, "1" }, { -1, 1 }, { 1, -1 } }) do
			helpers.assert_eq(Metrics.compute_wpm_from_events(case[1], case[2]), 0)
		end
	end)

	helpers.it("(metrics-time) counts a gram once its window is full", function()
		local window, grams = {}, {}
		for _, ch in ipairs({ "a", "b", "c", "a", "b" }) do Metrics.record_ngram(window, 2, grams, ch) end
		helpers.assert_eq(grams, { ab = 2, bc = 1, ca = 1 })
		helpers.assert_eq(window, { "a", "b" })
		window, grams = {}, {}
		for _, ch in ipairs({ "a", "b", "c", "d" }) do Metrics.record_ngram(window, nil, grams, ch) end
		helpers.assert_eq(grams, { abc = 1, bcd = 1 })
		window, grams = {}, {}
		Metrics.record_ngram(window, 0, grams, "a")
		Metrics.record_ngram(window, 1, grams, "a")
		helpers.assert_eq(grams, { a = 2 })
		for _, ch in ipairs({ "", 5 }) do Metrics.record_ngram(window, 1, grams, ch) end
		Metrics.record_ngram(nil, 1, grams, "a")
		Metrics.record_ngram(window, 1, nil, "a")
		helpers.assert_eq(grams, { a = 2 })
		helpers.assert_eq(window, { "a" })
	end)

	helpers.it("(metrics-time) ranks the most frequent grams first", function()
		local grams = {}
		for index = 1, 12 do grams["g" .. index] = index end
		helpers.assert_eq(#Metrics.get_top_ngrams(grams), 10)
		helpers.assert_eq(Metrics.get_top_ngrams(grams, 2), { { gram = "g12", count = 12 }, { gram = "g11", count = 11 } })
		helpers.assert_eq(#Metrics.get_top_ngrams(grams, 0), 1)
		helpers.assert_eq(#Metrics.get_top_ngrams(grams, 2.9), 2)
		helpers.assert_eq(#Metrics.get_top_ngrams(grams, 50), 12)
		helpers.assert_eq(Metrics.get_top_ngrams(5, 1), {})
	end)

	helpers.it("(metrics-time) drops the instants older than the window", function()
		local ring = { 1, 2, 3, 4 }
		helpers.assert_eq(Metrics.prune_wpm_ring(ring, 10, 7), 2)
		helpers.assert_eq(ring, { 3, 4 })
		helpers.assert_eq(Metrics.prune_wpm_ring(5, 10, 7), 0)
		helpers.assert_eq(Metrics.prune_wpm_ring({ -1, 0 }, nil, nil), 1)
		helpers.assert_eq(Metrics.prune_wpm_ring({}, 1, 1), 0)
		helpers.assert_eq(Metrics.prune_wpm_ring({ 1 }, 10, 0), 1)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("row time, ledger values and speed helpers (metrics-time)", function()
		calendar_cases()
		ledger_cases()
		speed_cases()
	end)
end

return M
