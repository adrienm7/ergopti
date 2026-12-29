--- tests/unit/gestures/engine/config/test_manager_switch_overtaken.lua

--- ==============================================================================
--- MODULE: Gesture Master Switch Overtaken
--- DESCRIPTION:
--- A gesture scope started from inside one of the master switch's own callbacks
--- settles the switch and then holds the clicks itself: the switch that was
--- overtaken must not release what the newer scope holds. A file that cannot be
--- read is never taken for a restored one.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local WRITER = "core.text.engine.toml_codec.writer"
local SCOPE = "gestures.engine.scope"
local HOLDS = "gestures.engine.click_hold"

--- A scope participant that takes the click fence and has not yet finalized,
--- as one waiting for the other participants of a composed scope.
local function holding_scope(seen)
	return { new = function(options)
		return {
			apply = function()
				seen.finalize = options.gestures.capture_scope_click_retirement()
				return true
			end,
			release = function() end,
			pending = function() return false end,
			retry_restore = function() return true end,
		}
	end }
end

--- A writer over one in-memory document whose next `at` callback starts a scope.
local function document(seen)
	local file = { content = "old", publish = "accept", source = { status = "ok", content = "old" } }
	function file.overtake(point)
		if file.at ~= point then return end
		file.at = nil
		seen.scope = seen.manager.apply_scope("recommended")
	end
	return {
		read_classified = function()
			if file.unreadable then error("unreadable") end
			file.overtake("read")
			return file.content, "ok"
		end,
		prepare_batch = function()
			file.overtake("prepare")
			if file.publish == "unprepared" then return false end
			return true, nil, "new", file.source
		end,
		batch_write = function()
			file.overtake("write")
			if file.publish == "refuse" then return false, "disk full" end
			file.content = "new"
			if file.publish == "lost" then error("lost acknowledgment") end
			return true
		end,
	}, file
end

--- Runs a body over a persisted manager that is on and reading.
--- @param body function body(manager, file, seen, logs)
local function switched_on(body)
	local seen = { toggles = {} }
	local double, file = document(seen)
	local holds = {
		toggle = function(button, slot) seen.toggles[#seen.toggles + 1] = button .. ":" .. slot; return true end,
		retire_binding = function() end,
		release_all = function() return true end,
		capture_retirement = function() return function() end end,
		capture_binding_retirement = function() return function() end end,
	}
	Fixture.with_manager({ init = { persist = true, config_path = "/nowhere/config.toml" },
		stubs = { [WRITER] = double, [SCOPE] = holding_scope(seen), [HOLDS] = { new = function() return holds end } } },
		function(manager, logs)
			seen.manager = manager
			manager.start_reading = function()
				file.overtake("start")
				manager._test_begin_reading({})
				return true
			end
			helpers.assert_eq(manager.enable(), true)
			body(manager, file, seen, logs)
		end)
end

--- The newer scope still owns the clicks: no gesture takes a hold under it.
local function assert_still_held(manager, seen)
	helpers.assert_eq(seen.scope, true, "the newer scope ran")
	helpers.assert_true(seen.finalize ~= nil, "the newer scope took the clicks")
	helpers.assert_nil(manager.capture_scope_click_retirement())
	helpers.assert_eq(manager.execute_action("left_click_toggle", "tap_2"), false)
	helpers.assert_eq(seen.toggles, {})
end

helpers.describe("gestures: a master switch overtaken by a newer scope leaves its clicks held", function()
	for _, case in ipairs({
		{ name = "while the change is prepared", at = "prepare", publish = "unprepared", answer = false },
		{ name = "while the change is written", at = "write", publish = "accept", answer = true },
		{ name = "while the file is checked after a lost write", at = "read", publish = "lost", answer = true },
		{ name = "while the reader restarts after a refused write", at = "start", publish = "refuse", answer = false },
	}) do
		helpers.it(case.name, function()
			switched_on(function(manager, file, seen)
				file.at, file.publish = case.at, case.publish
				helpers.assert_eq(manager.set_enabled(false), case.answer)
				assert_still_held(manager, seen)
			end)
		end)
	end
end)

helpers.describe("gestures: a master switch whose file cannot be read", function()
	helpers.it("stays pending even when the writer named no source state", function()
		switched_on(function(manager, file, _, logs)
			file.publish, file.unreadable, file.source = "lost", true, {}
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_true(Fixture.logged(logs, "error", "runtime rollback remains pending"))
			helpers.assert_eq(Fixture.logged(logs, "error", "previous runtime was restored"), false)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
		end)
	end)
end)
