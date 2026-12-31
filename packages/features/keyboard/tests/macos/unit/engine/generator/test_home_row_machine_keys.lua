--- tests/unit/keyboard/engine/generator/test_home_row_machine_keys.lua

--- ==============================================================================
--- MODULE: Home Row Keys For Karabiner (macOS)
--- DESCRIPTION:
--- The machine the rules are built from: nothing while nothing is on, its keys by
--- their Karabiner names, and the keys that wait behind a home row letter.
--- ==============================================================================

local helpers = require("tests.helpers")

local Keys = require("tap_hold.engine.home_row_keys")

local function settings(over)
	local read = Keys.read({ home_row = over }, nil, "tap_hold.toml")
	return read
end

local function read_cases()
	helpers.it("reports an array where a table belongs, and reads a table without a record of arrays", function()
		local Outdated = require("settings.engine.migration.outdated")
		local kept, told = Outdated.report_in_file, 0
		Outdated.report_in_file = function() told = told + 1 end
		local ok, err = pcall(function()
			local section = {}
			local document, counts = { home_row = section }, {}
			for _, shapes in ipairs({ false, {}, { arrays = {} }, { arrays = { [section] = true } } }) do
				told = 0
				Keys.read(document, shapes or nil, "f")
				counts[#counts + 1] = told
			end
			helpers.assert_eq(counts, { 0, 0, 0, 1 })
		end)
		Outdated.report_in_file = kept
		if not ok then error(err, 0) end
	end)

	helpers.it("lets go of its modifiers and one-shots when the session ends, while it is on", function()
		local function written(read)
			local names = {}
			Keys.let_go(read, function(name, value) names[#names + 1] = name:gsub("^ke_held_hr_", "") .. "=" .. value end)
			return table.concat(names, " ")
		end
		local all = "nested=0 armed=0 armed_ctrl=0 armed_shift=0 armed_alt=0 armed_super=0"
		helpers.assert_eq(written(settings({ enabled = true })), all)
		helpers.assert_eq(written(settings({ layer_one_shots = true })), all)
		helpers.assert_eq({ written(nil), written(settings({ enabled = false })) }, { "", "" })
	end)

	helpers.it("has no machine while neither the modifiers nor the one-shots are on", function()
		helpers.assert_eq(Keys.machine(nil, 100), nil)
		helpers.assert_eq(Keys.machine(settings({ enabled = false }), 100), nil)
		helpers.assert_eq(Keys.machine(settings({ enabled = true, keys = {} }), 100) == nil,
			next(settings({ enabled = true, keys = {} }).keys) == nil)
		local shots = Keys.machine(settings({ layer_one_shots = true }), 100)
		helpers.assert_eq({ shots ~= nil and shots.tap_hold }, { false })
		helpers.assert_true(Keys.machine(settings({ enabled = true }), 100).tap_hold)
	end)

	helpers.it("passes the lone tap window on, none being zero", function()
		local on = settings({ enabled = true })
		helpers.assert_eq({ Keys.machine(on, 120).lone_tap_ms, Keys.machine(on).lone_tap_ms }, { 120, 0 })
	end)

	helpers.it("makes the letters wait, and no key that holds a modifier or is left out", function()
		local codes = Keys.machine(settings({ enabled = true }), 0).codes
		helpers.assert_eq({ codes.a, codes.q, codes.semicolon }, { true, true, true })
		for _, never in ipairs({ "left_shift", "right_shift", "left_control", "left_option", "left_command",
			"caps_lock", "application", "keypad_1", "volume_increment" }) do
			helpers.assert_eq(codes[never], nil, never)
		end
		for code, value in pairs(codes) do helpers.assert_eq(value, true, code) end
	end)
end

helpers.describe("home row keys for Karabiner (mac-home-row-keys)", read_cases)

local Events = require("tap_hold.engine.home_row_events")

local function word_cases()
	helpers.it("writes its variables, terms and sums in Karabiner's words", function()
		local name = "ke_held_hr_x"
		helpers.assert_eq(Events.name("x"), name)
		helpers.assert_eq(Events.set_instant("x", 200),
			{ set_variable = { name = name, expression = "system.now.milliseconds + 199" } })
		helpers.assert_eq(Events.past("x"), { type = "expression_if", expression = "system.now.milliseconds >= " .. name .. " + 1" })
		helpers.assert_eq(Events.any_of("x", "y"), { type = "expression_if", expression = name .. " + ke_held_hr_y >= 1" })
	end)

	helpers.it("has one combination for each set of the four modifiers", function()
		helpers.assert_eq(Events.COMBINATIONS, 2 ^ #Events.MODIFIERS - 1)
		local chords = Events.chords("a", "x", 10)
		helpers.assert_eq({ #chords, #chords[15].modifiers, chords[15].conditions[1].value }, { 15, 4, 25 })
	end)
end

helpers.describe("home row words for Karabiner (mac-home-row-keys)", word_cases)
