--- tests/unit/metrics/engine/privacy/test_filtered_rows_cleanup.lua

--- ==============================================================================
--- MODULE: One-Time Cleanup Of Rows The Filters Refuse (macOS)
--- DESCRIPTION:
--- Drives the cleanup with the real SQLite writer over real databases, through
--- the Python bridge, and an in-memory ledger: private titles and excluded
--- applications leave the ledger, today's journal, the cache, what was counted
--- from them and the kept copy; every other row stays as it was.
--- ==============================================================================

local SECRETS = { "Secret page", "Diary", "Letter to A.", "SecurityAgent" }

local STATE = { private_filter_enabled = true, system_auth_filter_enabled = true,
	disabled_apps = { { name = "Diary", appPath = "/Applications/Diary.app" } } }

local WINDOWS = {
	{ 1, "Browser", "News", "Secret page - Private Browsing" },
	{ 2, "Browser", "Secret page - Private Browsing", "It's news" },
	{ 3, "Diary", "Letter to A.", "Letter to A. (2)" },
	{ 4, "Editor", "one.txt", "two.txt" },
}
local SWITCHES = {
	{ 5, "Browser", "Diary" }, { 6, "Diary", "Editor" }, { 7, "Editor", "Browser" }, { 8, "SecurityAgent", "Editor" },
}

local function text(value) return value and "'" .. value:gsub("'", "''") .. "'" or "NULL" end

local case = { module = "metrics.engine.privacy.filtered_rows_cleanup", record = "filtered_rows_erased",
	stage_suffix = ".filtered-rows", argument = STATE }

function case.ledger()
	local rows = { "-- === ingest batch 0 -> 9 ===\n" }
	for _, row in ipairs(WINDOWS) do
		rows[#rows + 1] = string.format("INSERT OR IGNORE INTO events_window_switch (device_id, id, ts, date, app, "
			.. "prev_title, next_title, duration_ms, utc_offset_min) VALUES ('device', %d, '2026-01-01 08:00:00.000', "
			.. "'2026-01-01', %s, %s, %s, 5000, 60);\n", row[1], text(row[2]), text(row[3]), text(row[4]))
	end
	for _, row in ipairs(SWITCHES) do
		rows[#rows + 1] = string.format("INSERT OR IGNORE INTO events_app_switch (device_id, id, ts, date, prev_app, "
			.. "next_app, duration_ms, utc_offset_min) VALUES ('device', %d, '2026-01-01 08:00:00.000', '2026-01-01', "
			.. "%s, %s, 7000, 60);\n", row[1], text(row[2]), text(row[3]))
	end
	return table.concat(rows)
end

