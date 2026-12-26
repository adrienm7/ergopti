--- tests/unit/metrics/engine/journal/test_sqlite_writer_stored_rows.lua

--- ==============================================================================
--- MODULE: Stored Event Rows Tests
--- DESCRIPTION:
--- What a journal entry becomes in the database: the statements the writer
--- builds are applied to the shared schema and read back row by row.
---
--- FEATURES & RATIONALE:
--- 1. The real schema and a real SQLite (the command line tool) judge the rows;
---    a host without the tool skips these cases.
--- 2. The cipher is a reversible stand-in: what matters is which column it gets.
--- ==============================================================================

local helpers = require("tests.helpers")

local HAS_SQLITE = (function()
	local status = os.execute("command -v sqlite3 >/dev/null 2>&1")
	return status == true or status == 0
end)()

local STAMP = "2026-03-04 10:00:00.250"
local DEVICE = "00000000-0000-4000-8000-000000000001"

--- Loads a writer with a stand-in cipher.
local function with_writer(body)
	helpers.with_stub_scope({ "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher",
		"core.logger.engine.logger" }, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		local cipher = { vault = false, refuse = false }
		function cipher.is_enabled() return cipher.vault end
		function cipher.is_sealing() return cipher.vault end
		function cipher.encrypt(_, _, text)
			if not cipher.vault then return text end
			if cipher.refuse then return nil end
			return "sealed:" .. #text
		end
		package.loaded["metrics.engine.privacy.text_cipher"] = cipher
		local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer")
		writer.init({ paths = { sqlite_path = "/virtual/db.sqlite" }, device_obj = {}, device_id = DEVICE })
		body(writer, cipher)
	end)
end

--- Applies the statements to a fresh schema and returns the rows of one table.
local function stored(statements, table_name)
	local schema = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/schema.sql"), "rb"))
	local db, script = os.tmpname(), os.tmpname()
	local handle = assert(io.open(script, "wb"))
	handle:write(".output /dev/null\n", schema:read("a"), "\n.output stdout\n", table.concat(statements, "\n"),
		"\n.mode json\nSELECT * FROM " .. table_name .. " ORDER BY id;\n")
	schema:close()
	handle:close()
	local pipe = assert(io.popen("sqlite3 -bail '" .. db .. "' < '" .. script .. "' 2>&1"))
	local output = pipe:read("a")
	pipe:close()
	os.remove(script)
	os.remove(db)
	if output == "" then return {} end
	return require("hs.json").decode(output)
end

