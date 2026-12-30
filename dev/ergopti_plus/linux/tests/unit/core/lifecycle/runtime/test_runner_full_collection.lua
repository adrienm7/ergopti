--- tests/unit/core/lifecycle/runtime/test_runner_full_collection.lua

--- ==============================================================================
--- MODULE: What a Test's Full Collection Frees
--- DESCRIPTION:
--- A case that asks what the driver still holds gets one answer in every run:
--- code the interpreter compiled meanwhile keeps nothing alive, and a value that
--- is really held is still found.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Calls a closure often enough for LuaJIT to compile the call.
--- @param held table Weak table that receives the closure's value.
--- @return function closure
local function hot_closure(held)
	local value = {}
	held.value = value
	local function closure() return value end
	for _ = 1, 1000 do closure() end
	return closure
end

helpers.describe("test runner: a full collection", function()
	helpers.it("frees what only compiled code still names, however often it was called", function()
		for round = 1, 50 do
			local held = setmetatable({}, { __mode = "v" })
			hot_closure(held)
			if round % 2 == 0 then collectgarbage() else collectgarbage("collect") end
			helpers.assert_nil(held.value, "round " .. round)
		end
	end)

	helpers.it("still finds a value that is held", function()
		local held = setmetatable({}, { __mode = "v" })
		local kept = hot_closure(held)
		collectgarbage(); collectgarbage()
		helpers.assert_eq(rawequal(held.value, kept()), true)
	end)

	helpers.it("answers every other question as before", function()
		helpers.assert_type(collectgarbage("count"), "number")
		helpers.assert_eq(collectgarbage("stop"), 0)
		helpers.assert_eq(collectgarbage("restart"), 0)
	end)
end)
