--- tests/unit/updater/engine/test_relocation_leftover.lua

--- ==============================================================================
--- MODULE: Relocation leftover notice
--- DESCRIPTION:
--- Field report 2026-12-20: after the start moved the app to ~/Applications,
--- Spotlight showed a second copy in /Applications, and nothing said that an
--- administrator could delete it. The driver must show one notice naming the
--- folder when the launcher exports that copy, and nothing otherwise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Leftover = require("updater.engine.relocation_leftover")

-- The application's bundle name comes from the products manifest.
local APP = require("core.text._generated.repo_paths").products["app.file_stem"] .. ".app"

--- Runs announce over a fake environment and notifier.
local function announce(value, notify_result)
	local shown = {}
	local result = Leftover.announce({
		getenv = function(name) return name == Leftover.ENVIRONMENT and value or nil end,
		notify = function(title, body, kind)
			shown[#shown + 1] = { title = title, body = body, kind = kind }
			return notify_result ~= false, notify_result == false and "denied" or nil
		end,
		i18n = {
			get = function(key) return key end,
			format = function(key, folder) return key .. "|" .. folder end,
		},
	})
	return result, shown
end

helpers.describe("relocation leftover notice", function()
	helpers.it("names the folder of the copy an administrator can delete", function()
		local result, shown = announce("/Applications/" .. APP)
		helpers.assert_eq(result, true)
		helpers.assert_eq(#shown, 1)
		helpers.assert_eq(shown[1].title, "updater.relocation_leftover_title")
		helpers.assert_eq(shown[1].body, "updater.relocation_leftover_body|/Applications")
		helpers.assert_eq(shown[1].kind, "warn")
	end)

	helpers.it("shows nothing without a leftover, or for a value that is no app path", function()
		for _, value in ipairs({ false, "", "Applications/" .. APP, "/Applications/notes.txt" }) do
			local result, shown = announce(value ~= false and value or nil)
			helpers.assert_eq(result, false, tostring(value))
			helpers.assert_eq(#shown, 0, tostring(value))
		end
	end)

	helpers.it("reports a refused notification instead of claiming it was shown", function()
		local result, shown = announce("/Applications/" .. APP, false)
		helpers.assert_eq(#shown, 1)
		helpers.assert_eq(result, false)
	end)
end)
