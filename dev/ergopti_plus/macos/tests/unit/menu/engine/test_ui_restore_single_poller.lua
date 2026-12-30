--- tests/unit/menu/engine/test_ui_restore_single_poller.lua

--- ==============================================================================
--- MODULE: One Poller Per Held Reload
--- DESCRIPTION:
--- A running reload can leave both a poller and a one-shot for the reload it
--- queued. When a window opens before the one-shot fires, the poller already
--- waits for it: a second one took its place in the module's state, so stop()
--- released one and the other ticked every second for the rest of the session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.core.ui_restore_recorder_mut")

helpers.describe("ui_restore: a one-shot delivered while a poller is live", function()
	--- Leaves a poller and a one-shot live for one queued reload, then delivers
	--- the one-shot under a newly opened window.
	local function deliver_under_window(ui, world, ran)
		ui.defer_reload(function()
			world.editor_open = true
			ui.defer_reload(function() ran[#ran + 1] = "held" end)
			world.editor_open = false
		end)
		helpers.assert_eq({ #world.after, #world.every }, { 1, 1 })
		world.editor_open = true
		world.fire(world.after[1])
	end

	helpers.it("(ui-restore-single-poller) leaves the reload to that poller", function()
		Recorder.run(function(ui, world)
			local ran = {}
			deliver_under_window(ui, world, ran)
			helpers.assert_eq(#world.every, 1, "the live poller already serves the reload")
			world.editor_open = false
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, { "held" })
		end)
	end)

	helpers.it("(ui-restore-single-poller) leaves no timer running after stop", function()
		Recorder.run(function(ui, world)
			deliver_under_window(ui, world, {})
			helpers.assert_eq(ui.stop(), true)
			for index, entry in ipairs(world.every) do
				helpers.assert_nil(entry.handle.timer, "poller " .. index .. " still ticks")
			end
		end)
	end)
end)
