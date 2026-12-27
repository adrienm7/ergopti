--- tests/unit/keyboard/engine/regeneration/test_failed_startup_leftovers.lua

--- ==============================================================================
--- MODULE: What A Failed Startup Leaves Behind
--- DESCRIPTION:
--- The input-source watcher refuses to start after its own start already led to a
--- disable, a layout change or a lost lease. The bridge never runs: each of them
--- must end without acting, and none may wait for ever.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local World = require("tests.support.keyboard.enabled_state_world")
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder

local ONBOARDING = "keyboard.engine.runtime.onboarding"

--- Starts a second bridge whose input-source watcher acts, then refuses.
--- @param during function Runs inside the watcher's start; receives (remap, calls, on_change).
--- @param body function Runs once the start failed; receives (remap, calls, ports, installer).
local function with_failed_startup(during, body)
	Fixture.with_remap(nil, function(_, calls, ports)
		local installer = World.deferred_onboarding()
		local loaded = package.loaded[ONBOARDING]
		package.loaded[ONBOARDING] = installer
		local ok, err = xpcall(function()
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			ports.watchers.start_input_source_watcher = function(on_change)
				during(remap, calls, on_change)
				return false
			end
			helpers.assert_eq(remap.init({ expand_path = function(path) return path end }), false)
			calls.logs = {}
			body(remap, calls, ports, installer)
		end, debug.traceback)
		package.loaded[ONBOARDING] = loaded
		if not ok then error(err, 0) end
	end)
end

helpers.describe("a startup that failed", function()
	helpers.it("answers the disable that waited for the installer", function()
		local on_done, answers = recorder()
		with_failed_startup(function(remap) remap.set_enabled(false, on_done) end,
			function(_, calls, _, installer)
				helpers.assert_eq(#answers, 0)
				installer.settle(true)
				assert_answered(answers, false, "shutdown-in-progress")
				helpers.assert_eq(calls.log_count("warn"), 0, "an ended wait is not a new request")
			end)
	end)

	helpers.it("lets the layout timer end without asking anything", function()
		with_failed_startup(function(_, _, on_change) on_change("layout-b") end,
			function(_, calls, ports)
				local queries = 0
				ports.shortcuts.is_paused = function() queries = queries + 1; return false end
				local timers = Fixture.layout_timers(calls)
				helpers.assert_eq(timers[#timers]:fire(), true)
				helpers.assert_eq(queries, 0)
			end)
	end)

	helpers.it("lets the recovery timer end without touching the series", function()
		with_failed_startup(function(_, calls) calls.fail_generation() end,
			function(_, calls)
				local timer = calls.adapter_timers[#calls.adapter_timers]
				helpers.assert_eq(timer.delay, 1.0)
				helpers.assert_eq(timer:fire(), true)
				helpers.assert_eq(calls.log_count("debug", "Cancelled Karabiner lease auto-recovery"), 0)
			end)
	end)
end)
