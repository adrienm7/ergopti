--- _shared/tests/lua/debug_menu_layout_contract.lua

--- ==============================================================================
--- MODULE: Debug Menu Layout Contract
--- DESCRIPTION:
--- The assertions on a built Debug menu the macOS and Linux tests share. Each
--- driver hands over its own built rows; Windows asserts the same layout on its
--- native menu in test_debug_menu_layout.ahk.
--- ==============================================================================

local Ai = require("tests.lua.ai.menu_layout_contract")

local M = {}

--- Whether a built row is a separator.
--- @param row table
--- @return boolean
local function is_separator(row) return row.title == "-" end

--- The position of the row whose title is exactly a text.
--- @param rows table Built rows.
--- @param text string
--- @return number|nil
local function position_of(rows, text)
	for index, row in ipairs(rows) do
		if row.title == text then return index end
	end
	return nil
end

--- Asserts the Debug layout: reporting a bug and suggesting a feature before
--- the logs, then one separator and the Diagnostics group (2026-12-03): its
--- title, the diagnostics window, the field report row and the « Tests »
--- submenu, which holds every check (in its titled groups) and nothing else.
--- The driver's own developer tools, where it has any, follow under their own
--- title (maintainer decision, 2026-12-19); no separator is out of place.
--- @param helpers table
--- @param rows table Built Debug rows.
--- @param captions table { diagnostics, report, suggest, logs, field_report, tests, checks, developer }:
---   exact titles; `checks` lists the titles the Tests submenu holds, in order
---   (its group headers and separators included); `developer` lists the rows
---   after « Tests » (separator, title, tools), empty for a driver without any.
--- @param state string The state under test, for the failure message.
function M.assert_layout(helpers, rows, captions, state)
	Ai.assert_clean_separators(helpers, rows, state)
	local diagnostics = position_of(rows, captions.diagnostics)
	local report = position_of(rows, captions.report)
	local suggest = position_of(rows, captions.suggest)
	local logs = position_of(rows, captions.logs)
	helpers.assert_true(diagnostics and report and suggest and logs, state .. ": the user-facing rows are drawn")
	helpers.assert_true(report < suggest and suggest < logs and logs < diagnostics,
		state .. ": report and suggest come first, then the logs, then the diagnostics")
	local developer = assert(captions.developer, state .. ": the developer rows are declared")
	local last = #rows - #developer
	local trailing = {}
	for index = last + 1, #rows do trailing[#trailing + 1] = rows[index].title end
	helpers.assert_eq(trailing, developer, state .. ": only the developer tools follow Tests")
	if #developer > 0 then
		helpers.assert_true(rows[last + 2].disabled == true and rows[last + 2].fn == nil,
			state .. ": the developer tools title is inert")
	end
	local tests = rows[last]
	helpers.assert_eq(tests.title, captions.tests, state .. ": the Tests submenu closes the Diagnostics group")
	helpers.assert_eq(rows[last - 1].title, captions.field_report, state .. ": the field report row stands just before Tests")
	helpers.assert_eq(diagnostics, last - 2, state .. ": the diagnostics window opens the Diagnostics group")
	helpers.assert_true(rows[last - 3].disabled == true and rows[last - 3].fn == nil,
		state .. ": the Diagnostics title heads its group")
	helpers.assert_true(is_separator(rows[last - 4]), state .. ": one separator sets the Diagnostics group apart")
	helpers.assert_true(type(tests.menu) == "table" and #tests.menu > 0, state .. ": Tests is never empty")
	Ai.assert_clean_separators(helpers, tests.menu, state .. " (Tests)")
	local titles = {}
	for _, row in ipairs(tests.menu) do titles[#titles + 1] = row.title end
	helpers.assert_eq(titles, captions.checks, state .. ": Tests holds every check, in topic order")
	for _, check in ipairs(captions.checks) do
		if check ~= "-" then
			helpers.assert_nil(position_of(rows, check), state .. ": no check stays among the user rows: " .. check)
		end
	end
	local groups = 0
	for _, row in ipairs(rows) do
		if type(row.menu) == "table" and row.title ~= captions.tests then groups = groups + 1 end
	end
	helpers.assert_eq(groups, 0, state .. ": only Tests opens a submenu (the log level is one switch)")
end

return M
