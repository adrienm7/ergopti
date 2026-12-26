--- tests/unit/metrics/engine/log_manager/test_ledger_a_entries.lua

--- ==============================================================================
--- MODULE: Ledger Waiting Entry Tests
--- DESCRIPTION:
--- What typed input hands to the journal, that nothing waiting is lost or written
--- twice, and which calls are refused.
---
--- FEATURES & RATIONALE:
--- 1. A dropped or repeated entry is a wrong count the user cannot repair.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged

--- Fires every armed timer, including those a firing arms.
local function fire(world)
	local index = 1
	while index <= #world.timers and index <= 20 do
		local handle = world.timers[index]
		if handle.timer then handle.timer = nil; handle.callback() end
		index = index + 1
	end
end

local function recorded(body)
	with_manager(body, function(world) World.record_logs(world) end)
end

local function keys(world)
	local list = {}
	for index, entry in ipairs(world.appended) do list[index] = entry.key or entry.type end
	return list
end

local function press(fields)
	local row = { capture = "c1", device = "7", keycode = 4, app = "A", timestamp = "2026-03-04 10:00:00.000" }
	for key, value in pairs(fields or {}) do row[key] = value end
	return row
end





-- ============================
-- ============================
-- ======= 1/ The Queue =======
-- ============================
-- ============================

