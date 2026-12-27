--- tests/unit/keyboard/engine/regeneration/test_quit_during_startup.lua

--- ==============================================================================
--- MODULE: A Quit That Arrives While The Bridge Starts
--- DESCRIPTION:
--- A quit accepted while the input-source watcher starts ends the lifecycle
--- before the wake watcher captures its epoch: a later wake then keeps a layout
--- change of the current epoch, which the shutdown request alone can refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

helpers.describe("a layout change kept after a quit during startup", function()
	helpers.it("is dropped by the settled lease, not run by its timer", function()
		Fixture.with_remap(nil, function(_, calls, ports)
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			local wake, wake_type = nil, 7
			package.loaded["hs.caffeinate.watcher"].new = function(callback)
				wake = callback
				return { start = function(self) return self end, stop = function() return true end }
			end
			ports.watchers.start_input_source_watcher = function()
				helpers.assert_eq(remap.revoke("quit"), true)
				return true
			end
			local seen = Fixture.watch_rebinds(ports)
			helpers.assert_eq(remap.init({ expand_path = function(path) return path end }), true)
			helpers.assert_eq(remap.is_running(), false, "the quit is under way")

			wake(wake_type)
			local timers = Fixture.layout_timers(calls)
			helpers.assert_eq(timers[#timers].delay, 0.5, "the wake armed its layout timer")
			helpers.assert_eq(remap.stop_lease(), true)
			timers[#timers]:fire()
			helpers.assert_eq(seen.rebinds, 0, "a quitting bridge binds no shortcut")
		end)
	end)
end)