--- Builds every entry and returns all statements.
local function build(writer, entries)
	local all = {}
	for _, entry in ipairs(entries) do
		entry.timestamp = entry.timestamp or STAMP
		for _, statement in ipairs(writer.build_inserts(entry)) do all[#all + 1] = statement end
	end
	return all
end

--- One case that needs the command line tool.
local function case(name, body)
	helpers.it(name, function()
		if not HAS_SQLITE then return end
		with_writer(body)
	end)
end





-- ==============================
-- ==============================
-- ======= 1/ Typing Rows =======
-- ==============================
-- ==============================

helpers.describe("stored typing rows", function()
	case("keeps every count, flag and measure of a typed burst", function(writer)
		local rows = stored(build(writer, { {
			type = "typing", app = "Editor", title = "Draft", url = "u", field_role = "r", layout = "l",
			document_path = "d", is_fullscreen = true, in_meeting = true, mouse_clicks = 2, mouse_scrolls = 3,
			mouse_distance_px = 4, pause_before_ms = 5, battery_level = 6, audio_volume = 7, wpm = 8,
			text = "abc", rich_text = "<b>abc</b>", events = { { "a", 1 } },
		} }), "events_typing")
		local row = rows[1]
		helpers.assert_eq({ row.device_id, row.id, row.date, row.app }, { DEVICE, 1, "2026-03-04", "Editor" })
		helpers.assert_eq({ row.title, row.url, row.field_role, row.layout, row.document_path },
			{ "Draft", "u", "r", "l", "d" })
		helpers.assert_eq({ row.is_fullscreen, row.in_meeting, row.mouse_clicks, row.mouse_scrolls,
			row.mouse_distance_px, row.pause_before_ms, row.battery_level }, { 1, 1, 2, 3, 4, 5, 6 })
		helpers.assert_eq({ row.audio_volume, row.wpm }, { 7, 8 })
		helpers.assert_eq({ row.text, row.rich_text, row.events_json }, { "abc", "<b>abc</b>", '[["a",1]]' })
		local utc, offset = require("metrics.engine.local_time").from_local(STAMP, require("core.timing.host_zone"))
		helpers.assert_eq({ row.ts, row.utc_offset_min }, { utc, offset })
	end)

	case("stores a burst with nothing filled in as zeros and an unknown app", function(writer)
		local row = stored(build(writer, { { type = "typing" } }), "events_typing")[1]
		helpers.assert_eq({ row.app, row.text, row.events_json }, { "Unknown", "", "{}" })
		helpers.assert_eq({ row.is_fullscreen, row.in_meeting, row.mouse_clicks, row.mouse_scrolls,
			row.mouse_distance_px }, { 0, 0, 0, 0, 0 })
		helpers.assert_nil(row.title ~= nil and row.title or nil)
	end)

	case("writes no readable or formatted text while a vault seals", function(writer, cipher)
		cipher.vault = true
		local statements = build(writer, { { type = "typing", text = "secret", rich_text = "secret",
			events = { { "s", 1 } }, mouse_clicks = 9 } })
		helpers.assert_nil(statements[1]:find("secret", 1, true))
		local row = stored(statements, "events_typing")[1]
		helpers.assert_eq({ row.text, row.events_json, row.mouse_clicks }, { "sealed:6", "sealed:9", 9 })
		helpers.assert_nil(type(row.rich_text) == "string" and row.rich_text or nil)
	end)

	case("keeps the counts and no text when the text cannot be sealed", function(writer, cipher)
		cipher.vault, cipher.refuse = true, true
		local statements = build(writer, { { type = "typing", text = "secret", mouse_clicks = 9 } })
		helpers.assert_nil(statements[1]:find("secret", 1, true))
		local row = stored(statements, "events_typing")[1]
		helpers.assert_eq({ row.text, row.events_json, row.mouse_clicks }, { "", "", 9 })
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Other Events =======
-- ===============================
-- ===============================

helpers.describe("stored event rows", function()
	case("keeps the names and durations of application and window changes", function(writer)
		local statements = build(writer, {
			{ type = "app_switch", prev_app = "A", next_app = "B", duration_ms = 12 },
			{ type = "app_switch" },
			{ type = "window_switch", app = "A", prev_title = "p", next_title = "n", duration_ms = 13 },
			{ type = "shortcut", app = "A", key = "cmd+c" },
			{ type = "shortcut" },
		})
		local apps = stored(statements, "events_app_switch")
		helpers.assert_eq({ apps[1].prev_app, apps[1].next_app, apps[1].duration_ms }, { "A", "B", 12 })
		helpers.assert_eq(apps[2].duration_ms, 0)
		local window = stored(statements, "events_window_switch")[1]
		helpers.assert_eq({ window.app, window.prev_title, window.next_title, window.duration_ms },
			{ "A", "p", "n", 13 })
		local keys = stored(statements, "events_shortcut")
		helpers.assert_eq({ keys[1].app, keys[1].key, keys[2].app, keys[2].key }, { "A", "cmd+c", "Unknown", "" })
	end)

	case("files system events under their action, without repeating it", function(writer)
		local rows = stored(build(writer, {
			{ type = "system_event", action = "wake", detail = "d" },
			{ type = "system_event" },
			{ type = "llm_generation_failed", model = "m" },
			{ type = "sys_autocorrect", word = "w" },
		}), "events_system")
		local json = require("hs.json")
		helpers.assert_eq({ rows[1].action, rows[2].action, rows[3].action, rows[4].action },
			{ "wake", "unknown", "llm_generation_failed", "sys_autocorrect" })
		helpers.assert_eq(json.decode(rows[1].metadata_json), { detail = "d" })
		helpers.assert_eq(json.decode(rows[3].metadata_json), { model = "m" })
		helpers.assert_eq({ rows[1].id, rows[4].id }, { 1, 4 })
	end)

	case("keeps each replacement with its outcome", function(writer)
		local entries = {}
		for _, kind in ipairs({ "hotstring", "hotstring_suggested", "hotstring_dismissed" }) do
			entries[#entries + 1] = { type = kind, app = "A", trigger = "t", replacement = "r", h_type = "h",
				net_saved_chars = 3 }
		end
		local rows = stored(build(writer, entries), "events_hotstring")
		helpers.assert_eq({ rows[1].kind, rows[2].kind, rows[3].kind }, { "fired", "suggested", "dismissed" })
		helpers.assert_eq({ rows[1].trigger, rows[1].replacement, rows[1].h_type, rows[1].net_saved_chars },
			{ "t", "r", "h", 3 })
	end)

	case("keeps every field of an assistant event", function(writer)
		local entries = {}
		for _, kind in ipairs({ "llm_generation", "llm_suggested", "llm_dismissed", "llm_accepted" }) do
			entries[#entries + 1] = { type = kind, app = "A", context = "c", prediction = "p",
				predictions = { "p1" }, all_predictions = { "p2" }, chosen_index = 1, deletes = 2,
				deleted_text = "x", net_saved_chars = 3, count = 4, prompt_tokens = 5, completion_tokens = 6,
				total_tokens = 11, est_cost_usd = 0.5 }
		end
		local rows = stored(build(writer, entries), "events_llm")
		helpers.assert_eq({ rows[1].kind, rows[2].kind, rows[3].kind, rows[4].kind },
			{ "generation", "suggested", "dismissed", "accepted" })
		local row = rows[1]
		helpers.assert_eq({ row.context, row.prediction, row.predictions_json, row.all_predictions_json },
			{ "c", "p", '["p1"]', '["p2"]' })
		helpers.assert_eq({ row.chosen_index, row.deletes, row.deleted_text, row.net_saved_chars, row.count,
			row.prompt_tokens, row.completion_tokens, row.total_tokens, row.est_cost_usd },
			{ 1, 2, "x", 3, 4, 5, 6, 11, 0.5 })
	end)

end)

helpers.describe("stored rows of sessions, triggers and system topics", function()
	case("keeps session boundaries and their duration", function(writer)
		local entries = {}
		for _, kind in ipairs({ "session_start", "session_end", "idle_start", "idle_end" }) do
			entries[#entries + 1] = { type = kind, duration_ms = 21 }
		end
		local rows = stored(build(writer, entries), "events_session")
		helpers.assert_eq({ rows[1].kind, rows[2].kind, rows[3].kind, rows[4].kind },
			{ "session_start", "session_end", "idle_start", "idle_end" })
		helpers.assert_eq(rows[2].duration_ms, 21)
	end)

	case("files trigger and clipboard events with their kind and metadata only", function(writer)
		local statements = build(writer, {
			{ type = "roi_snapshot", app = "A", n = 1 }, { type = "new_trigger_candidate", n = 2 },
			{ type = "trigger_halflife", n = 3 }, { type = "clipboard_copy", app = "A", n = 4 },
		})
		local json = require("hs.json")
		local roi = stored(statements, "events_roi")
		helpers.assert_eq({ roi[1].kind, roi[2].kind, roi[3].kind, roi[1].app, roi[2].app },
			{ "roi_snapshot", "new_trigger_candidate", "trigger_halflife", "A", "Unknown" })
		helpers.assert_eq(json.decode(roi[1].meta_json), { n = 1 })
		local clip = stored(statements, "events_clipboard")[1]
		helpers.assert_eq({ clip.kind, clip.app, json.decode(clip.meta_json) }, { "clipboard_copy", "A", { n = 4 } })
	end)

	case("files window, capture and connectivity events under their own table", function(writer)
		local statements = build(writer, {
			{ type = "window_resize", app = "A", new_w = 1 }, { type = "screen_recording_start", exe = "obs" },
			{ type = "vpn_connected", adapter = "vpn" },
		})
		local json = require("hs.json")
		for _, expected in ipairs({
			{ "events_window_topo", "window_resize", "A", { new_w = 1 } },
			{ "events_av", "screen_recording_start", "Unknown", { exe = "obs" } },
			{ "events_network", "vpn_connected", "Unknown", { adapter = "vpn" } },
		}) do
			local row = stored(statements, expected[1])[1]
			helpers.assert_eq({ row.kind, row.app, json.decode(row.meta_json) }, { expected[2], expected[3], expected[4] })
		end
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Admission ===========
-- ================================
-- ================================

helpers.describe("stored row admission", function()
	helpers.it("never writes a readable network name, hashed or not", function()
		for _, digest in ipairs({ "d1g3st", false }) do
			helpers.with_stub_scope({ "core.crypto.crypto" }, function()
				package.loaded["core.crypto.crypto"] = { sha256 = function() return digest or nil end }
				with_writer(function(writer)
					local sql = build(writer, { { type = "system_event", action = "wifi_change", ssid = "HomeNet" } })[1]
					helpers.assert_nil(sql:find("HomeNet", 1, true))
					helpers.assert_eq(sql:find("d1g3st", 1, true) ~= nil, digest ~= false)
				end)
			end)
		end
	end)

	helpers.it("numbers events in order and ignores a counter that is not a number", function()
		with_writer(function(writer)
			writer.set_next_event_id(40)
			writer.set_next_event_id("7")
			helpers.assert_eq(writer.get_next_event_id(), 40)
			local sql = build(writer, { { type = "shortcut" }, { type = "shortcut" } })
			helpers.assert_true(sql[1]:find("', 40, ", 1, true) ~= nil, sql[1])
			helpers.assert_true(sql[2]:find("', 41, ", 1, true) ~= nil, sql[2])
			helpers.assert_eq(writer.get_next_event_id(), 42)
			helpers.assert_eq(writer.build_inserts({ type = "unheard_of", timestamp = STAMP }), {})
			helpers.assert_eq(writer.get_next_event_id(), 42, "a discarded entry takes no id")
		end)
	end)

	helpers.it("dates a row whose time names no instant with the present", function()
		with_writer(function(writer)
			for _, stamp in ipairs({ 12, "yesterday", "x 2026-03-04 10:00:00" }) do
				local entry = { type = "shortcut", timestamp = stamp }
				writer.build_inserts(entry)
				helpers.assert_eq(entry.timestamp:sub(1, 10), os.date("%Y-%m-%d"))
			end
			local entry = { type = "shortcut", timestamp = "2026-03-04T10:00:00" }
			writer.build_inserts(entry)
			helpers.assert_eq(entry.timestamp, "2026-03-04T10:00:00", "a valid time is kept")
		end)
	end)
end)
