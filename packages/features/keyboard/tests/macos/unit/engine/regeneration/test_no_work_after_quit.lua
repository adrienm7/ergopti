--- tests/unit/keyboard/engine/regeneration/test_no_work_after_quit.lua

--- ==============================================================================
--- MODULE: No Work After A Quit
--- DESCRIPTION:
--- A quit accepted inside the startup or inside a
--- regeneration must leave no refresh, no wizard, no build and no lease behind,
--- and every caller of a regeneration must be answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

--- Starts a second bridge that a quit reaches inside its watcher start.
local function with_early_quit(body)
	Fixture.with_remap(nil, function(_, calls, ports)
		package.loaded["keyboard.engine"] = nil
		local remap = require("keyboard.engine")
		local caffeinate, on_event = package.loaded["hs.caffeinate.watcher"], nil
		caffeinate.new = function(callback)
			on_event = callback
			return { start = function(self) return self end, stop = function() return true end }
		end
		ports.watchers.start_input_source_watcher = function() return remap.revoke("quit") end
		body(remap, function() on_event(caffeinate.systemDidWake) end, calls, ports)
	end)
end

--- Runs one action inside the next pause query only.
local function during_next_query(ports, action)
	ports.shortcuts.is_paused = function()
		ports.shortcuts.is_paused = function() return false end
		action()
		return false
	end
end

helpers.describe("a bridge that a quit reached while it started", function()
	helpers.it("binds no shortcut after a wake", function()
		with_early_quit(function(remap, wake, calls, ports)
			remap.init({ expand_path = function(path) return path end })
			local seen = Fixture.watch_rebinds(ports)
			wake()
			local timers = Fixture.layout_timers(calls)
			for _, timer in ipairs(timers) do timer:fire() end
			helpers.assert_eq(seen.rebinds, 0)
		end)
	end)

	helpers.it("schedules no first-run wizard", function()
		with_early_quit(function(remap, _, calls)
			local before = #calls.adapter_timers
			remap.init({ expand_path = function(path) return path end })
			helpers.assert_eq(#calls.adapter_timers, before)
			helpers.assert_eq(calls.log_count("error", "First-run wizard"), 0, "nothing failed")
		end)
	end)
end)

helpers.describe("a quit after a startup that failed", function()
	helpers.it("is not refused behind an edit that startup left waiting", function()
		Fixture.with_remap({ guardian_status = "ready" }, function(_, _, ports)
			ports.lease.probe_guardian_status = function()
				return { terminate = function() return true end }
			end
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			ports.watchers.start_input_source_watcher = function()
				helpers.assert_eq(remap.clear_tap_hold_bindings(), true)
				return false
			end
			helpers.assert_eq(remap.init({ expand_path = function(path) return path end }), false)
			helpers.assert_eq(remap.revoke("quit"), true)
		end)
	end)
end)

helpers.describe("a regeneration that a quit reached", function()
	for _, recovery in ipairs({ false, true }) do
		helpers.it("builds nothing and starts no lease, recovery: " .. tostring(recovery), function()
			Fixture.with_remap(nil, function(remap, calls)
				local ending = false
				remap.set_virtual_keyboard_source(function()
					if ending then ending = false; helpers.assert_eq(remap.shutdown("quit"), true) end
					return "auto"
				end)
				Fixture.activate(remap, calls)
				local builds = #calls.builds
				if recovery then calls.fail_generation() end
				ending = true
				if recovery then calls.adapter_timers[#calls.adapter_timers]:fire() else remap.regenerate() end
				helpers.assert_eq(remap.is_running(), false)
				helpers.assert_eq(#calls.builds .. " builds, " .. #calls.start_callbacks .. " starts",
					builds .. " builds, 0 starts")
			end)
		end)
	end

	helpers.it("answers its caller", function()
		Fixture.with_remap({ guardian_status = "ready" }, function(remap, _, ports)
			local on_done, answers = Fixture.recorder()
			during_next_query(ports, function() remap.shutdown("quit") end)
			helpers.assert_eq(remap.regenerate(on_done), false)
			Fixture.assert_answered(answers, false, "shutdown-in-progress")
		end)
	end)

	helpers.it("asks the guardian nothing", function()
		Fixture.with_remap({ guardian_status = "ready" }, function(remap, calls, ports)
			local asked = calls.guardian_probe_calls
			during_next_query(ports, function() remap.revoke("quit") end)
			remap.regenerate()
			helpers.assert_eq(calls.guardian_probe_calls, asked)
		end)
	end)
end)
