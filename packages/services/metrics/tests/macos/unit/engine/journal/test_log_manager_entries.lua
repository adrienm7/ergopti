--- tests/unit/metrics/engine/journal/test_log_manager_entries.lua

--- ==============================================================================
--- MODULE: Journal Entry Content Tests
--- DESCRIPTION:
--- What each logging call and each typing flush hands to the journal, and what a
--- refused disk or a failing builder leaves waiting.
---
--- FEATURES & RATIONALE:
--- 1. Entries are read at the journal port after the coalescing timer fires.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

--- Fires every timer armed so far, including those a firing arms.
local function fire(world)
	local index = 1
	while index <= #world.timers and index <= 20 do
		local handle = world.timers[index]
		if handle.timer then handle.timer = nil; handle.callback() end
		index = index + 1
	end
end

local function fire_once(world)
	local handle = world.timers[#world.timers]
	handle.timer = nil
	handle.callback()
end





-- ====================================
-- ====================================
-- ======= 1/ Logging Calls ===========
-- ====================================
-- ====================================

helpers.describe("journal entries of the logging calls", function()
	helpers.it("records each call with its own action and fields", function()
		with_manager(function(manager, world)
			manager.log_app_switch("A", "B", 5, "when")
			manager.log_modifier_press(56, "A")
			manager.log_modifier_hold(56, "A", 7)
			manager.log_karabiner_press(57, "A")
			manager.log_karabiner_release(57, "A", 8)
			manager.log_passive_period("sleep", 9)
			manager.tag_awake_focus("A", 10)
			manager.log_focus_first_key("A", 11)
			manager.increment_manifest_stat("A", "copies", "3")
			manager.increment_manifest_stat("A", "copies")
			manager.log_system_event("wake", { detail = "d" })
			manager.log_system_event("lock")
			fire(world)
			local function system(action, fields)
				fields.type, fields.action = "system_event", action
				return fields
			end
			helpers.assert_eq(world.appended, {
				{ type = "app_switch", prev_app = "A", next_app = "B", duration_ms = 5, timestamp = "when" },
				system("modifier_press", { keycode = 56, app = "A" }),
				system("modifier_hold", { keycode = 56, app = "A", hold_ms = 7 }),
				system("karabiner_press", { keycode = 57, app = "A" }),
				system("karabiner_release", { keycode = 57, app = "A", hold_ms = 8 }),
				system("passive_period", { kind = "sleep", duration_ms = 9 }),
				system("awake_focus", { app = "A", duration_ms = 10 }),
				system("focus_first_key", { app = "A", latency_ms = 11 }),
				system("manifest_increment", { app = "A", stat = "copies", amount = 3 }),
				system("manifest_increment", { app = "A", stat = "copies", amount = 1 }),
				system("wake", { detail = "d" }),
				system("lock", {}),
			})
		end)
	end)

	helpers.it("names an unknown application for shortcuts and clipboard rows", function()
		with_manager(function(manager, world)
			manager.log_shortcut("cmd+c", "A")
			manager.log_shortcut("cmd+v", "")
			manager.log_shortcut("cmd+x", 3)
			manager.log_shortcut(nil, "A")
			manager.log_shortcut(4, "A")
			manager.log_clipboard_event("paste_burst", "", { count = 5, window_ms = 10, text = "secret" })
			manager.log_clipboard_event("paste_burst", "A", { count = 6 })
			fire(world)
			helpers.assert_eq(world.appended, {
				{ type = "shortcut", key = "cmd+c", app = "A" },
				{ type = "shortcut", key = "cmd+v", app = "Unknown" },
				{ type = "shortcut", key = "cmd+x", app = "Unknown" },
				{ type = "paste_burst", app = "Unknown", count = 5, window_ms = 10 },
				{ type = "paste_burst", app = "A", count = 6 },
			})
			helpers.assert_eq(pcall(manager.log_clipboard_event, "unknown_kind", "A", {}), false)
		end)
	end)

end)

helpers.describe("journal entries of the physical rows", function()
	helpers.it("admits physical rows of the captured session only", function()
		with_manager(function(manager, world)
			local function press(capture)
				return { capture = capture, device = "7", keycode = 4, app = "A",
					timestamp = "2026-03-04 10:00:00.000" }
			end
			world.capture = "c1"
			helpers.assert_eq(manager.log_physical_press(press("c0")), false)
			helpers.assert_eq(manager.log_physical_press(press("c1")), true)
			local release = press("c1")
			release.hold_ms = 12
			helpers.assert_eq(manager.log_physical_release(release), true)
			release.capture = "c0"
			helpers.assert_eq(manager.log_physical_release(release), false)
			for _, field in ipairs({ "capture", "app", "timestamp", "keycode", "device" }) do
				local broken = press("c1")
				broken[field] = field == "keycode" and 1.5 or ""
				helpers.assert_eq(pcall(manager.log_physical_press, broken), false, field)
			end
			fire(world)
			helpers.assert_eq({ world.appended[1].action, world.appended[2].action, world.appended[2].hold_ms,
				#world.appended }, { "physical_press", "physical_release", 12, 2 })
			manager.stop()
			helpers.assert_eq(manager.log_physical_press(press("c1")), false, "a stopped sink admits nothing")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Typing Flush ========
-- ================================
-- ================================

helpers.describe("typing entry of a flush", function()
	helpers.it("carries the text, its formatted copy and the captured context", function()
		with_manager(function(manager, world, state)
			state.buffer_events = { { "a", 100 }, { "b", 140, {} }, { "c", 999999, { s = true } } }
			state.buffer_text = "abc"
			state.rich_chunks = { { type = "text", text = "a" }, { type = "text", text = "b" },
				{ type = "correction", text = "x" }, { type = "hotstring", text = "c" } }
			state.buffer_started_epoch = 1600000000.5
			state.session_mouse_clicks, state.session_mouse_scrolls, state.mouse_distance_px = 2, 3, 4.9
			state.session_win_title, state.session_url, state.session_field_role = "T", "U", "R"
			state.session_layout, state.session_document_path = "L", "D"
			state.is_fullscreen, state.in_meeting, state.current_session_pause = true, true, 50
			state.current_battery_level, state.current_audio_volume = 60, 70
			helpers.assert_eq(manager.flush_buffer(), true)
			helpers.assert_eq({ #state.buffer_events, state.buffer_text, #state.rich_chunks, state.last_time,
				state.session_mouse_clicks, state.session_mouse_scrolls, state.mouse_distance_px,
				state.last_flush_time }, { 0, "", 0, 0, 0, 0, 0, 5000 })
			helpers.assert_nil(state.buffer_started_epoch)
			fire(world)
			local entry = world.appended[1]
			helpers.assert_eq(entry.rich_text,
				'ab<correction><del>x</del></correction><autocomplete type="hotstring">c</autocomplete>')
			helpers.assert_eq({ entry.type, entry.text, entry.app, entry.title, entry.url, entry.field_role,
				entry.layout, entry.document_path }, { "typing", "abc", "Editor", "T", "U", "R", "L", "D" })
			helpers.assert_eq({ entry.is_fullscreen, entry.in_meeting, entry.mouse_clicks, entry.mouse_scrolls,
				entry.mouse_distance_px, entry.pause_before_ms, entry.battery_level, entry.audio_volume },
				{ true, true, 2, 3, 4, 50, 60, 70 })
			helpers.assert_eq(entry.timestamp,
				require("metrics.engine.journal.timestamp").format_epoch(1600000000.5))
			local expected = require("metrics.engine.metrics").compute_wpm_from_events(2, 240)
			helpers.assert_eq(entry.wpm, tonumber(string.format("%.1f", expected)))
			helpers.assert_eq(#entry.events, 3)
		end)
	end)

	for _, only in ipairs({ "session_mouse_clicks", "session_mouse_scrolls", "mouse_distance_px" }) do
		helpers.it("keeps a flush holding only " .. only, function()
			with_manager(function(manager, world, state)
				state[only] = 1
				helpers.assert_eq(manager.defer_flush_buffer(), true)
				fire(world)
				helpers.assert_eq(#world.appended, 1)
				helpers.assert_eq(world.appended[1].timestamp,
					require("metrics.engine.journal.timestamp").format_epoch(world.now))
			end)
		end)
	end

	helpers.it("writes nothing and arms nothing when there is nothing to flush", function()
		with_manager(function(manager, world, state)
			state.mouse_distance_px = nil
			helpers.assert_nil(manager.flush_buffer())
			helpers.assert_eq(manager.defer_flush_buffer(), true)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Waiting Entries ========
-- ===================================
-- ===================================

helpers.describe("entries waiting for the journal", function()
	helpers.it("keeps every entry, in order, until the disk accepts them", function()
		with_manager(function(manager, world)
			world.disk_full = true
			manager.log_shortcut("a", "A")
			manager.log_shortcut("b", "A")
			fire_once(world)
			helpers.assert_eq(#world.appended, 0)
			helpers.assert_eq(world.timers[#world.timers].delay, 0.1, "a refused drain is tried again soon")
			world.disk_full = false
			fire(world)
			helpers.assert_eq({ world.appended[1].key, world.appended[2].key, #world.appended }, { "a", "b", 2 })
		end)
	end)

	helpers.it("holds the rows while the vault is being asked", function()
		with_manager(function(manager, world)
			world.vault_waiting = true
			manager.log_shortcut("a", "A")
			fire_once(world)
			helpers.assert_eq(#world.appended, 0)
			world.vault_waiting = false
			fire(world)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)

	helpers.it("writes what precedes a failing builder and keeps the rest behind it", function()
		with_manager(function(manager, world)
			local healthy = false
			manager.log_shortcut("a", "A")
			helpers.assert_eq(manager.defer_entry_builder(function()
				if not healthy then return "not a table" end
				return { type = "shortcut", key = "built" }
			end), true)
			manager.log_shortcut("c", "A")
			fire_once(world)
			helpers.assert_eq({ #world.appended, world.appended[1].key }, { 1, "a" })
			healthy = true
			fire(world)
			helpers.assert_eq({ world.appended[2].key, world.appended[3].key, #world.appended },
				{ "built", "c", 3 })
		end)
	end)

	helpers.it("builds a deferred typing entry from the context at call time", function()
		with_manager(function(manager, world, state)
			local answers = { {}, { buffer_events = {} }, "raise",
				{ buffer_events = {}, rich_chunks = {}, buffer_text = 5 } }
			helpers.assert_eq(manager.defer_typing_builder(function()
				local answer = table.remove(answers, 1)
				if answer == "raise" then error("builder failed") end
				return answer
			end), true)
			state.session_app_name = "Later"
			fire(world)
			helpers.assert_eq(#world.appended, 1)
			helpers.assert_eq({ world.appended[1].app, world.appended[1].text }, { "Editor", "" })
		end)
	end)

	helpers.it("refuses a builder that is not a function, and every call before init", function()
		with_manager(function(manager, world)
			helpers.assert_eq(manager.defer_entry_builder("x"), false)
			helpers.assert_eq(manager.defer_typing_builder(nil), false)
			helpers.assert_eq(#world.timers, 0)
		end)
		helpers.with_stub_scope({ "metrics.engine.journal.log_manager" }, function()
			local manager = helpers.load_with_stubs("metrics.engine.journal.log_manager")
			for _, name in ipairs({ "defer_entry_builder", "defer_typing_builder", "defer_flush_buffer",
				"log_physical_press", "log_physical_release", "log_physical_media", "day_rollover",
				"ensure_ingest_running" }) do
				helpers.assert_eq(manager[name](function() return {} end), false, name)
			end
		end)
	end)
end)
