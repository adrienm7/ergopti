--- tests/unit/shortcuts/engine/apps_actions/test_s4_apps_sibling_inside_snapshot.lua

--- ==============================================================================
--- MODULE: A Sibling's Copy Started Inside the Clipboard Snapshot
--- DESCRIPTION:
--- The other parent's copy shortcut running from the snapshot's own diagnostic,
--- after the native reads are done and before the first copy owns the clipboard:
--- what the user's clipboard and the first copy are left with.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

--- Runs `during` once, as the first clipboard snapshot reports itself.
local function inside_first_snapshot(during)
	local logger = package.loaded["core.logger.engine.logger"]
	local debug_line, done = logger.debug, false
	logger.debug = function(source, message, ...)
		debug_line(source, message, ...)
		if done or not message:find("snapshot taken", 1, true) then return end
		done = true
		during()
	end
end

helpers.describe("a sibling copy started inside the clipboard snapshot", function()
	helpers.it("still gives the clipboard back when the sibling's Cmd+C is pending", function()
		World.run(function(w)
			local admitted
			inside_first_snapshot(function()
				w.manual = true
				admitted = w.apps.copy_or_open_path("gestures")
			end)
			w.apps.copy_or_open_path()
			helpers.assert_eq(admitted, true)
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.board["public.utf8-plain-text"], "ORIGINAL")
			helpers.assert_eq(w.board["public.html"], "<b>ORIGINAL</b>")
		end)
	end)

	helpers.it("is not cut short by the retry the sibling's failed clear left armed", function()
		World.run(function(w)
			inside_first_snapshot(function()
				w.clear_error, w.write_modes = true, { "false" }
				w.apps.copy_or_open_path("gestures")
				w.clear_error = false
			end)
			helpers.assert_eq(w.apps.copy_or_open_path(), true)
			w.run_timers()
			helpers.assert_eq(#w.urls, 1, "the first copy still searches its selection")
			helpers.assert_eq(w.board["public.utf8-plain-text"], "ORIGINAL")
		end)
	end)
end)
