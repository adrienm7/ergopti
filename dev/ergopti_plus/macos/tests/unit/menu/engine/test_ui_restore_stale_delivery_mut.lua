--- tests/unit/menu/engine/test_ui_restore_stale_delivery_mut.lua

--- ==============================================================================
--- MODULE: UI Restore Stale Deliveries
--- DESCRIPTION:
--- A poller or one-shot that lost its commitment, was replaced, or kept running
--- after its delivery never runs a later request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.core.ui_restore_recorder_mut")
local reload = require("tests.support.menu.ui_restore_world_mut").reload

helpers.describe("ui_restore: stale timer deliveries", function()
	helpers.it("ignores the ticks of a poller whose cancellation was refused", function()
		Recorder.run(function(ui, world)
			world.editor_open = true
			ui.defer_reload(function() end)
			world.on_cancel = function() return false end
			helpers.assert_eq(ui.stop(), false)
			local asked = #world.cancelled
			world.editor_open = false
			world.fire(world.every[1], true)
			helpers.assert_eq(#world.cancelled, asked, "a fenced tick asks for no cleanup")
		end)
	end)

	helpers.it("leaves a held request to the poller when a consumed one-shot repeats", function()
		Recorder.run(function(ui, world)
			local ran = {}
			ui.defer_reload(function() ui.defer_reload(reload(ran, "queued")) end)
			world.fire(world.after[1], true)
			world.editor_open = true
			ui.defer_reload(reload(ran, "held"))
			world.editor_open = false
			world.fire(world.after[1], true)
			helpers.assert_eq(ran, { "queued" })
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "queued", "held" })
		end)
	end)

	helpers.it("fences a superseded poller whose handle the next one reuses", function()
		Recorder.run(function(ui, world)
			local ran, shared = {}, { timer = {} }
			world.on_every = function() return shared, true end
			world.editor_open = true
			ui.defer_reload(reload(ran, "first"))
			world.editor_open = false
			world.every[1].callback()
			world.editor_open = true
			ui.defer_reload(reload(ran, "next"))
			helpers.assert_eq(#world.every, 2)
			world.editor_open = false
			world.every[1].callback()
			helpers.assert_eq(ran, { "first" }, "the superseded poller must not deliver the newer request")
			world.every[2].callback()
			helpers.assert_eq(ran, { "first", "next" })
		end)
	end)

end)

helpers.describe("ui_restore: one live poller per batch", function()
	helpers.it("keeps one poller when a request follows a one-shot delivery", function()
		Recorder.run(function(ui, world)
			local ran = {}
			-- The one-shot delivers the queued request while its poller still runs.
			ui.defer_reload(function()
				world.editor_open = true
				ui.defer_reload(reload(ran, "held"))
				world.editor_open = false
			end)
			world.fire(world.after[1])
			world.editor_open = true
			helpers.assert_eq(ui.defer_reload(reload(ran, "next")), true)
			helpers.assert_eq(#world.every, 1, "a second poller would leave the first one running for ever")
			world.editor_open = false
			world.every[1].callback()
			helpers.assert_eq(ran, { "held", "next" })
		end)
	end)

	helpers.it("runs nothing when the refused cleanup itself stopped the module", function()
		Recorder.run(function(ui, world)
			ui.defer_reload(function() ui.defer_reload(function() ui.defer_reload(function() end) end) end)
			local stopping = false
			world.on_cancel = function()
				if not stopping then
					stopping = true
					ui.stop()
				end
				return false
			end
			world.fire(world.after[1], true)
			helpers.assert_eq(world.log, {
				"error ui_restore: Deferred-reload dispatch cleanup failed; exact timer retained: false.",
				"error ui_restore: Deferred-reload dispatch cleanup failed; exact timer retained: false.",
				"error ui_restore: Re-entrant reload dispatch blocked by timer cleanup debt; firing immediately.",
			})
		end)
	end)
end)

return true
