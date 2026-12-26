--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_raw_rows.lua

--- ==============================================================================
--- MODULE: The Raw Rows The Writer Stores
--- DESCRIPTION:
--- Every raw event family written to a real database and read back column by
--- column: the values the caller gave, the ones the writer fills in when it
--- gave none, the refusal of a batch holding a row the schema would silently
--- drop, and the event ids shared by every family.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local Json = require("core.text.engine.json")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"

--- The named columns of every row of one table, "|"-joined, NULL spelled out.
local function rows(db, table_name, columns)
	local parts = {}
	for index, column in ipairs(columns) do parts[index] = "coalesce(quote(" .. column .. "), 'NULL')" end
	local out = {}
	for line in Store.sql(db, "SELECT " .. table.concat(parts, " || '|' || ") .. " FROM " .. table_name
		.. " ORDER BY id;"):gmatch("([^\n]*)\n") do out[#out + 1] = line end
	return out
end

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

--- The UTC time a filled-in stamp must lie between.
local function stamp_is_now(stamp, before)
	helpers.assert_true(stamp >= before and stamp <= os.date("!%Y-%m-%d %H:%M:%S"), "not a current UTC stamp: " .. stamp)
end

helpers.describe("metrics writer: typing rows", function()
	helpers.it("stores what the caller gave, byte for byte", function()
		with_writer(function(writer, db)
			local text = "l'été\r\nsecond\0line; DROP TABLE meta;\n.shell id"
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { {
				ts = TS, date = DAY, app = "kate", title = "o'brien", layout = "custom-layout", wpm = 72.5,
				mouse_clicks = 3, mouse_scrolls = 4, mouse_distance_px = 500, text = text,
				events_json = [==[[["a",0,{}]]]==],
			} }), true)
			helpers.assert_eq(Store.value(db, "SELECT hex(CAST(text AS BLOB)) FROM events_typing;"),
				(text:gsub(".", function(byte) return string.format("%02X", byte:byte()) end)))
			helpers.assert_eq(rows(db, "events_typing", { "device_id", "id", "ts", "date", "app", "title", "url",
				"field_role", "layout", "document_path", "is_fullscreen", "in_meeting", "mouse_clicks", "mouse_scrolls",
				"mouse_distance_px", "pause_before_ms", "battery_level", "audio_volume", "wpm", "rich_text", "events_json",
			}), { "'" .. DEVICE .. "'|1|'" .. TS .. "'|'" .. DAY .. "'|'kate'|'o''brien'|''|''|'custom-layout'|''|0|0|3|4|500|"
				.. "0|0|0.0|72.5|''|'[[\"a\",0,{}]]'" })
		end)
	end)

	helpers.it("fills in an unnamed application, no activity, an empty text and the current instant", function()
		with_writer(function(writer, db)
			local before, today = os.date("!%Y-%m-%d %H:%M:%S"), os.date("%Y-%m-%d")
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { {} }), true)
			helpers.assert_eq(rows(db, "events_typing", { "app", "title", "layout", "mouse_clicks", "mouse_scrolls",
				"mouse_distance_px", "wpm", "text", "events_json" }),
				{ "'unknown'|''|''|0|0|0|0.0|''|'[]'" })
			stamp_is_now(Store.value(db, "SELECT ts FROM events_typing;"), before)
			local date = Store.value(db, "SELECT date FROM events_typing;")
			helpers.assert_true(date == today or date == os.date("%Y-%m-%d"), date)
			-- KMD-1: the row records the offset of its own instant.
			helpers.assert_eq(Store.value(db, "SELECT typeof(utc_offset_min) FROM events_typing;"), "integer")
		end)
	end)

	helpers.it("gives ids that follow on across families and calls, from the cursor in meta", function()
		with_writer(function(writer, db)
			local row = { ts = TS, date = DAY, app = "a", key = "k", text = "t" }
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { row, row, row }), true)
			helpers.assert_eq(writer.insert_shortcut_events(DEVICE, { row, row }), true)
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { row }), true)
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_typing;"), "1,2,3,6")
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_shortcut;"), "4,5")
			helpers.assert_eq(Store.value(db, "SELECT value FROM meta WHERE key='linux_next_event_id';"), "7")
		end)
	end)

	for _, corrupt in ipairs({ "''", "'12abc'", "'-4'", "'0'", "'1.5'", "'9223372036854775807'", "CAST(X'3500' AS TEXT)" }) do
		helpers.it("stores nothing while the event cursor holds " .. corrupt, function()
			with_writer(function(writer, db)
				Store.sql(db, "INSERT OR REPLACE INTO meta VALUES ('linux_next_event_id', " .. corrupt .. ");")
				local answer
				local lines = Store.logged(function()
					answer = writer.insert_shortcut_events(DEVICE, { { ts = TS, date = DAY, app = "a", key = "k" } })
				end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_shortcut;"), "0")
				helpers.assert_eq(Store.count(lines, "error", "Event ID reservation was not acknowledged"), 1)
			end)
		end)
	end

	helpers.it("still gives the last ids the cursor can hold exactly, then refuses", function()
		with_writer(function(writer, db)
			Store.sql(db, "INSERT OR REPLACE INTO meta VALUES ('linux_next_event_id', '9007199254740989');")
			local row = { ts = TS, date = DAY, app = "a", key = "k" }
			helpers.assert_eq(writer.insert_shortcut_events(DEVICE, { row, row }), true)
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_shortcut;"),
				"9007199254740989,9007199254740990")
			helpers.assert_eq(writer.insert_shortcut_events(DEVICE, { row }), false)
		end)
	end)
