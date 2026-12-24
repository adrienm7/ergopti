--- tests/unit/hotstrings/engine/catalogue/test_language_conflicts.lua

--- ==============================================================================
--- MODULE: Shared Hotstring Language Conflicts
--- DESCRIPTION:
--- Replays the shared « Je tape aussi en » vectors against the rule this driver
--- and Linux share; Windows replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.language_conflicts_contract").register(helpers, helpers.shared)

-- Field log 2026-12-16 (1.2.0 over a 1.1.x config): macOS 1.1.3 and earlier saved each bundle identifier bare, so the
-- map read back as nested tables and the warning gave no way out. It now names the cause and what to do.
helpers.describe("hotstrings.typed_languages_apps saved by 1.1.3 or earlier", function()
	helpers.it("names the unquoted application identifier and what to do", function()
		local Conflicts = require("hotstrings.engine.language_conflicts")
		local default_for = function() return {} end
		local reported = {}
		local function report(segments, detail) reported[#reported + 1] = table.concat(segments, ".") .. ": " .. detail end
		local settings = Conflicts.resolve({ hotstrings = { typed_languages_apps = {
			com = { apple = { Safari = { "en" } } } } } }, default_for, report)
		helpers.assert_eq(next(settings.apps), nil, "the unreadable map is ignored")
		helpers.assert_eq(#reported, 1)
		helpers.assert_true(reported[1]:find("saved without quotes by version 1.1.3 or earlier", 1, true) ~= nil, reported[1])
		helpers.assert_true(reported[1]:find("Hotstrings menu", 1, true) ~= nil, reported[1])
		reported = {}
		Conflicts.resolve({ hotstrings = { typed_languages_apps = { ["com.apple.Safari"] = "en" } } }, default_for, report)
		helpers.assert_eq(reported[1], "hotstrings.typed_languages_apps: the table holds something other than an application"
			.. " and its languages")
	end)
end)
