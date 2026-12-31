--- tests/unit/metrics/engine/privacy/test_filtered_rows.lua

--- ==============================================================================
--- MODULE: What Stays Of A Stored Switch (macOS)
--- DESCRIPTION:
--- The rule alone, then the filters as the engine gives them: one the user turned
--- off accepts what it would refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local FilteredRows = require("metrics.engine.journal.filtered_rows")

local NOTHING = FilteredRows.NOTHING

local rule = FilteredRows.rule({
	is_private = function(title) return title == "private" end,
	is_excluded = function(app) return app == "Diary" end,
})

helpers.describe("the rule of the stored switches", function()
	helpers.it("empties what a filter refuses and leaves the rest of the row", function()
		helpers.assert_nil(rule.window("Editor", "one", "two"))
		helpers.assert_nil(rule.window("Editor", nil, nil))
		helpers.assert_eq(rule.window("Editor", "private", "two"), { prev_title = NOTHING })
		helpers.assert_eq(rule.window("Editor", "one", "private"), { next_title = NOTHING })
		helpers.assert_eq(rule.window("Diary", "one", nil), { app = "", prev_title = NOTHING })
		helpers.assert_nil(rule.switch("Editor", "Browser"))
		helpers.assert_nil(rule.switch(nil, nil))
		helpers.assert_eq(rule.switch("Editor", "Diary"), { next_app = NOTHING })
		helpers.assert_eq(rule.switch("Diary", nil), { prev_app = NOTHING, duration_ms = 0 })
	end)

	helpers.it("refuses a statement it cannot read, and leaves every other table", function()
		local convert = FilteredRows.statement_converter(rule)
		local other = "INSERT OR IGNORE INTO events_typing (device_id, id) VALUES ('events_window_switch', 1);"
		helpers.assert_eq(convert(other), other)
		helpers.assert_nil((convert("INSERT OR IGNORE INTO events_app_switch (device_id, id) VALUES ('d');")))
		helpers.assert_nil((convert("INSERT OR IGNORE INTO events_window_switch (device_id, id) VALUES ('d');")))
	end)
end)

local CLEANUP = "metrics.engine.privacy.filtered_rows_cleanup"

--- The rule the cleanup makes of the engine's filters.
local function rule_for(state, keywords)
	local given
	helpers.with_fresh_modules({ CLEANUP, "metrics.engine.privacy.stored_rows_cleanup",
		"metrics.engine.journal.sqlite_writer" }, function()
		package.loaded["metrics.engine.journal.sqlite_writer"] = {
			erase_filtered_rows = function(asked) given = asked return 0 end }
		package.loaded["metrics.engine.privacy.stored_rows_cleanup"] = { new = function(options)
			return { start = function() return options.change_database({}) == 0 end }
		end }
		helpers.assert_true(require(CLEANUP).start(state, keywords))
	end)
	return given
end

helpers.describe("the filters of the cleanup", function()
	helpers.it("know an application by its name and by its file", function()
		local asked = rule_for({ disabled_apps = { { name = "Journal intime", appPath = "/Applications/Diary.app" },
			{ bundleID = "org.only.identity" } } })
		helpers.assert_true(asked.switch("Journal intime") ~= nil)
		helpers.assert_true(asked.switch("Diary") ~= nil)
		helpers.assert_nil(asked.switch("Editor"))
	end)

	helpers.it("follow what the user turned off", function()
		local title = "Page - Private Browsing"
		helpers.assert_true(rule_for({ private_filter_enabled = true }).window("Browser", title) ~= nil)
		helpers.assert_nil(rule_for({ private_filter_enabled = false }).window("Browser", title))
		helpers.assert_true(rule_for({ private_filter_enabled = true }, { "Privé" }).window("Browser", "Page — privé") ~= nil)
		helpers.assert_true(rule_for({ system_auth_filter_enabled = true }).switch("CoreAuthUI") ~= nil)
		helpers.assert_nil(rule_for({ system_auth_filter_enabled = false }).switch("CoreAuthUI"))
	end)
end)