function case.stored(db)
	local out = {}
	local function add(sql)
		for row in db:nrows(sql) do out[#out + 1] = row.line end
	end
	add("SELECT id || ' ' || app || '|' || ifnull(prev_title, '-') || '|' || ifnull(next_title, '-') || '|' || duration_ms"
		.. " AS line FROM events_window_switch ORDER BY id")
	add("SELECT id || ' ' || ifnull(prev_app, '-') || '|' || ifnull(next_app, '-') || '|' || duration_ms AS line"
		.. " FROM events_app_switch ORDER BY id")
	add("SELECT 'title ' || app || '|' || title AS line FROM agg_app_day_titles ORDER BY app, title")
	add("SELECT 'day ' || app || '|' || chars || '|' || app_time_ms AS line FROM agg_app_day ORDER BY app")
	add("SELECT 'to ' || app_from || '|' || app_to AS line FROM agg_app_day_switches_to ORDER BY app_from, app_to")
	return table.concat(out, "\n")
end

local COUNTED = [[
INSERT INTO agg_app_day_titles (device_id, date, app, title, ms) VALUES
	('device', '2026-01-01', 'Browser', 'News', 1), ('device', '2026-01-01', 'Browser', 'Secret page - Private Browsing', 1),
	('device', '2026-01-01', 'Diary', 'Letter to A.', 1);
INSERT INTO agg_app_day (device_id, date, app, chars, app_time_ms) VALUES
	('device', '2026-01-01', 'Browser', 3, 7000), ('device', '2026-01-01', 'Diary', 0, 7000),
	('device', '2025-12-01', 'Diary', 12, 7000);
INSERT INTO agg_app_day_switches_to (device_id, date, app_from, app_to, count) VALUES
	('device', '2026-01-01', 'Browser', 'Diary', 1), ('device', '2026-01-01', 'Editor', 'SecurityAgent', 1),
	('device', '2026-01-01', 'Editor', 'Browser', 1);
]]

local JOURNAL = {
	'{"type":"window_switch","app":"Browser","prev_title":"Secret page - Private Browsing","duration_ms":2}',
	'{"type":"window_switch","app":"Browser","prev_title":"News","duration_ms":2}',
	'{"type":"app_switch","prev_app":"Editor","next_app":"Diary","duration_ms":2}',
	'{"type":"typing","app":"Editor"}', "not a line",
}

--- The process that owns the scenario; the parent owns SQLite.
local function child()
	package.path = arg[3] .. "/?.lua;" .. package.path
	local world = require("tests.support.keystats.network_name_world").of_child(case)
	local journal, retired = table.concat(JOURNAL, "\n") .. "\n", 0
	package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path)
		assert(path == "/today.log", path)
		return journal, "ok"
	end }
	package.loaded["core.fs.adapters.ledger_scrub"] = { JOURNAL_SUFFIX = ".append", exists = function() return true end,
		blank = function(_, ranges)
			for _, range in ipairs(ranges) do
				journal = journal:sub(1, range.at) .. (" "):rep(range.length) .. journal:sub(range.at + range.length + 1)
			end
			return true
		end }
	package.loaded["core.fs.adapters.ledger_append"] = { retire = function() retired = retired + 1 return true end }
	world.exec(COUNTED)
	local result = { kind = "done" }
	world.start()
	world.run()
	result.after, result.ledger, result.journal, result.retired = world.snapshot(), world.ledger, journal, retired
	result.started_again = world.start()
	result.log = table.concat(world.log, "\n")
	world.close()
	print(require("core.text.engine.json").encode(result))
end

if arg and arg[0] and arg[0]:match("test_filtered_rows_cleanup%.lua$") then
	child()
	os.exit(true, true)
end

local helpers = require("tests.helpers")
local World = require("tests.support.keystats.network_name_world")
local source = assert(debug.getinfo(1, "S").source):gsub("^@", "")

helpers.describe("cleanup of the stored rows the filters refuse (filtered-rows)", function()
	helpers.it("(filtered-rows) leaves no private title and no excluded application, and every other row", function()
		local result = World.run_child(helpers, source)
		local rows = { "1 Browser|News|-|5000", "2 Browser|-|It's news|5000", "3 |-|-|5000", "4 Editor|one.txt|two.txt|5000",
			"5 Browser|-|7000", "6 -|Editor|0", "7 Editor|Browser|7000", "8 -|Editor|0" }
		helpers.assert_eq(result.after.copy, table.concat(rows, "\n"))
		for _, counted in ipairs({ "title Browser|News", "day Browser|3|7000", "day Diary|12|0", "to Editor|Browser" }) do
			rows[#rows + 1] = counted
		end
		helpers.assert_eq(result.after.cache, table.concat(rows, "\n"), "what was typed there before the exclusion stays")
		for _, secret in ipairs(SECRETS) do
			helpers.assert_nil(result.ledger:find(secret, 1, true), secret)
			helpers.assert_nil(result.journal:find(secret, 1, true), secret)
			helpers.assert_nil(result.log:find(secret, 1, true), secret)
		end
		local _, statements = result.ledger:gsub("INSERT", "")
		helpers.assert_eq(statements, #WINDOWS + #SWITCHES, "no row is lost")
		helpers.assert_eq(result.ledger:match("^[^\n]*"), "-- === ingest batch 0 -> 9 ===")
		helpers.assert_eq(#result.journal, #table.concat(JOURNAL, "\n") + 1, "the journal keeps its size")
		helpers.assert_true(result.journal:find(JOURNAL[2] .. "\n", 1, true) ~= nil)
		helpers.assert_eq(result.retired, 1)
		helpers.assert_eq(result.after.done, "1")
		helpers.assert_eq(result.started_again, false, "once")
	end)
end)
