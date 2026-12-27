--- tests/unit/shortcuts/engine/apps_actions/test_apps_restore_retry_sibling.lua

--- ==============================================================================
--- MODULE: A Restore Retry Beside a Sibling's Stuck Timer
--- DESCRIPTION:
--- A paused parent can keep a restore retry timer that refuses to stop. Another
--- parent's refused clipboard restore must still be retried.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local function copy_with_refused_restore(w, parent)
	w.manual = true
	w.apps.copy_or_open_path(parent)
	local tx = w.txs[#w.txs]
	w.write_modes = { "false" }
	tx.dispatch("dispatched")
	tx.complete("complete")
	w.timers[#w.timers]:fire()
end

helpers.describe("clipboard restore retry of a second parent", function()
	helpers.it("retries while the first parent's retry timer cannot be stopped", function()
		World.run(function(w)
			w.manual = true
			w.apps.copy_or_open_path("first")
			w.write_modes = { "false" }
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			w.queue_timer({ stop = "false" })
			w.timers[1]:fire()
			w.apps.pause_apps_actions("first")
			helpers.assert_eq(w.board["public.utf8-plain-text"], "ORIGINAL")
			copy_with_refused_restore(w, "second")
			w.run_timers()
			helpers.assert_eq(w.board["public.utf8-plain-text"], "ORIGINAL", "the snapshot comes back")
		end)
	end)
end)
