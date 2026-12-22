--- tests/unit/diagnostics/ui/test_report_shortcut.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut (macOS)
--- DESCRIPTION:
--- Replays the shared contract, then holds that Cmd+Shift+R is ours only while
--- the application is in front: a browser needs it for its own reload.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics_report_shortcut_contract")(helpers)

helpers.describe("macOS bug report shortcut (report-shortcut)", function()
	local REGISTRAR = "platform.input.hotkey_registrar"

	--- Runs a body over a recording registrar and a scripted front application.
	local function with_shortcut(front, body)
		local saved = package.loaded[REGISTRAR]
		local world = { bound = nil, binds = 0, reports = 0, clock = 0, stopped = false }
		package.loaded[REGISTRAR] = {
			bind = function(chord, callback)
				helpers.assert_eq(chord, "Cmd+Shift+R")
				world.binds, world.bound = world.binds + 1, callback
				return "handle"
			end,
			unbind = function(handle)
				helpers.assert_eq(handle, "handle")
				world.bound = nil
				return true
			end,
		}
		package.loaded["diagnostics.ui.report_shortcut"] = nil
		local Shortcut = require("diagnostics.ui.report_shortcut")
		local ok, err = pcall(function()
			helpers.assert_true(Shortcut.start(function() world.reports = world.reports + 1 end, {
				own_bundle = "fr.ergopti.test",
				watch = function(callback)
					world.activate = callback
					return { stop = function() world.stopped = true end }
				end,
				frontmost = function() return true, front end,
				now = function() return world.clock end,
				repeat_ms = 2000,
			}))
			body(world, Shortcut)
		end)
		package.loaded[REGISTRAR] = saved
		package.loaded["diagnostics.ui.report_shortcut"] = nil
		if not ok then error(err, 0) end
	end

	helpers.it("binds the hotkey only while our application is in front", function()
		with_shortcut("com.apple.Safari", function(world, Shortcut)
			helpers.assert_nil(world.bound, "Safari keeps its own Cmd+Shift+R")
			world.activate("fr.ergopti.test")
			helpers.assert_type(world.bound, "function")
			world.bound()
			helpers.assert_eq(world.reports, 1)
			world.activate("fr.ergopti.test")
			helpers.assert_eq(world.binds, 1, "a second activation binds nothing twice")
			world.activate("com.google.Chrome")
			helpers.assert_nil(world.bound, "the browser gets the chord back at once")
			world.activate("fr.ergopti.test")
			helpers.assert_true(Shortcut.stop())
			helpers.assert_nil(world.bound, "the shutdown leaves no hotkey behind")
			helpers.assert_true(world.stopped)
		end)
	end)

	helpers.it("works at once when a window of ours was restored in front", function()
		with_shortcut("fr.ergopti.test", function(world) helpers.assert_type(world.bound, "function") end)
	end)
end)
