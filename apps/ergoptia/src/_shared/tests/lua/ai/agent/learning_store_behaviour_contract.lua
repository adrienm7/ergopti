--- _shared/tests/lua/ai/agent/learning_store_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Agent Learning Store Behaviour Contract
--- DESCRIPTION:
--- One threshold per (application, intent): the configured default until learned,
--- lowered by an acceptance and raised by a dismissal, with at most 200
--- applications kept and the least recently used dropped first.
--- ==============================================================================

local M = {}
local Store = require("ai.engine.agent.learning_store")

local CONFIG = {
	system1 = { threshold = 0.7 },
	learning = { step = 0.05, min_threshold = 0.5, max_threshold = 0.95 },
}

--- A map holding `count` applications, app1 the least recently used.
--- @param count number
--- @return table map
local function filled(count)
	local map = { apps = {}, clock = count }
	for index = 1, count do map.apps["app" .. index] = { used = index, t = {} } end
	return map
end

--- Counts the applications of a map.
--- @param map table
--- @return number
local function size(map)
	local count = 0
	for _ in pairs(map.apps) do count = count + 1 end
	return count
end

--- Registers the construction and threshold cases.
--- @param helpers table
local function threshold_cases(helpers)
	helpers.it("a store needs the name of its entry field", function()
		for _, field in ipairs({ "", 1, true }) do
			local ok, message = pcall(Store.new, field)
			helpers.assert_eq(ok, false, tostring(field))
			helpers.assert_contains(tostring(message), "entry field name")
		end
		local ok, message = pcall(Store.new, nil)
		helpers.assert_eq(ok, false, "nil")
		helpers.assert_contains(tostring(message), "entry field name")
	end)

	helpers.it("a new map is empty and its own", function()
		local store = Store.new("t")
		local map = store.new_map()
		helpers.assert_eq(map.clock, 0)
		helpers.assert_eq(next(map.apps), nil)
		helpers.assert_eq(map == store.new_map(), false)
	end)

	helpers.it("the default applies until a number was learned for that pair", function()
		local store = Store.new("t")
		local map = { clock = 1, apps = {
			Mail = { used = 1, t = { meet = 0.6, odd = "0.9" } },
			[7] = { used = 0, t = { meet = 0.9 } },
		} }
		local cases = {
			{ "learned", "Mail", "meet", 0.6 },
			{ "other intent", "Mail", "todo", 0.7 },
			{ "unusable stored value", "Mail", "odd", 0.7 },
			{ "unknown application", "Notes", "meet", 0.7 },
			{ "no application", nil, "meet", 0.7 },
			{ "non-text application", 7, "meet", 0.7 },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(store.threshold(map, CONFIG, case[2], case[3]), case[4], case[1])
		end
	end)
end

--- Registers the recording cases.
--- @param helpers table
local function record_cases(helpers)
	helpers.it("accepting lowers, dismissing raises, under the driver's field", function()
		local store = Store.new("thresholds")
		local map = store.new_map()
		local after, before, dropped = store.record(map, CONFIG, "Mail", "meet", true)
		helpers.assert_eq(after, 0.65)
		helpers.assert_eq(before, 0.7)
		helpers.assert_eq(dropped, 0)
		helpers.assert_eq(map.clock, 1)
		helpers.assert_eq(map.apps.Mail, { used = 1, thresholds = { meet = 0.65 } })
		after, before = store.record(map, CONFIG, "Mail", "todo", false)
		helpers.assert_eq(after, 0.75)
		helpers.assert_eq(before, 0.7)
		helpers.assert_eq(map.apps.Mail, { used = 2, thresholds = { meet = 0.65, todo = 0.75 } })
		after, before = store.record(map, CONFIG, "Mail", "meet", true)
		helpers.assert_eq(after, 0.6)
		helpers.assert_eq(before, 0.65)
		helpers.assert_eq(map.clock, 3)
	end)

	helpers.it("only true counts as an acceptance", function()
		local store = Store.new("t")
		helpers.assert_eq((store.record(store.new_map(), CONFIG, "Mail", "meet", "yes")), 0.75)
		helpers.assert_eq((store.record(store.new_map(), CONFIG, "Mail", "meet", nil)), 0.75)
	end)

	helpers.it("recording refreshes recency from the saved clock and trims the rest", function()
		local store = Store.new("t")
		local map = filled(200)
		local _, _, dropped = store.record(map, CONFIG, "app1", "meet", true)
		helpers.assert_eq(dropped, 0, "a known application adds none")
		helpers.assert_eq(map.apps.app1.used, 201)
		_, _, dropped = store.record(map, CONFIG, "new", "meet", true)
		helpers.assert_eq(dropped, 1)
		helpers.assert_eq(size(map), 200)
		helpers.assert_eq(map.apps.app2, nil, "the least recently used goes")
		helpers.assert_eq(map.apps.app1.used, 201)
		helpers.assert_eq(map.apps.new.used, 202)
	end)
end

--- Registers the bound cases.
--- @param helpers table
local function bound_cases(helpers)
	helpers.it("at most 200 applications are kept, the oldest dropped first", function()
		helpers.assert_eq(Store.MAX_APPS, 200)
		local store = Store.new("t")
		for _, case in ipairs({ { 0, 0 }, { 199, 0 }, { 200, 0 }, { 201, 1 }, { 203, 3 } }) do
			local map = filled(case[1])
			helpers.assert_eq(store.bound(map), case[2], case[1] .. " applications")
			helpers.assert_eq(size(map), case[1] - case[2])
			for index = 1, case[1] do
				helpers.assert_eq(map.apps["app" .. index] == nil, index <= case[2], "app" .. index)
			end
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared agent learning store", function()
		threshold_cases(helpers)
		record_cases(helpers)
		bound_cases(helpers)
	end)
end

return M