helpers.describe("entries accepted after the queue was emptied", function()
	helpers.it("are written too, none of them twice", function()
		recorded(function(manager, world)
			manager.log_shortcut("a", "A")
			fire(world)
			manager.log_shortcut("b", "A")
			manager.log_shortcut("c", "A")
			fire(world)
			helpers.assert_eq(keys(world), { "a", "b", "c" })
			helpers.assert_nil(logged(world, "Deferred keystats drain failed"))
		end)
	end)

	helpers.it("include a deferred entry, written without waiting for another", function()
		recorded(function(manager, world)
			manager.defer_entry_builder(function() return { type = "shortcut", key = "alone" } end)
			fire(world)
			helpers.assert_eq(keys(world), { "alone" })
		end)
	end)

	helpers.it("are built once, even when the disk refuses the first write", function()
		recorded(function(manager, world)
			local builds = 0
			manager.defer_entry_builder(function()
				builds = builds + 1
				return { type = "shortcut", key = "kept" }
			end)
			world.disk_full = true
			manager.ingest_once()
			helpers.assert_true(logged(world, "Cannot append deferred keystats entries") ~= nil)
			world.disk_full = false
			fire(world)
			helpers.assert_eq({ builds, keys(world) }, { 1, { "kept" } })
		end)
	end)

	helpers.it("keep one drain timer while a fired one is not yet released", function()
		recorded(function(manager, world)
			world.disk_full = true
			manager.log_shortcut("a", "A")
			world.timers[1].callback()
			manager.log_shortcut("b", "A")
			helpers.assert_eq(#world.timers, 1)
		end)
	end)
end)

helpers.describe("a waiting entry that cannot be written", function()
	for _, case in ipairs({
		{ "raises", function() error("builder exploded") end, "builder exploded" },
		{ "returns no table", function() return 7 end, "builder returned an invalid snapshot" },
	}) do
		helpers.it("say why when a builder " .. case[1], function()
			recorded(function(manager, world)
				manager.defer_entry_builder(case[2])
				manager.ingest_once()
				local line = logged(world, "Cannot prepare deferred keystats entry")
				helpers.assert_true(line ~= nil and line:find(case[3], 1, true) ~= nil, tostring(line))
				helpers.assert_nil(logged(world, "Deferred keystats drain failed"))
				helpers.assert_eq(#world.appended, 0)
			end)
		end)
	end

	helpers.it("say that the journal receipt does not match them", function()
		recorded(function(manager, world)
			manager.log_shortcut("a", "A")
			package.loaded["metrics.engine.journal.rotation"].pending_entries = function() return { {} } end
			fire(world)
			helpers.assert_true(logged(world, "keystats journal receipt is not the FIFO head") ~= nil)
			helpers.assert_eq(#world.appended, 0)
		end)
	end)

	helpers.it("say when no drain can be scheduled, and stay accepted", function()
		recorded(function(manager, world)
			package.loaded["core.events.timer_scheduler"].after = function()
				return { committed = false }, false
			end
			helpers.assert_eq(manager.append_log({ type = "shortcut", key = "a" }), true)
			helpers.assert_true(logged(world, "error Cannot schedule deferred keystats drain") ~= nil)
		end)
	end)

	for _, case in ipairs({ { "defer_entry_builder", 1 }, { "defer_typing_builder", "x" } }) do
		helpers.it("name the refused call " .. case[1], function()
			recorded(function(manager, world)
				helpers.assert_eq(manager[case[1]](case[2]), false)
				helpers.assert_true(logged(world, "error " .. case[1] .. "(): builder must be a function") ~= nil)
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Typed Content =======
-- ================================
-- ================================

helpers.describe("the typing entry of a flush", function()
	helpers.it("measures only known delays and keeps one mark per kind of change", function()
		recorded(function(manager, world, state)
			state.buffer_events = { { "a" }, { "b", 100 } }
			state.rich_chunks = { { type = "correction", text = "x" }, { type = "correction", text = "y" } }
			state.mouse_distance_px = nil
			state.last_time = 123
			manager.flush_buffer()
			helpers.assert_eq(state.last_time, 0)
			fire(world)
			local entry = world.appended[1]
			local wpm = require("metrics.engine.metrics").compute_wpm_from_events(2, 100)
			helpers.assert_eq({ entry.wpm, entry.rich_text, entry.mouse_distance_px },
				{ tonumber(string.format("%.1f", wpm)), "<correction><del>xy</del></correction>", 0 })
		end)
	end)

	helpers.it("records nothing for an empty shortcut key", function()
		recorded(function(manager, world)
			manager.log_shortcut("", "A")
			fire(world)
			helpers.assert_eq(#world.appended, 0)
		end)
	end)

	helpers.it("refuses a clipboard row whose metadata is not a table", function()
		recorded(function(manager, world)
			for _, meta in ipairs({ "clipboard words", false }) do
				local ok, failure = pcall(manager.log_clipboard_event, "paste_burst", "A", meta)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find("not an events_clipboard row: paste_burst", 1, true) ~= nil,
					tostring(failure))
			end
			fire(world)
			helpers.assert_eq(#world.appended, 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Physical Keys =======
-- ================================
-- ================================

helpers.describe("a physical key row", function()
	helpers.it("is counted for the key with code zero", function()
		recorded(function(manager, world)
			world.capture = "c1"
			helpers.assert_eq(manager.log_physical_press(press({ keycode = 0 })), true)
			fire(world)
			helpers.assert_eq(world.appended[1].keycode, 0)
		end)
	end)

	for _, case in ipairs({
		{ "Invalid physical press", setmetatable(press(), {}) },
		{ "Missing physical capture", press({ capture = "" }) },
		{ "Invalid physical device", press({ device = "07" }) },
		{ "Invalid physical decimal identifier", press({ device = "99999999999999999999" }) },
		{ "Invalid physical keycode", press({ keycode = -1 }) },
		{ "Missing original physical application", press({ app = "" }) },
	}) do
		helpers.it("is refused with '" .. case[1] .. "'", function()
			recorded(function(manager, world)
				world.capture = "c1"
				local ok, failure = pcall(manager.log_physical_press, case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find(case[1], 1, true) ~= nil, tostring(failure))
				fire(world)
				helpers.assert_eq(#world.appended, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ "Invalid original physical media timestamp", { timestamp = "yesterday", device = "7" } },
		{ "Invalid physical decimal identifier", { timestamp = "2026-03-04 10:00:00.000", device = "0" } },
	}) do
		helpers.it("of a media key is refused with '" .. case[1] .. "'", function()
			recorded(function(manager)
				local ok, failure = pcall(manager.log_physical_media, "physical_media_press", case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find(case[1], 1, true) ~= nil, tostring(failure))
			end)
		end)
	end

	helpers.it("of a media key is ignored once the sink is stopped", function()
		recorded(function(manager)
			manager.stop()
			helpers.assert_eq(manager.log_physical_media("physical_media_press", {}), false)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ What Readers Ask =======
-- ===================================
-- ===================================

helpers.describe("the module's answers to readers", function()
	helpers.it("gives the store revision the reader reports", function()
		recorded(function(manager)
			package.loaded["metrics.engine.reader.export"].get_db_rev = function() return 41 end
			helpers.assert_eq(manager.get_db_rev(), 41)
		end)
	end)

	helpers.it("refuses a listener that cannot be called", function()
		recorded(function(manager)
			local ok, failure = pcall(manager.on_ingest_done, "later")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("on_ingest_done requires a callback", 1, true) ~= nil)
		end)
	end)
end)
