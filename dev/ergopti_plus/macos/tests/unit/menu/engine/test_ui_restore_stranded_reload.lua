--- tests/unit/menu/engine/test_ui_restore_stranded_reload.lua

--- ==============================================================================
--- MODULE: Queued Reloads Survive Timer Cleanup Debt
--- DESCRIPTION:
--- A reload requested by a running reload waits for a timer. When the timer that
--- delivered the outer reload cannot be stopped, no new one takes its place: the
--- queued reload used to stay pending with nothing left to run it, and every later
--- request under an open window joined it. It runs at once instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.core.ui_restore_recorder_mut")

--- A reload callback that notes its name when it runs.
local function reload(ran, name)
	return function() ran[#ran + 1] = name end
end

--- Refuses every native stop.
local function refuse() return false end

helpers.describe("ui_restore: a reload queued behind a timer that cannot be stopped", function()
	helpers.it("(ui-restore-stranded-reload) runs when the delivered one-shot is still held", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.on_cancel = refuse
			ui.defer_reload(function()
				ui.defer_reload(function()
					ran[#ran + 1] = "inner"
					helpers.assert_eq(ui.defer_reload(reload(ran, "last")), true)
				end)
			end)
			world.fire(world.after[1], true)
			helpers.assert_eq(ran, { "inner", "last" }, "the accepted reload must run")

			world.editor_open = true
			helpers.assert_eq(ui.defer_reload(reload(ran, "held")), true)
			helpers.assert_eq(#world.every, 1, "a later request must get its own poller")
			world.editor_open = false
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, { "inner", "last", "held" })
		end)
	end)

	helpers.it("(ui-restore-stranded-reload) names that path when the queued reload raises", function()
		Recorder.run(function(ui, world)
			world.on_cancel = refuse
			ui.defer_reload(function()
				ui.defer_reload(function()
					ui.defer_reload(function() error("reload refused", 0) end)
				end)
			end)
			world.fire(world.after[1], true)
			helpers.assert_eq(#world.log, 3)
			Recorder.assert_traceback_line(world.log[3],
				"error ui_restore: defer_reload dispatch cleanup-debt fallback error: reload refused\n")
		end)
	end)
end)
