--- tests/unit/menu/engine/test_ui_restore_refusal_reason.lua

--- ==============================================================================
--- MODULE: Readable Reason For A Timer That Was Not Armed
--- DESCRIPTION:
--- The scheduler answers a refused timer with its handle and false. The three
--- timers of the UI restore module logged that handle's address (« table:
--- 0x… ») where the line announces a reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.core.ui_restore_recorder_mut")

local PREFIX = "error ui_restore: "

--- The scheduler's answer to a timer it could not start.
local function not_armed() return { timer = {} }, false end

helpers.describe("ui_restore: the reason of a timer the scheduler refused", function()
	helpers.it("(ui-restore-refusal-reason) names the refusal of the poller", function()
		Recorder.run(function(ui, world)
			world.editor_open, world.on_every = true, not_armed
			ui.defer_reload(function() end)
			helpers.assert_eq(world.log[#world.log],
				PREFIX .. "Deferred-reload poller unavailable; firing the reload immediately: timer not armed.")
		end)
	end)

	helpers.it("(ui-restore-refusal-reason) names the refusal of the one-shot", function()
		Recorder.run(function(ui, world)
			world.on_after = not_armed
			ui.defer_reload(function() ui.defer_reload(function() end) end)
			helpers.assert_eq(world.log, {
				PREFIX .. "Re-entrant reload dispatch timer unavailable: timer not armed.",
			})
		end)
	end)

	helpers.it("(ui-restore-refusal-reason) names the refusal of a delayed restore", function()
		Recorder.run(function(ui, world)
			world.read, world.on_after = { true, { "hotstring_editor" } }, not_armed
			helpers.assert_eq(ui.restore(), false)
			helpers.assert_eq(world.log[#world.log], PREFIX
				.. "UI 'hotstring_editor' restore timer unavailable; reopening immediately: timer not armed.")
		end)
	end)
end)