end)

--- One family: the method, its table, the columns read back, a full event and
--- the row it gives, an empty event and the row the writer fills in (nil when
--- the family fills nothing).
local FAMILIES = {
	{ "insert_hotstring_events", "events_hotstring",
		{ "app", "kind", "trigger", "replacement", "h_type", "net_saved_chars" },
		{ app = "kate", kind = "suggested", trigger = "btw", replacement = "by the way", h_type = "user",
			net_saved_chars = 7.9 },
		"'kate'|'suggested'|'btw'|'by the way'|'user'|7",
		"'unknown'|'fired'|''|''|'unknown'|0" },
	{ "insert_shortcut_events", "events_shortcut", { "app", "key" },
		{ app = "kate", key = "ctrl+s" }, "'kate'|'ctrl+s'", "'unknown'|''" },
	{ "insert_app_switch_events", "events_app_switch", { "prev_app", "next_app", "duration_ms" },
		{ prev_app = "kate", next_app = "firefox", duration_ms = 1200.7 }, "'kate'|'firefox'|1200", "''|''|0" },
	{ "insert_window_switch_events", "events_window_switch", { "app", "prev_title", "next_title", "duration_ms" },
		{ app = "kate", prev_title = "a", next_title = "b", duration_ms = 5.9 }, "'kate'|'a'|'b'|5" },
	{ "insert_session_events", "events_session", { "kind", "duration_ms" },
		{ kind = "session_end", duration_ms = 61.8 }, "'session_end'|61" },
	{ "insert_system_events", "events_system", { "action", "metadata_json" },
		{ action = "lock", metadata = { k = 1 } }, [['lock'|'{"k":1}']] },
	{ "insert_network_events", "events_network", { "kind", "app", "meta_json" },
		{ kind = "wifi_change", app = "kate", meta = { k = 2 } }, [['wifi_change'|'kate'|'{"k":2}']] },
	{ "insert_clipboard_events", "events_clipboard", { "kind", "app", "meta_json" },
		{ kind = "paste_burst", app = "kate", meta = { count = 5 } }, [['paste_burst'|'kate'|'{"count":5}']] },
	{ "insert_window_topo_events", "events_window_topo", { "kind", "app", "meta_json" },
		{ kind = "window_move", app = "kate", meta = { to_x = 3 } }, [['window_move'|'kate'|'{"to_x":3}']] },
	{ "insert_av_events", "events_av", { "kind", "app", "meta_json" },
		{ kind = "screen_recording_end", app = "obs", meta = { exe = "obs" } },
		[['screen_recording_end'|'obs'|'{"exe":"obs"}']] },
}

