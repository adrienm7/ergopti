--- tests/unit/keyboard/engine/generator/test_home_row_small_parts.lua

--- ==============================================================================
--- MODULE: Home Row And Set-Apart Keys, Their Small Parts (macOS)
--- DESCRIPTION:
--- The words the home row rules are written in, what the home row reads while it
--- is off, and which keys named by their HID usage a keyboard may set apart.
--- ==============================================================================

local helpers = require("tests.helpers")

local Events = require("tap_hold.engine.home_row_events")
local Keys = require("tap_hold.engine.home_row_keys")

local X = "ke_held_hr_x"

helpers.describe("Home row words (home-row-small-parts)", function()
	helpers.it("sets, adds to and sums variables", function()
		helpers.assert_eq(Events.set("x", 3), { set_variable = { name = X, value = 3 } })
		helpers.assert_eq(Events.add("x", -2), { set_variable = { name = X, expression = X .. " + -2" } })
		helpers.assert_eq(Events.copy_of("x", "y", "z", 16),
			{ set_variable = { name = X, expression = "ke_held_hr_y + ke_held_hr_z + 16" } })
	end)

	helpers.it("reads variables and the terms they end", function()
		helpers.assert_eq(Events.is("x", 1), { type = "variable_if", name = X, value = 1 })
		helpers.assert_eq(Events.is_not("x", 1), { type = "variable_unless", name = X, value = 1 })
		helpers.assert_eq(Events.compare("x", "<=", 4), { type = "expression_if", expression = X .. " <= 4" })
		helpers.assert_eq(Events.before("x"), { type = "expression_if", expression = "system.now.milliseconds <= " .. X })
	end)

	helpers.it("names the modifiers of each combination in one order", function()
		local seen = {}
		for index, combination in ipairs({ 0, 1, 2, 4, 8, 15 }) do
			seen[index] = table.concat(Events.names_of(combination), "+")
		end
		helpers.assert_eq(seen, { "", "left_control", "left_shift", "left_option", "left_command",
			"left_control+left_shift+left_option+left_command" })
	end)

	helpers.it("gives an event its conditions, each its own copy", function()
		local condition, own = Events.is("x", 1), Events.is("y", 2)
		local list = Events.extend({}, { { key_code = "a", conditions = { own } }, { key_code = "b" } }, condition)
		helpers.assert_eq(list, { { key_code = "a", conditions = { own, condition } }, { key_code = "b", conditions = { condition } } })
		list[1].conditions[2].name = "renamed"
		helpers.assert_eq({ condition.name, list[2].conditions[1].name }, { X, X })
	end)
end)

helpers.describe("Home row machine while it is off (home-row-small-parts)", function()
	helpers.it("reads no file, so a Mac without the feature pays nothing for it", function()
		local settings = Keys.read({}, nil, "tap_hold.toml")
		settings.enabled, settings.layer_one_shots = false, false
		local SharedFile = require("core.fs.adapters.shared_file")
		local read, asked = SharedFile.read, {}
		SharedFile.read = function(path)
			asked[#asked + 1] = path
			return read(path)
		end
		local ok, machine = pcall(Keys.machine, settings, 100)
		SharedFile.read = read
		assert(ok, machine)
		helpers.assert_nil(machine)
		helpers.assert_eq(asked, {})
	end)
end)

helpers.describe("Keys set apart by their HID usage (home-row-small-parts)", function()
	helpers.it("takes any key of the keyboard page but its eight modifiers", function()
		local Apart = require("tap_hold.engine.keyboards_apart")
		local stored = {}
		for _, usage in ipairs({ "00df", "00e0", "00e7", "00e8" }) do stored["usage_0007_" .. usage] = { tap_action = "copy" } end
		stored.usage_000c_00e7 = { tap_action = "copy" }
		local read = Apart.read({ keyboards = { ["046d_c31c"] = { keys = stored } } }, nil, {}, "u.toml")
		local taken = {}
		for index, definition in ipairs(read["046d_c31c"].definitions) do
			taken[index] = definition.id .. " " .. (definition.from.key_code or definition.from.consumer_key_code)
		end
		helpers.assert_eq(taken, { "usage_0007_00df 223", "usage_0007_00e8 232", "usage_000c_00e7 231" })
	end)
end)
