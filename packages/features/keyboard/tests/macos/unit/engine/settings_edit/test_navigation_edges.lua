--- tests/unit/keyboard/engine/settings_edit/test_navigation_edges.lua

--- ==============================================================================
--- MODULE: The Edges Of A Navigation Inventory
--- DESCRIPTION:
--- The values just inside and just outside what an inventory accepts: the
--- smallest delay, a catalogue without its first entry, a number where a table
--- belongs, a layer one keyboard alone reaches, and an empty slot.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.navigation_inventory_fixture"] = nil
local Fixture = require("tests.support.keyboard.navigation_inventory_fixture")
local set = Fixture.set

--- Replaces one catalogue, or one field of its first entry that has it.
local function catalogue(name, value)
	return function(desk) return set(desk.remap, name, value) end
end

--- Puts a number in a place of the catalogue.
local function numbered(name, reach, field)
	return function(desk) return set(reach(desk.remap[name]), field, 7) end
end





helpers.describe("the edges of a navigation inventory", function()
	helpers.it("accept the smallest delay and a layer only one keyboard reaches", function()
		Fixture.with_inventory(function(desk)
			desk.state.tap_hold_config.left_shift.timeout_ms = 1
			helpers.assert_eq(desk.capture().codes, Fixture.CODES)
			desk.state.tap_hold_config = { left_shift = { tap = "copy", hold = "none" } }
			helpers.assert_eq(desk.capture().codes, {})
			desk.state.keyboards_apart = { ["046d_c31c"] = { keys = { left_shift = { tap = "none", hold = "layer" } }, chords = {} } }
			helpers.assert_eq(desk.capture().codes, Fixture.CODES)
		end)
	end)

	helpers.it("read an empty slot as the action named none", function()
		Fixture.with_inventory(function(desk)
			desk.state.tap_hold_config = {}
			desk.remap.AVAILABLE_ACTIONS[1].karabiner_to = { { set_variable = { name = "layer_active", value = 1 } } }
			desk.remap.MOD_COMBOS = { { id = "left_pair" } }
			for _, field in ipairs({ "tap", "hold", "combo" }) do
				local binding = { tap = "copy", hold = "copy", combo = "copy" }
				desk.state.mod_combos_config = { left_pair = binding }
				helpers.assert_eq(desk.capture().codes, {}, field)
				binding[field] = nil
				helpers.assert_eq(desk.capture().codes, Fixture.CODES, field)
			end
		end)
	end)

	helpers.it("refuse a catalogue without its first entry", function()
		Fixture.assert_each_refuses({
			keys = catalogue("TAP_HOLD_KEYS", { [2] = { id = "a" }, [3] = { id = "b" } }),
			pairs = catalogue("MOD_COMBOS", { [2] = { id = "a" }, [3] = { id = "b" } }),
			actions = catalogue("AVAILABLE_ACTIONS", { [2] = { id = "a" }, [3] = { id = "b" } }),
		})
	end)

	helpers.it("refuse a number where a table belongs", function()
		local function itself(rows) return rows end
		local function first(rows) return rows[1] end
		local function copy(rows) return rows[2] end
		Fixture.assert_each_refuses({
			keys = catalogue("TAP_HOLD_KEYS", 7), pairs = catalogue("MOD_COMBOS", 7),
			halves = catalogue("NON_CANONICAL_COMBOS", 7), actions = catalogue("AVAILABLE_ACTIONS", 7),
			key = numbered("TAP_HOLD_KEYS", itself, 1), pair = numbered("MOD_COMBOS", itself, 1),
			action = numbered("AVAILABLE_ACTIONS", itself, 1),
			key_from = numbered("TAP_HOLD_KEYS", first, "from"),
			events = numbered("AVAILABLE_ACTIONS", copy, "karabiner_to"),
			event = numbered("AVAILABLE_ACTIONS", function(rows) return rows[2].karabiner_to end, 1),
			variable = numbered("AVAILABLE_ACTIONS", function(rows) return rows[2].karabiner_to[2] end, "set_variable"),
			settings = function(desk) return set(desk.state, "tap_hold_config", 7) end,
			observation = function(desk) return set(desk, "observation", function() return 7 end) end,
			codes = function(desk)
				return set(desk, "observation", function()
					return { codes = 7, current = function() return true end, sealed = function() return true end }
				end)
			end,
			source = function(desk) return set(desk, "loaded", function() return desk.state, "ok", 7 end) end,
		})
	end)
end)

helpers.describe("a save that no navigation inventory follows", function()
	helpers.it("is ignored without a compilation, and by one that was replaced", function()
		Fixture.with_inventory(function(desk)
			local ports, transaction, receipt = desk.ports, { kind = "enabling" }, {}
			transaction.file = receipt
			desk.state.enabled = false
			local leave = desk.force("_enabled_transition", transaction)
			ports.finish_enable_save(nil, transaction, ports.save, ports.write, true, receipt)
			helpers.assert_nil(ports.record)

			local replaced = desk.prepare()
			local current = desk.prepare()
			ports.finish_enable_save(replaced, transaction, ports.save, ports.write, true, receipt)
			helpers.assert_nil(replaced.enable_receipt, "the replaced compilation owns no save")
			ports.finish_enable_save(current, transaction, ports.save, ports.write, true, receipt)
			helpers.assert_true(current.enable_receipt == receipt)
			leave()
		end)
	end)
end)
