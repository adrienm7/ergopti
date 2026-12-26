--- tests/unit/metrics/engine/storage/test_ledger_rebuild_rows.lua

--- ==============================================================================
--- MODULE: Statistics Rebuilt From Another Device's Raw Rows
--- DESCRIPTION:
--- A Linux dashboard reads aggregates only, so what the rebuild derives from a
--- sibling's raw rows is all the user sees of that machine. These cases hand it
--- raw rows and state the rows it asks the writer to store, and which raw rows
--- it refuses as a whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Rebuild = require("metrics.engine.ledger_rebuild")
local Json = require("core.text.engine.json")
local LocalTime = require("metrics.engine.local_time")
local Logger = require("core.logger.engine.shim")

local DEVICE = "other'device"

local SCHEMA = table.concat({
	"CREATE TABLE IF NOT EXISTS devices (", "CREATE TABLE IF NOT EXISTS events_typing (",
	"CREATE TABLE IF NOT EXISTS agg_app_day (", "CREATE TABLE IF NOT EXISTS ngram_chars (",
	"CREATE TABLE IF NOT EXISTS my_agg_x (",
}, "\n")

local function hex(text)
	return (text:gsub(".", function(c) return string.format("%02X", c:byte()) end))
end

--- A store holding the given raw rows, answering as the sqlite3 CLI does.
--- @param raw table { events_typing = { row, ... }, ... }
local function store(raw, os_name, replies)
	return { query_rows = function(sql)
		local name = sql:match("FROM (events_[%w_]+)")
		if replies and replies[name or "devices"] ~= nil then return replies[name or "devices"] or nil end
		if not name then return { hex(os_name or "darwin") } end
		local columns = {}
		for column in sql:gmatch("hex%(coalesce%(([%w_]+),''%)%)") do columns[#columns + 1] = column end
		local lines = {}
		for _, row in ipairs(raw[name] or {}) do
			local fields = {}
			for index, column in ipairs(columns) do fields[index] = hex(tostring(row[column] or "")) end
			lines[#lines + 1] = table.concat(fields, " ")
		end
		return lines
	end }
end

--- One typing row holding the given keystrokes.
local function typing(events, fields)
	local out = { ts = "2026-11-05 09:15:00.000", date = "2026-11-05", app = "Safari", layout = "ergopti",
		events_json = type(events) == "string" and events or Json.encode(events) }
	for key, value in pairs(fields or {}) do out[key] = value end
	return out
end

--- Keystrokes for a text, one byte each.
local function keys(text, delay)
	local out = {}
	for char in text:gmatch(".") do out[#out + 1] = { char, delay or 120, {} } end
	return out
end

local function walk(raw, os_name, replies, decrypt)
	return Rebuild.walk_device({ store = store(raw, os_name, replies), device_id = DEVICE,
		decrypt = decrypt or function(value) return value end })
end

--- The statements the writer is asked for, by kind.
local function rendered(raw, os_name, answer)
	local asked = {}
	local sql, unread = Rebuild.render({ store = store(raw, os_name), device_id = DEVICE, schema = SCHEMA,
		decrypt = function(value) return value end,
		statement = function(kind, device_id, ...)
			helpers.assert_eq(device_id, DEVICE)
			asked[kind] = asked[kind] or {}
			asked[kind][#asked[kind] + 1] = { ... }
			if answer then return answer(kind) end
			return "-- " .. kind
		end })
	return asked, sql, unread
end

local function refused(raw, why, os_name, replies)
	local ok, reason = pcall(walk, raw, os_name, replies)
	helpers.assert_eq(ok, false, why)
	helpers.assert_eq(reason, why)
end

helpers.describe("Raw rows the rebuild cannot read", function()
	it("refuses a device whose OS cannot be read", function()
		for _, reply in ipairs({ false, {}, { hex("linux"), hex("linux") } }) do
			refused({}, "cannot read the imported device's OS", nil, { devices = reply })
		end
	end)

	it("refuses a table that cannot be read or a line out of shape", function()
		for _, name in ipairs({ "events_typing", "events_app_switch", "events_window_switch", "events_system",
			"events_network" }) do
			refused({}, "cannot read " .. name .. " of the imported device", nil, { [name] = false })
		end
		local six = "00 00 00 00 00"
		for _, line in ipairs({ six, six .. " 00 00", six .. " 0", six .. " 000", "00" }) do
			refused({}, "malformed events_typing row", nil, { events_typing = { line } })
		end
	end)

	it("refuses a readable row whose keystrokes are not a list of keystrokes", function()
		local cases = {
			["typing event shape refused"] = { "", '"abc"', '{"a":1}', "7", '[1]', '[["a",0],[]]', '[["a",0],null,["b",0]]', '[null,["a",0]]', "[[7,0]]", '{}x', 'x{}' },
			["typing event decoding failed"] = { "[", '[["a",0]' },
		}
		for why, texts in pairs(cases) do
			for _, text in ipairs(texts) do refused({ events_typing = { typing(text) } }, why) end
		end
	end)

	it("counts nothing for an empty list or an empty object", function()
		for _, text in ipairs({ "{}", " { } ", "[]" }) do
			local batch, unread = walk({ events_typing = { typing(text) } })
			helpers.assert_nil(next(batch.app_day), text)
			helpers.assert_eq(unread, 0, text)
		end
	end)

	it("counts a sealed row no key opens, and nothing of its keystrokes", function()
		local asked = {}
		local batch, unread = walk({ events_typing = { typing("sealed"), typing("sealed"), typing(keys("ab")) } }, nil, nil,
			function(value, quiet)
				asked[#asked + 1] = quiet
				if value == "sealed" then return "" end
				return value
			end)
		helpers.assert_eq(unread, 2)
		helpers.assert_eq(batch.app_day["2026-11-05\1Safari"].chars, 2)
		helpers.assert_eq(asked[1], true, "the store's own warning is kept quiet")
	end)
end)

helpers.describe("Typing rows of another device", function()
	it("counts every row under its date column, else under its timestamp's day", function()
		local batch = walk({ events_typing = {
			typing(keys("ab"), { date = "2026-11-04" }),
			typing(keys("cde"), { date = "" }),
			typing(keys("f"), { date = "2026-11-4" }),
			typing(keys("g"), { date = "x2026-11-01" }),
			typing(keys("h"), { date = "2026-11-01x" }),
		} })
		helpers.assert_eq(batch.app_day["2026-11-04\1Safari"].chars, 2)
		helpers.assert_eq(batch.app_day["2026-11-05\1Safari"].chars, 6)
	end)

	it("joins a word typed over two rows of one application, and ends it at the last", function()
		local batch = walk({ events_typing = {
			typing(keys("he")), typing(keys("no"), { app = "Mail" }), typing(keys("y")),
		} })
		local words = batch.ngram.ngram_words
		helpers.assert_eq(words["2026-11-05\1Safari\1hey"].c, 1)
		helpers.assert_eq(words["2026-11-05\1Mail\1no"].c, 1)
		helpers.assert_eq(batch.sessions["2026-11-05\1Safari"].count_total, 1)
		helpers.assert_eq(batch.bursts["2026-11-05\1Safari"].count_total, 1)
	end)

	it("keeps the layout a row names, and none for a row naming none", function()
		local batch = walk({ events_typing = { typing(keys("a")), typing(keys("b"), { layout = "" }) } })
		local layouts = {}
		for _, row in pairs(batch.layouts) do layouts[#layouts + 1] = row.layout .. ":" .. row.count end
		helpers.assert_eq(table.concat(layouts, ","), "ergopti:1")
	end)

	it("bins a keystroke into the hour its user lived", function()
		local batch = walk({ events_typing = {
			typing(keys("a"), { ts = "2026-11-05 22:47:00.000", utc_offset_min = "60" }),
		} })
		local hours = {}
		for _, row in pairs(batch.hourly) do hours[#hours + 1] = row.hour end
		helpers.assert_eq(table.concat(hours, ","), "23")
		local slots = {}
		for _, row in pairs(batch.hourly_min5) do slots[#slots + 1] = row.slot end
		helpers.assert_eq(table.concat(slots, ","), "23:45")
	end)
end)

helpers.describe("Older rows without a recorded offset", function()
	local function logged(body)
		local saved, lines = Logger.info, {}
		Logger.info = function(tag, format, ...) lines[#lines + 1] = tag .. " " .. string.format(format, ...) end
		local ok, reason = pcall(body)
		Logger.info = saved
		assert(ok, reason)
		return lines
	end

	it("says how many Linux rows were read with this device's offset", function()
		local offset = LocalTime.offset_at(os.time(), require("core.timing.host_zone"))
		local raw = { events_typing = { typing(keys("a")), typing(keys("b"), { utc_offset_min = "0" }) },
			events_app_switch = { { ts = "2026-11-05 09:00:00", prev_app = "A", duration_ms = 1 } } }
		local lines = logged(function() walk(raw, "linux") end)
		helpers.assert_eq(table.concat(lines, "|"), "keystats.ledger_rebuild 2 row(s) of Linux device " .. DEVICE
			.. string.format(" predate the UTC offset column; read with this device's offset (%+d min).", offset))
		local one = logged(function() walk({ events_typing = { typing(keys("a")) } }, "linux") end)
		helpers.assert_true(one[1]:find("1 row(s)", 1, true) ~= nil)
		helpers.assert_eq(#logged(function() walk(raw, "darwin") end), 0)
		helpers.assert_eq(#logged(function() walk({}, "linux") end), 0)
	end)
end)

local function system(action, meta, fields)
	local row = { ts = "2026-11-05 12:00:00.000", date = "2026-11-05", action = action,
		metadata_json = type(meta) == "string" and meta or (meta and Json.encode(meta)) or "" }
	for key, value in pairs(fields or {}) do row[key] = value end
	return row
end

local function day(rows, date)
	return walk({ events_system = rows }).system_day[date or "2026-11-05"]
end

local function summary(row)
	local parts = {}
	for _, key in ipairs({ "wifi_changes", "space_switches", "audio_muted_ms", "locked_ms", "sleep_ms", "awake_ms",
		"passive_count", "night_wake_count" }) do parts[#parts + 1] = key .. "=" .. tostring(row[key]) end
	return table.concat(parts, " ")
end

helpers.describe("System, window and network rows", function()
	it("starts a day at zero for a row that counts nothing", function()
		helpers.assert_eq(summary(day({ system("boot", "not json") })),
			"wifi_changes=0 space_switches=0 audio_muted_ms=0 locked_ms=0 sleep_ms=0 awake_ms=0 passive_count=0 "
			.. "night_wake_count=0")
		helpers.assert_eq(day({ system("boot") }).date, "2026-11-05")
	end)

	it("adds each system row to its own total", function()
		local row = day({
			system("wifi_change"), system("wifi_change"),
			system("space_change"), system("space_change"),
			system("passive_period", { kind = "sleep", duration_ms = 1 }),
			system("passive_period", { kind = "sleep", duration_ms = 2 }),
			system("passive_period", { kind = "lock", duration_ms = 4 }),
			system("passive_period", { kind = "awake", duration_ms = 8 }),
			system("passive_period", { kind = "awake", duration_ms = 16 }),
			system("passive_period", { kind = "other", duration_ms = 32 }),
			system("passive_period", { kind = "sleep" }),
			system("unlock", { duration_ms = 64 }), system("unlock"),
			system("wake", { duration_ms = 128 }), system("wake"),
		})
		helpers.assert_eq(summary(row), "wifi_changes=2 space_switches=2 audio_muted_ms=0 locked_ms=68 sleep_ms=131 "
			.. "awake_ms=24 passive_count=7 night_wake_count=0")
	end)

	it("counts the wakes of the night, by the hour lived", function()
		local row = day({
			system("wake", nil, { ts = "2026-11-05 03:10:00.000" }),
			system("wake", nil, { ts = "2026-11-05 03:20:00.000" }),
			system("wake", nil, { ts = "2026-11-05 13:00:00.000" }),
		})
		helpers.assert_eq(row.night_wake_count, 2)
		local quiet = day({ system("boot", { duration_ms = 5 }, { ts = "2026-11-05 03:10:00.000" }) })
		helpers.assert_eq(quiet.sleep_ms .. "/" .. quiet.night_wake_count, "0/0", "an unknown action is no wake")
	end)

	it("adds the suggestion counts of a manifest row to their application's day", function()
		local function increment(meta) return system("manifest_increment", meta) end
		local batch = walk({ events_typing = { typing(keys("ab")) }, events_system = {
			increment({ stat = "hs_suggested", app = "Safari", amount = 3 }),
			increment({ stat = "hs_suggested", app = "Safari", amount = "2" }),
			increment({ stat = "llm_suggested", app = "Safari" }),
			increment({ stat = "chars", app = "Safari", amount = 100 }),
			increment({ stat = "llm_suggested", app = 7, amount = "x" }),
			system("other", { stat = "hs_suggested", app = "Safari" }),
		} })
		local row = batch.app_day["2026-11-05\1Safari"]
		helpers.assert_eq(row.chars, 2)
		helpers.assert_eq(row.hs_suggested, 5)
		helpers.assert_eq(row.llm_suggested, 1)
		local unknown = batch.app_day["2026-11-05\1Unknown"]
		helpers.assert_eq(unknown.llm_suggested, 1)
		helpers.assert_eq(unknown.app, "Unknown")
		helpers.assert_eq(unknown.date, "2026-11-05")
	end)

	it("dates a row without a usable date column by the time lived", function()
		local rows = { events_system = {}, events_network = {} }
		for index, date in ipairs({ "", "2026-1-09", "x2026-11-09", "2026-11-09x" }) do
			rows.events_system[index] = system("wifi_change", nil,
				{ date = date, ts = "2026-11-05 23:30:00.000", utc_offset_min = "60" })
			rows.events_network[index] = { date = date, ts = "2026-11-07 23:30:00.000", utc_offset_min = "60",
				kind = "network_change", meta_json = '{"connection_state":"connected","prev_connection_state":"disconnected"}' }
		end
		local batch = walk(rows)
		helpers.assert_eq(batch.system_day["2026-11-06"].wifi_changes, 4)
		helpers.assert_eq(batch.system_day["2026-11-08"].wifi_changes, 4)
	end)
end)

helpers.describe("System, window and network rows, continued", function()
	it("counts a network row only when it is a readable change of network", function()
		local function network(kind, meta, date)
			return { date = date or "2026-11-05", ts = "2026-11-05 10:00:00.000", kind = kind, meta_json = meta }
		end
		local change = '{"connection_state":"disconnected","prev_connection_state":"connected"}'
		local batch = walk({ events_network = {
			network("internet_up", change), network("network_change", "{"), network("network_change", "7"),
			network("network_change", ""), network("network_change", change, "2026-11-03"),
		} })
		helpers.assert_nil(batch.system_day["2026-11-05"])
		helpers.assert_eq(batch.system_day["2026-11-03"].wifi_changes, 1)
	end)

	it("credits the time spent in the application and window left", function()
		local batch = walk({
			events_app_switch = {
				{ ts = "2026-11-05 09:00:00.000", prev_app = "Safari", next_app = "Mail", duration_ms = 100 },
				{ ts = "2026-11-05 09:01:00.000", prev_app = "Safari", next_app = "", duration_ms = "x" },
				{ ts = "2026-11-05 09:02:00.000", prev_app = "", next_app = "Mail", duration_ms = 7 },
			},
			events_window_switch = {
				{ ts = "2026-11-05 09:00:00.000", app = "Safari", prev_title = "Docs", duration_ms = 40 },
				{ ts = "2026-11-05 09:00:01.000", app = "Safari", prev_title = "Docs", duration_ms = "x" },
				{ ts = "2026-11-05 09:00:02.000", app = "", prev_title = "Docs", duration_ms = 3 },
			},
		})
		helpers.assert_eq(batch.app_time["2026-11-05\1Safari"].ms, 100)
		local apps = 0
		for _ in pairs(batch.app_time) do apps = apps + 1 end
		helpers.assert_eq(apps, 1, "a switch from no application credits none")
		local switches = {}
		for _, row in pairs(batch.switches_to) do switches[#switches + 1] = row.app_to .. ":" .. row.count end
		helpers.assert_eq(table.concat(switches, ","), "Mail:1")
		local titles = {}
		for _, row in pairs(batch.titles) do titles[#titles + 1] = row.app .. ":" .. row.ms end
		table.sort(titles)
		helpers.assert_eq(table.concat(titles, ","), "Safari:40,Unknown:3")
	end)
end)

helpers.describe("The script that replaces a device's statistics", function()
	it("deletes every derived table of that device and no other table", function()
		local _, sql, unread = rendered({})
		helpers.assert_eq(sql, "DELETE FROM agg_app_day WHERE device_id='other''device';\n"
			.. "DELETE FROM ngram_chars WHERE device_id='other''device';")
		helpers.assert_eq(unread, 0)
		helpers.assert_eq(#Rebuild.derived_tables(SCHEMA), 2)
		helpers.assert_eq(Rebuild.derived_tables("CREATE TABLE IF NOT EXISTS agg_one (")[1], "agg_one")
		local ok, why = pcall(Rebuild.derived_tables, "CREATE TABLE IF NOT EXISTS devices (")
		helpers.assert_eq(ok, false)
		helpers.assert_true(why:find("names no derived table", 1, true) ~= nil, why)
	end)

	it("asks the writer for every family of rows the walk filled", function()
		local events = keys("the then ")
		events[#events + 1] = { "[BS]", 100, {} }
		events[#events + 1] = { "a", 100, {} }
		local asked, sql = rendered({
			events_typing = { typing(events) },
			events_app_switch = { { ts = "2026-11-05 09:00:00.000", prev_app = "Safari", next_app = "Mail",
				duration_ms = 100 },
				{ ts = "2026-11-05 09:00:00.000", prev_app = "Code", duration_ms = 9 } },
			events_window_switch = { { ts = "2026-11-05 09:00:00.000", app = "Safari", prev_title = "Docs",
				duration_ms = 4 } },
			events_system = { { ts = "2026-11-05 12:00:00.000", date = "2026-11-05", action = "wake", metadata_json = "" } },
		})
		local kinds = {}
		for kind in pairs(asked) do kinds[#kinds + 1] = kind end
		table.sort(kinds)
		helpers.assert_eq(table.concat(kinds, " "), "app_bucket app_day burst chars_class ergo errors hourly hourly_min5 "
			.. "layout ngrams session switch_to system_day title")
		for _, kind in ipairs(kinds) do helpers.assert_true(sql:find("-- " .. kind, 1, true) ~= nil, kind) end
		local days = {}
		for _, call in ipairs(asked.app_day) do
			days[#days + 1] = call[1] .. "/" .. call[2] .. "/" .. tostring(call[3].app_time_ms) .. "/" .. tostring(call[3].chars)
		end
		table.sort(days)
		helpers.assert_eq(table.concat(days, " "), "2026-11-05/Code/9/nil 2026-11-05/Safari/100/11")
		for _, call in ipairs(asked.ngrams) do
			helpers.assert_eq(call[1], "2026-11-05")
			helpers.assert_eq(call[2], "Safari")
			helpers.assert_true(next(call[3]) ~= nil and call[4]:match("^ngram_") ~= nil)
		end
		helpers.assert_eq(asked.title[1][1].title, "Docs")
		helpers.assert_eq(asked.switch_to[1][1].app_to, "Mail")
		helpers.assert_eq(asked.system_day[1][1].date, "2026-11-05")
	end)

	it("adds the time of an application to the one already on its day", function()
		local batch_day = rendered({
			events_system = { { ts = "2026-11-05 12:00:00.000", date = "2026-11-05", action = "manifest_increment",
				metadata_json = '{"stat":"hs_suggested","app":"Safari"}' } },
			events_app_switch = { { ts = "2026-11-05 09:00:00.000", prev_app = "Safari", duration_ms = 5 } },
		}).app_day
		helpers.assert_eq(#batch_day, 1)
		helpers.assert_eq(batch_day[1][3].app_time_ms, 5)
		helpers.assert_eq(batch_day[1][3].hs_suggested, 1)
	end)

	it("leaves out a statement the writer had nothing for", function()
		local rows = { events_typing = { typing(keys("ab")) } }
		for _, nothing in ipairs({ false, "" }) do
			local _, sql = rendered(rows, nil, function(kind)
				if kind == "app_day" then return "-- day" end
				return nothing or nil
			end)
			helpers.assert_eq(sql, "DELETE FROM agg_app_day WHERE device_id='other''device';\n"
				.. "DELETE FROM ngram_chars WHERE device_id='other''device';\n-- day")
		end
	end)
end)
