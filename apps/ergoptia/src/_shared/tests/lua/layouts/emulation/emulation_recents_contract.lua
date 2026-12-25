--- _shared/tests/lua/layouts/emulation/emulation_recents_contract.lua

--- ==============================================================================
--- MODULE: Recently Emulated Layouts Contract
--- DESCRIPTION:
--- Pins the bounds of layouts/engine/emulation/recents.lua: where its length
--- comes from, which stored values are refused, and how a choice and the quick
--- choices are cut to that length.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.emulation.recents"
local Json = require("core.text.engine.json")
local FileHead = require("core.fs.engine.file_head")

local function join(list) return table.concat(list, " ") end

local function count_cases(helpers)
	helpers.it("takes its length from the shared layout defaults", function()
		local path = helpers.driver_root() .. "/../_shared/layouts/data/defaults.json"
		local shipped = Json.decode(assert(FileHead.read(path)))
		helpers.assert_eq(require(MODULE).count(), shipped.emulation.recent_count)
	end)
end

local function list_cases(helpers)
	local Recents = require(MODULE)

	helpers.it("accepts only a list of distinct layout ids", function()
		for _, case in ipairs({
			{ {}, true }, { { "a" }, true }, { { "a", "b_2" }, true },
			{ "a", false }, { nil, false }, { { 1 }, false }, { { "A" }, false }, { { "none" }, false },
			{ { "a", "a" }, false }, { { "a", x = "b" }, false }, { { "a", [1.5] = "b" }, false },
			{ { "a", [0] = "b" }, false }, { { "a", [3] = "b" }, false },
		}) do
			local valid, detail = Recents.valid(case[1])
			helpers.assert_eq(valid, case[2])
			helpers.assert_eq(type(detail), case[2] and "nil" or "string")
		end
	end)

	helpers.it("puts a choice first and cuts the list at its length", function()
		local stored = { "a", "b", "c" }
		helpers.assert_eq(join(Recents.after(stored, "d", 3)), "d a b")
		helpers.assert_eq(join(Recents.after(stored, "c", 3)), "c a b")
		helpers.assert_eq(join(Recents.after(stored, "d", 1)), "d")
		helpers.assert_eq(join(Recents.after(stored, "d", 5)), "d a b c")
		helpers.assert_eq(join(Recents.after(stored, "b", 5)), "b a c", "a chosen layout is listed once")
		helpers.assert_eq(join(Recents.after(stored, "none", 2)), "a b")
		helpers.assert_eq(join(stored), "a b c", "the stored list is not changed")
	end)

	helpers.it("leads the quick choices with the layout in force, then the offered recents", function()
		local function offered(id) return id ~= "gone" end
		local stored = { "a", "gone", "cur", "b", "c" }
		helpers.assert_eq(join(Recents.quick("cur", stored, offered, 3)), "cur a b")
		helpers.assert_eq(join(Recents.quick("none", stored, offered, 3)), "a cur b")
		helpers.assert_eq(join(Recents.quick("x", {}, offered, 3)), "x")
		helpers.assert_eq(join(Recents.quick("x", stored, offered, 1)), "x")
		helpers.assert_eq(join(Recents.quick("none", { "a", "a" }, offered, 3)), "a")
	end)

	helpers.it("takes the shipped length when the caller gives none", function()
		local count = Recents.count()
		local stored = {}
		for index = 1, count + 2 do stored[index] = "l" .. index end
		helpers.assert_eq(#Recents.after(stored, "new"), count)
		helpers.assert_eq(#Recents.quick("none", stored, function() return true end), count)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("recently emulated layouts (shared contract)", function()
		count_cases(helpers)
		list_cases(helpers)
	end)
end

return M
