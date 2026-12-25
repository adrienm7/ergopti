--- _shared/tests/lua/ai/policy/config_guard_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Menu Configuration Guard Behaviour Contract
--- DESCRIPTION:
--- Pins which cause names an unwritable config.toml, and that every action of a
--- protected menu tree asks that cause again at click time, in place, in both
--- row dialects, without walking past its depth limit.
--- ==============================================================================

local M = {}
local Guard = require("ai.engine.policy.config_guard")

local PATH = "/settings/config.toml"
local DIALECTS = { { action = "fn", children = "menu" }, { action = "action", children = "items" } }

--- Builds a migration owner that records the paths it is asked about.
--- @param reason string|nil Read-only reason.
--- @param status string|nil Read-only status.
--- @return table migrate
--- @return table asked
local function migration(reason, status)
	local asked = {}
	return {
		read_only_reason = function(path) asked.reason = path return reason end,
		read_only_status = function(path) asked.status = path return status end,
	}, asked
end

--- Builds a dialect whose refusals are recorded.
--- @param names table { action, children } field names.
--- @return table dialect
--- @return table refusals
local function dialect_of(names)
	local refusals = {}
	return {
		action = names.action,
		children = names.children,
		refused = function(reason) refusals[#refusals + 1] = reason end,
	}, refusals
end

--- Cause naming.
--- @param helpers table Driver assertions and case registration.
local function cause_cases(helpers)
	helpers.it("each state names its one locale key", function()
		local cases = {
			{ "writable", nil, "newer", nil },
			{ "saved by a newer version", "newer schema", "newer", "menu.read_only.newer_schema" },
			{ "saved by an unsupported version", "old", "unsupported", "menu.read_only.older_schema" },
			{ "unreadable", "bad toml", "unreadable", "menu.llm.save_unavailable" },
			{ "refused without a status", "unknown", nil, "menu.llm.save_unavailable" },
		}
		for _, case in ipairs(cases) do
			local migrate, asked = migration(case[2], case[3])
			helpers.assert_eq(Guard.reason_key(PATH, migrate), case[4], case[1])
			helpers.assert_eq(asked.reason, PATH, case[1] .. ": the reason is read for this file")
			if case[2] then helpers.assert_eq(asked.status, PATH, case[1] .. ": and its status") end
		end
	end)
	helpers.it("without a config path nothing can be saved and no owner is asked", function()
		for _, case in ipairs({ { "no path" }, { "an empty path", "" }, { "a number", 3 } }) do
			local migrate, asked = migration(nil, nil)
			helpers.assert_eq(Guard.reason_key(case[2], migrate), "menu.llm.save_unavailable", case[1])
			helpers.assert_eq(asked.reason, nil, case[1])
		end
	end)
	helpers.it("the keys a driver compares against are the published ones", function()
		helpers.assert_eq(Guard.NEWER_REASON_KEY, "menu.read_only.newer_schema")
		helpers.assert_eq(Guard.OLDER_REASON_KEY, "menu.read_only.older_schema")
		helpers.assert_eq(Guard.GENERIC_REASON_KEY, "menu.llm.save_unavailable")
	end)
end

--- Click-time fencing.
--- @param helpers table Driver assertions and case registration.
local function click_cases(helpers)
	helpers.it("a click asks the cause again and runs only while the file is writable", function()
		for _, names in ipairs(DIALECTS) do
			local dialect, refusals = dialect_of(names)
			local asked, reason, calls = 0, nil, {}
			local row = { [names.action] = function(...)
				calls[#calls + 1] = { ... }
				return "done", 2
			end }
			local child = { [names.action] = function() return "child" end }
			local parent = { [names.children] = { "-", false, child } }
			local items = { row, parent }
			Guard.protect(items, function() asked = asked + 1 return reason end, dialect)
			helpers.assert_eq(asked, 0, "protecting does not ask")
			helpers.assert_true(items[1] == row, "rows are changed in place")
			helpers.assert_eq(parent[names.action], nil, "a row without action gains none")

			local first, second = row[names.action]("a", "b")
			helpers.assert_eq(first, "done", "the action result is returned")
			helpers.assert_eq(second, 2, "every result is returned")
			helpers.assert_eq(calls, { { "a", "b" } }, "with the click arguments")

			reason = "menu.read_only.newer_schema"
			helpers.assert_eq(row[names.action](), false, "a refused click reports failure")
			helpers.assert_eq(child[names.action](), false, "submenu rows are fenced too")
			helpers.assert_eq(#calls, 1, "the refused action did not run")
			helpers.assert_eq(refusals, { reason, reason }, "each refusal names the cause")

			reason = nil
			helpers.assert_eq(child[names.action](), "child", "writable again")
			helpers.assert_eq(asked, 4, "one question per click")
		end
	end)
	helpers.it("a non-function action field is left as it is", function()
		local dialect = dialect_of(DIALECTS[1])
		local items = { { fn = "label" }, { title = "plain" } }
		Guard.protect(items, function() return "blocked" end, dialect)
		helpers.assert_eq(items, { { fn = "label" }, { title = "plain" } })
	end)
	helpers.it("a missing tree is ignored", function()
		local dialect = dialect_of(DIALECTS[1])
		helpers.assert_eq(Guard.protect(nil, function() return nil end, dialect), nil)
		helpers.assert_eq(Guard.protect("menu", function() return nil end, dialect), nil)
	end)
end

--- Depth and cycles.
--- @param helpers table Driver assertions and case registration.
local function depth_cases(helpers)
	helpers.it("eight levels are fenced and the walk stops there", function()
		local dialect = dialect_of(DIALECTS[1])
		local rows, items = {}, nil
		for level = 9, 1, -1 do
			rows[level] = { fn = function() return "ran" end, menu = items }
			items = { rows[level] }
		end
		Guard.protect(items, function() return "blocked" end, dialect)
		for level = 1, 8 do
			helpers.assert_eq(rows[level].fn(), false, "level " .. level)
		end
		helpers.assert_eq(rows[9].fn(), "ran", "level 9 is past the limit")
	end)
	helpers.it("a cyclic menu is protected and stays clickable", function()
		local dialect = dialect_of(DIALECTS[1])
		local row = { fn = function() return "ran" end }
		local items = { row }
		row.menu = items
		Guard.protect(items, function() return nil end, dialect)
		helpers.assert_eq(row.fn(), "ran")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("AI menu configuration guard behaviour", function()
		cause_cases(helpers)
		click_cases(helpers)
		depth_cases(helpers)
	end)
end

return M
