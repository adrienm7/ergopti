--- tests/unit/hotstrings/engine/expander/eventtap/test_selftest_scratch_window_typing.lua

--- ==============================================================================
--- MODULE: The Field Run's Scratch Window Is a Typing Destination (regression)
--- DESCRIPTION:
--- keymap.utils classifies every Hammerspoon window as ignored, so the keymap
--- passes keys through there untouched. The field run's scratch window is a
--- Hammerspoon window, and its hotstring check typed a trigger that never
--- expanded (field run 2026-10-31, hotstring_expanded=not_expanded). Only the
--- published scratch window is a destination, and only while it is published.
--- The engine's windows are known by the process, not by the name « Hammerspoon »:
--- macOS names a process after its bundle, which carries the application's name.
--- ==============================================================================

local helpers = require("tests.helpers")
local APP_NAME = require("core.text._generated.identifiers").app.name

package.loaded["core.logger.engine.logger"] = nil
helpers.load_with_stubs("core.logger.engine.logger")

local SCRATCH_ID, CONSOLE_ID = 3466, 12

--- Focuses one Hammerspoon window.
--- @param state table { window_id, name|nil, pid|nil }.
local function install_hammerspoon_focus(state)
	local function watcher()
		return { start = function(self) return self end, stop = function(self) return self end }
	end
	hs.application.watcher.new = watcher
	local app = { pid = function() return state.pid or 77295 end, name = function() return state.name or "Hammerspoon" end,
		newWatcher = watcher }
	hs.window.focusedWindow = function()
		return {
			id = function() return state.window_id end,
			application = function() return app end,
			title = function() return "Ergopti field run" end,
			newWatcher = watcher,
		}
	end
end

--- Runs every zero-delay timer, as the runloop would.
local function drain_immediate_timers()
	for _ = 1, 32 do
		local pending = {}
		for _, timer in ipairs(hs.timer.__timers or {}) do
			if timer.running and timer.delay == 0 then pending[#pending + 1] = timer end
		end
		if #pending == 0 then return end
		for _, timer in ipairs(pending) do
			if timer.running then timer:fire() end
		end
	end
	error("immediate timer queue did not settle", 0)
end

helpers.describe("layouts.engine.utils: the field run's scratch window (selftest-scratch-window-typing)", function()
	helpers.it("types hotstrings in the published scratch window only, while it is published", function()
		package.loaded["diagnostics.engine.field_run.selftest"] = nil
		package.loaded["hotstrings.engine.expander.utils"] = nil
		local Selftest = require("diagnostics.engine.field_run.selftest")
		local KU = helpers.load_with_stubs("hotstrings.engine.expander.utils")
		local state = { window_id = SCRATCH_ID }
		install_hammerspoon_focus(state)
		KU.start_ignored_win_tracking({}, {})
		KU.prewarm_ignored_win_watchers({}, {})
		helpers.assert_eq(KU.is_ignored_window({}, {}), true, "an unpublished Hammerspoon window is ignored")

		local generation = Selftest.publish(SCRATCH_ID)
		helpers.assert_nil(KU.is_ignored_window({}, {}), "a publication invalidates the cached answer")
		drain_immediate_timers()
		helpers.assert_eq(KU.is_ignored_window({}, {}), false, "the published scratch window takes typing")

		state.window_id = CONSOLE_ID
		KU.prewarm_ignored_win_watchers({}, {})
		helpers.assert_eq(KU.is_ignored_window({}, {}), true, "every other Hammerspoon window stays ignored")

		state.window_id = SCRATCH_ID
		KU.prewarm_ignored_win_watchers({}, {})
		helpers.assert_eq(KU.is_ignored_window({}, {}), false)
		Selftest.retract(generation)
		helpers.assert_nil(KU.is_ignored_window({}, {}), "a retraction invalidates the cached answer")
		drain_immediate_timers()
		helpers.assert_eq(KU.is_ignored_window({}, {}), true, "a retracted scratch window is ignored again")
		KU.stop()
	end)

	helpers.it("knows the engine by its process whatever name macOS gives it, and never another application", function()
		package.loaded["diagnostics.engine.field_run.selftest"] = nil
		package.loaded["hotstrings.engine.expander.utils"] = nil
		-- Another case's double of the adapter must not answer for this process.
		package.loaded["platform.focus.window_manager"] = nil
		local Selftest = require("diagnostics.engine.field_run.selftest")
		local KU = helpers.load_with_stubs("hotstrings.engine.expander.utils", { processInfo = { processID = 4242 } })
		for _, name in ipairs({ APP_NAME, APP_NAME .. "Engine", "Hammerspoon" }) do
			local state = { window_id = CONSOLE_ID, name = name, pid = 4242 }
			install_hammerspoon_focus(state)
			KU.start_ignored_win_tracking({}, {})
			KU.prewarm_ignored_win_watchers({}, {})
			helpers.assert_eq(KU.is_ignored_window({}, {}), true, name .. " is this process: its windows are ignored")
			local generation = Selftest.publish(CONSOLE_ID)
			KU.prewarm_ignored_win_watchers({}, {})
			helpers.assert_eq(KU.is_ignored_window({}, {}), false, name .. "'s published scratch window takes typing")
			Selftest.retract(generation)
			KU.stop()
		end
		local state = { window_id = CONSOLE_ID, name = "Notes", pid = 5151 }
		install_hammerspoon_focus(state)
		KU.start_ignored_win_tracking({}, {})
		KU.prewarm_ignored_win_watchers({}, {})
		helpers.assert_eq(KU.is_ignored_window({}, {}), false, "another application's window takes typing")
		KU.stop()
	end)
end)
