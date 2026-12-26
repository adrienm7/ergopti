--- _shared/tests/lua/layouts/emulation/rows_policy_bounds_contract.lua

--- ==============================================================================
--- MODULE: Layout Rows Policy Bounds Contract
--- DESCRIPTION:
--- The refusals and row bounds the corpus contract of
--- layouts/engine/layout/rows_policy.lua leaves open.
--- ==============================================================================

local Policy = require("layouts.engine.layout.rows_policy")

local M = {}

local NULL = {}
local function is_null(value) return value == NULL end

local function key(row, col, over)
	local result = { kind = "key", group = "alphanumeric", geometry = { iso = { row = row, col = col } } }
	for name, value in pairs(over or {}) do result[name] = value end
	return result
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout rows policy bounds (shared contract)", function()
		helpers.it("keeps only the character keys of ISO rows 1 to 4, left to right", function()
			local rows = Policy.keys({ keys = {
				B = key(1, 2), A = key(1, 1, { ahk_send = "" }), C = key(1, 3, { ahk_send = NULL }),
				Named = key(1, 4, { ahk_send = "{F1}" }), Zero = key(0, 1), Five = key(5, 1), Half = key(4, 9),
				Text = key("2", 1), Pad = key(2, 1, { group = "numpad" }), Mod = key(2, 2, { kind = "modifier" }),
				Bare = { kind = "key", group = "alphanumeric" }, Junk = "junk",
			} }, is_null)
			helpers.assert_eq(table.concat(rows.number_row, " "), "A B C")
			helpers.assert_eq(#rows.top_row, 0)
			helpers.assert_eq(#rows.home_row, 0)
			helpers.assert_eq(table.concat(rows.bottom_row, " "), "Half")
		end)

		helpers.it("refuses a registry without keys or without the null predicate", function()
			for _, registry in ipairs({ "registry", {}, { keys = "keys" } }) do
				local ok, failure = pcall(Policy.keys, registry, is_null)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find("physical-key registry", 1, true) ~= nil)
			end
			local ok, failure = pcall(Policy.keys, { keys = {} }, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("null predicate", 1, true) ~= nil)
		end)

		helpers.it("refuses an unknown row even when a switch carries its name", function()
			local ok, failure = pcall(Policy.emulates, { emulate_space_row = true }, "space_row")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "Unknown layout row: space_row")
			local refused, reason = pcall(Policy.emulates, nil, "top_row")
			helpers.assert_eq(refused, false)
			helpers.assert_contains(tostring(reason), "The layout row switch emulate_top_row is not a boolean.")
			helpers.assert_eq(Policy.emulates({ emulate_top_row = false }, "top_row"), false)
		end)

		helpers.it("reads the native row without an emulation, whatever the switches hold", function()
			helpers.assert_eq(Policy.number_row_source(false, nil), "native")
			helpers.assert_eq(Policy.number_row_source("yes", nil), "native")
		end)
	end)
end

return M
