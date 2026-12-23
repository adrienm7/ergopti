--- tests/unit/menu/ui/gestures_and_apps/test_apps_bring_to_front.lua

--- ==============================================================================
--- MODULE: Regression — an app opened from the menu comes to the front
--- DESCRIPTION:
--- Field report 2026-12-19: Encryptor opened from the Apps menu only showed in
--- the Dock until it was clicked there, since macOS does not activate an app a
--- background process opens. The launcher activates the newest copy of the
--- opened bundle, retrying until it has registered, within a bound.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu_apps: an opened app is brought to the front", function()
	local Apps
	helpers.before_each(function()
		package.loaded["apps.ui.menu.apps"] = nil
		Apps = require("apps.ui.menu.apps")
	end)

	local function app(path, pid, log)
		return {
			path = function() return path end,
			pid = function() return pid end,
			activate = function(_, all) log[#log + 1] = { pid = pid, all = all }; return true end,
		}
	end

	helpers.it("activates the newest copy of the opened bundle, with its windows", function()
		local log, waits = {}, {}
		local running = { app("/Apps/Other.app", 900, log), app("/Apps/Encryptor.app", 10, log),
			app("/Apps/Encryptor.app", 42, log) }
		Apps._bring_to_front("/Apps/Encryptor.app/", {
			running = function() return running end,
			after = function(_, fn) waits[#waits + 1] = fn end,
		})
		helpers.assert_eq(#log, 1)
		helpers.assert_eq(log[1].pid, 42, "the copy `open -n` just started is the newest")
		helpers.assert_true(log[1].all == true, "its windows come along")
		helpers.assert_eq(#waits, 0, "nothing is retried once it is in front")
	end)

	helpers.it("waits for the app to register, then stops at its bound", function()
		local log, waits, running = {}, {}, {}
		local ports = {
			running = function() return running end,
			after = function(_, fn) waits[#waits + 1] = fn end,
		}
		Apps._bring_to_front("/Apps/Encryptor.app", ports)
		helpers.assert_eq(#waits, 1, "an app not registered yet is looked for again")
		running[1] = app("/Apps/Encryptor.app", 7, log)
		waits[1]()
		helpers.assert_eq(#log, 1, "it is activated once it appears")

		waits = {}
		Apps._bring_to_front("/Apps/Never.app", ports)
		for _ = 1, Apps.FRONT_ATTEMPTS do
			if #waits == 0 then break end
			table.remove(waits, 1)()
		end
		helpers.assert_eq(#waits, 0, "the wait is bounded")
	end)

	helpers.it("is asked only after a launch that succeeded", function()
		local src = assert(helpers.read_driver_unit("local function discover_bundled_apps"))
		local failure = assert(src:find("Logger.error(LOG, \"open '%s' exited %d: %s.\"", 1, true))
		local front = assert(src:find("M._bring_to_front(app_path)", failure, true))
		helpers.assert_true(src:sub(failure, front):find("else", 1, true) ~= nil,
			"a failed open must not look for the app")
	end)
end)
