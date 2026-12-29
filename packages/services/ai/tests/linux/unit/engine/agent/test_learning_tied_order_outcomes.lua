--- tests/unit/ai/engine/agent/test_learning_tied_order_outcomes.lua

--- ==============================================================================
--- MODULE: Agent Learning, Applications Used At The Same Time
--- DESCRIPTION:
--- Applications whose last use is tied are renumbered by name, whatever the
--- names are: Lua walks a map in an order of its own, so one set of names can
--- come out right by luck and many are tried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Learning = require("ai.engine.agent.learning")

local NAME_SETS, NAMES = 12, 30
-- The last count a Lua number holds exactly: reaching it renumbers the applications
local FULL_COUNT = "9007199254740991"

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

--- Saves one more decision over tied applications.
--- @param names table Tied application names, sorted.
--- @return table order Every saved name but the new one, by its new rank.
local function renumbered(names)
	local entries, path = {}, os.tmpname()
	for index, name in ipairs(names) do
		entries[index] = '"' .. name .. '":{"used":' .. FULL_COUNT .. ',"thresholds":{}}'
	end
	local file = assert(io.open(path, "wb"))
	file:write('{"version":1,"apps":{' .. table.concat(entries, ",") .. "}}"); file:close()
	local order = {}
	local ok, why = xpcall(function()
		Learning._reset_for_test({ path = path, scheduler = {
			after = function() return { armed = true } end, cancel = function() return true end } })
		local config = assert(Json.decode(read(helpers.driver_root() .. "/../_shared/ai/data/agent.json")))
		Learning.record(config, "new", "calendar", true)
		assert(Learning.flush())
		for name, app in pairs(Json.decode_lossless(read(path)).apps) do
			if name ~= "new" then order[app.used] = name end
		end
	end, debug.traceback)
	Learning._reset_for_test()
	os.remove(path)
	if not ok then error(why, 0) end
	return order
end

helpers.describe("Agent learning: tied applications", function()
	helpers.it("are renumbered by name for every set of names", function()
		for set = 1, NAME_SETS do
			local names = {}
			for index = 1, NAMES do names[index] = string.format("app-%02d-%d", index, set * index) end
			helpers.assert_eq(renumbered(names), names)
		end
	end)
end)