helpers.describe("metrics writer: the other raw families", function()
	for _, family in ipairs(FAMILIES) do
		local method, table_name, columns, event, expected, filled = (unpack or table.unpack)(family)

		helpers.it(method .. " stores each event with its instant and offset", function()
			with_writer(function(writer, db)
				event.ts, event.date = TS, DAY
				helpers.assert_eq(writer[method](DEVICE, { event, event }), true)
				local all = { "device_id", "id", "ts", "date", "utc_offset_min" }
				for _, column in ipairs(columns) do all[#all + 1] = column end
				local offset = Store.value(db, "SELECT utc_offset_min FROM " .. table_name .. " LIMIT 1;")
				helpers.assert_true(tonumber(offset) ~= nil, "no offset recorded")
				local head = "|'" .. TS .. "'|'" .. DAY .. "'|" .. offset .. "|" .. expected
				helpers.assert_eq(rows(db, table_name, all),
					{ "'" .. DEVICE .. "'|1" .. head, "'" .. DEVICE .. "'|2" .. head })
			end)
		end)

		if filled then
			helpers.it(method .. " fills in what an empty event lacks", function()
				with_writer(function(writer, db)
					local before = os.date("!%Y-%m-%d %H:%M:%S")
					helpers.assert_eq(writer[method](DEVICE, { {} }), true)
					helpers.assert_eq(rows(db, table_name, columns), { filled })
					stamp_is_now(Store.value(db, "SELECT ts FROM " .. table_name .. ";"), before)
					helpers.assert_eq(Store.value(db, "SELECT length(date) FROM " .. table_name .. ";"), "10")
				end)
			end)
		end

		helpers.it(method .. " answers nothing to a batch of nothing and writes nothing", function()
			with_writer(function(writer, db)
				helpers.assert_nil(writer[method](DEVICE, {}))
				helpers.assert_nil(writer[method](DEVICE, nil))
				helpers.assert_nil(writer[method](DEVICE, "events"))
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM " .. table_name .. ";"), "0")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='linux_next_event_id';"), "0")
			end)
		end)

		helpers.it(method .. " answers nothing once the store is closed", function()
			with_writer(function(writer)
				writer.close_db()
				event.ts, event.date = TS, DAY
				helpers.assert_nil(writer[method](DEVICE, { event }))
			end)
		end)
	end

	helpers.it("answers nothing to an empty or closed typing or LLM batch", function()
		with_writer(function(writer)
			for _, method in ipairs({ "insert_typing_events", "insert_llm_events" }) do
				helpers.assert_nil(writer[method](DEVICE, {}), method)
				helpers.assert_nil(writer[method](DEVICE, "events"), method)
			end
			writer.close_db()
			helpers.assert_nil(writer.insert_typing_events(DEVICE, { {} }))
			helpers.assert_nil(writer.insert_llm_events(DEVICE, { { kind = "generation" } }))
		end)
	end)
end)

