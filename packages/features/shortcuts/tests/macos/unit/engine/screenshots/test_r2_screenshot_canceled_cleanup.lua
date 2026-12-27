--- tests/unit/shortcuts/engine/screenshots/test_r2_screenshot_canceled_cleanup.lua

--- ==============================================================================
--- MODULE: Screenshot allocation canceled with a refused cleanup
--- DESCRIPTION:
--- A pause that lands while the temporary capture file is being created makes
--- one removal attempt. When that attempt is refused, the file stays owed until
--- the parent is resumed: the canceled request does not retry it on its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

local OWNER = "shortcut_bindings"
local PATH = "/private/tmp/shot-cancelled"

local REQUESTS = {
	clipboard = function(subject) return subject.capture({ "-i" }, OWNER) end,
	reading = function(subject)
		return subject.capture_image({ "-i" }, OWNER, 100, function() error("nothing was captured") end)
	end,
}

helpers.describe("a screenshot paused while its temporary file is created", function()
	for name, request in pairs(REQUESTS) do
		helpers.it("tries the removal once and keeps the refused file owed: " .. name, function()
			local world, subject_under_test
			local opts = {
				create = function()
					subject_under_test.pause_screenshot_actions(OWNER)
					world.files[PATH] = ""
					return PATH
				end,
				remove = function(path)
					if #world.removals == 1 then return false, "busy" end
					world.files[path] = nil
					return true
				end,
			}
			World.run(opts, function(subject, f)
				world, subject_under_test = f, subject
				helpers.assert_eq(request(subject), false)
				helpers.assert_eq(f.removals, { PATH })
				helpers.assert_eq(#f.tasks, 0)
				helpers.assert_eq(subject.has_pending_screenshot_action(OWNER), true)

				helpers.assert_eq(subject.resume_screenshot_actions(OWNER), true)
				helpers.assert_eq(f.removals, { PATH, PATH })
				helpers.assert_eq(subject.has_pending_screenshot_action(OWNER), false)
			end)
		end)
	end
end)
