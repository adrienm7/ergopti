--- tests/unit/hotstrings/engine/common/rules/test_bulk_scope_refusals.lua

--- The plan of a bulk enable or disable, and every request it refuses whole.
local helpers = require("tests.helpers")
local Bulk = require("hotstrings.engine.bulk_scope")

local INVENTORY = { rolls = { "a", "b" }, symbols = { "s" }, empty = {} }

--- Asserts one refused request and its stable reason.
local function refused(reason, inventory, targets, enabled, bound)
	local plan, why = Bulk.plan(inventory, targets, enabled, bound)
	helpers.assert_nil(plan, reason)
	helpers.assert_eq(why, reason)
end

helpers.describe("common bulk scope: the plan", function()
	helpers.it("lists each category then its sections with the explicit target", function()
		helpers.assert_eq(Bulk.plan(INVENTORY, { "rolls", "empty" }, false), {
			{ group = "rolls", enabled = false }, { group = "rolls", section = "a", enabled = false },
			{ group = "rolls", section = "b", enabled = false }, { group = "empty", enabled = false },
		})
	end)

	helpers.it("opens the gate of a bound section once, and never closes it", function()
		local bound = { { group = "rolls", section = "a" }, { group = "rolls", section = "b" } }
		helpers.assert_eq(Bulk.plan(INVENTORY, {}, true, bound), {
			{ group = "rolls", enabled = true }, { group = "rolls", section = "a", enabled = true },
			{ group = "rolls", section = "b", enabled = true },
		})
		helpers.assert_eq(Bulk.plan(INVENTORY, {}, false, { bound[1] }),
			{ { group = "rolls", section = "a", enabled = false } })
	end)

	helpers.it("does not repeat a section its selected category already covers", function()
		local plan = Bulk.plan(INVENTORY, { "symbols" }, true, { { group = "symbols", section = "s" } })
		helpers.assert_eq(plan, { { group = "symbols", enabled = true },
			{ group = "symbols", section = "s", enabled = true } })
	end)
end)

helpers.describe("common bulk scope: refusals", function()
	helpers.it("refuses a malformed request", function()
		refused("invalid-request", nil, { "rolls" }, true)
		refused("invalid-request", INVENTORY, { "rolls" }, "true")
		refused("invalid-request", INVENTORY, "rolls", true)
		refused("invalid-request", INVENTORY, { "rolls" }, true, "x")
		-- A hole plus a stray key counts as many entries as the array's length.
		for _, stray in ipairs({ "name", 0, 1.5 }) do
			local holed = { nil, "rolls" }
			holed[stray] = "rolls"
			refused("invalid-request", INVENTORY, holed, true)
		end
		refused("invalid-request", INVENTORY, { "rolls", extra = "symbols" }, true)
		refused("empty-scope", INVENTORY, {}, true)
	end)

	helpers.it("refuses a category that cannot be addressed, is unknown or is repeated", function()
		refused("invalid-category", { ["a.b"] = {} }, { "a.b" }, true)
		refused("invalid-category", { [""] = {} }, { "" }, true)
		refused("invalid-category", INVENTORY, { 4 }, true)
		refused("invalid-category", INVENTORY, { "rolls", "rolls" }, true)
		refused("unknown-category", INVENTORY, { "nope" }, true)
	end)

	helpers.it("refuses a section inventory it cannot address one by one", function()
		for _, names in ipairs({ { "a", "a" }, { "-" }, { "a.b" }, { "" }, { 3 } }) do
			refused("invalid-section", { x = names }, { "x" }, true)
			refused("invalid-section", { x = names }, {}, true, { { group = "x", section = "a" } })
		end
	end)

	helpers.it("refuses a bound leaf that names nothing in the inventory or twice", function()
		local leaf = { group = "rolls", section = "a" }
		for _, bad in ipairs({ "rolls", { section = "a" }, { group = "rolls" },
			{ group = "rolls", section = "a.b" }, { group = "rolls", section = "-" },
			{ group = "rolls", section = "zz" } }) do
			refused("invalid-section", INVENTORY, {}, true, { bad })
		end
		refused("unknown-category", INVENTORY, {}, true, { { group = "nope", section = "a" } })
		refused("invalid-section", INVENTORY, {}, true, { leaf, leaf })
	end)
end)