helpers.describe("metrics writer: a row the schema would drop without a word", function()
	local REFUSED = {
		{ "insert_session_events", "events_session", { kind = "coffee" }, "not an events_session kind" },
		{ "insert_llm_events", "events_llm", { kind = "thought" }, "not an events_llm kind" },
		{ "insert_system_events", "events_system", { action = "" }, "cannot be rendered" },
		{ "insert_network_events", "events_network", { kind = "" }, "cannot be rendered" },
		{ "insert_clipboard_events", "events_clipboard", { kind = "clipboard_cut", meta = {} }, "cannot be rendered" },
		{ "insert_clipboard_events", "events_clipboard", { kind = "clipboard_copy" }, "cannot be rendered" },
		{ "insert_window_topo_events", "events_window_topo", { kind = "teleport", meta = {} }, "cannot be rendered" },
		{ "insert_window_topo_events", "events_window_topo", { kind = "window_move" }, "cannot be rendered" },
		{ "insert_av_events", "events_av", { kind = "screen_recording_start" }, "cannot be rendered" },
		{ "insert_window_switch_events", "events_window_switch", {}, "cannot be rendered" },
	}
	for index, case in ipairs(REFUSED) do
		local method, table_name, bad, message = (unpack or table.unpack)(case)
		helpers.it(method .. " refuses the whole batch holding bad row " .. index, function()
			with_writer(function(writer, db)
				local good
				for _, family in ipairs(FAMILIES) do
					if family[1] == method then good = family[4] end
				end
				if method == "insert_llm_events" then good = { kind = "generation" } end
				good.ts, good.date = TS, DAY
				bad.ts, bad.date = TS, DAY
				local answer
				local lines = Store.logged(function() answer = writer[method](DEVICE, { good, bad }) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM " .. table_name .. ";"), "0")
				helpers.assert_true(Store.count(lines, "error", message) == 1, "the refusal is not named: " .. message)
			end)
		end)
	end
end)

helpers.describe("metrics writer: a row stamped with no instant", function()
	local METHODS = { { "insert_typing_events", {} }, { "insert_llm_events", { kind = "generation" } } }
	for _, family in ipairs(FAMILIES) do METHODS[#METHODS + 1] = { family[1], family[4] } end
	for _, case in ipairs(METHODS) do
		helpers.it(case[1] .. " refuses the batch and leaves it to the caller", function()
			with_writer(function(writer, db)
				local event = {}
				for key, value in pairs(case[2]) do event[key] = value end
				event.ts, event.date = "yesterday", DAY
				local answer
				local lines = Store.logged(function() answer = writer[case[1]](DEVICE, { event }) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.count(lines, "error", "cannot be rendered"), 1)
				helpers.assert_eq(Store.value(db, "SELECT coalesce(sum(1), 0) FROM events_typing;"), "0")
			end)
		end)

		helpers.it(case[1] .. " composes nothing when no id could be reserved", function()
			with_writer(function(writer, db)
				Store.sql(db, "INSERT OR REPLACE INTO meta VALUES ('linux_next_event_id', 'broken');")
				local event = {}
				for key, value in pairs(case[2]) do event[key] = value end
				event.ts, event.date = TS, DAY
				local answer
				local lines = Store.logged(function() answer = writer[case[1]](DEVICE, { event }) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.count(lines, "error", "reservation was not acknowledged"), 1)
				helpers.assert_eq(Store.count(lines, "error", ""), 1, "one cause, one line")
			end)
		end)
	end
end)

helpers.describe("metrics writer: LLM rows", function()
	local COLUMNS = { "kind", "app", "context", "predictions_json", "prediction", "all_predictions_json",
		"chosen_index", "deletes", "deleted_text", "net_saved_chars", "count", "prompt_tokens", "completion_tokens",
		"total_tokens", "est_cost_usd" }

	helpers.it("stores every reported value", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.insert_llm_events(DEVICE, { { ts = TS, date = DAY, app = "kate", kind = "accepted",
				context = "ctx", predictions = { "a", "b" }, prediction = "a", all_predictions = { "c" }, chosen_index = 1,
				deletes = 2, deleted_text = "xy", net_saved_chars = 3, count = 4, prompt_tokens = 5, completion_tokens = 6,
				total_tokens = 11, est_cost_usd = 0.25 } }), true)
			helpers.assert_eq(rows(db, "events_llm", COLUMNS),
				{ [['accepted'|'kate'|'ctx'|'["a","b"]'|'a'|'["c"]'|1|2|'xy'|3|4|5|6|11|0.25]] })
		end)
	end)

	helpers.it("leaves NULL what was not reported or is not a finite number", function()
		with_writer(function(writer, db)
			local before = os.date("!%Y-%m-%d %H:%M:%S")
			helpers.assert_eq(writer.insert_llm_events(DEVICE, {
				{ kind = "generation" },
				{ kind = "dismissed", context = 12, predictions = "a", prediction = false, chosen_index = "1",
					deletes = 0 / 0, net_saved_chars = math.huge, count = -math.huge, deleted_text = {} },
				{ kind = "generation", predictions = {}, chosen_index = 0 },
			}), true)
			local null = "|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL"
			local third = rows(db, "events_llm", COLUMNS)
			helpers.assert_eq(third[1], "'generation'|'unknown'" .. null)
			helpers.assert_eq(third[2], "'dismissed'|'unknown'" .. null)
			helpers.assert_eq(third[3], "'generation'|'unknown'|NULL|'[]'|NULL|NULL|0"
				.. "|NULL|NULL|NULL|NULL|NULL|NULL|NULL|NULL")
			stamp_is_now(Store.value(db, "SELECT ts FROM events_llm LIMIT 1;"), before)
			helpers.assert_eq(Store.value(db, "SELECT length(date) FROM events_llm LIMIT 1;"), "10")
		end)
	end)

	helpers.it("keeps an absent session duration and system detail NULL", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.insert_session_events(DEVICE, { { ts = TS, date = DAY, kind = "idle_start" } }), true)
			helpers.assert_eq(writer.insert_session_events(DEVICE, { { ts = TS, date = DAY, kind = "idle_end",
				duration_ms = "9" } }), true)
			helpers.assert_eq(writer.insert_system_events(DEVICE, { { ts = TS, date = DAY, action = "unlock",
				metadata = "text" } }), true)
			helpers.assert_eq(writer.insert_network_events(DEVICE, { { ts = TS, date = DAY, kind = "vpn" } }), true)
			helpers.assert_eq(rows(db, "events_session", { "duration_ms" }), { "NULL", "NULL" })
			helpers.assert_eq(rows(db, "events_system", { "metadata_json" }), { "NULL" })
			helpers.assert_eq(Json.decode(Store.value(db, "SELECT meta_json FROM events_network;")), {})
		end)
	end)
end)
