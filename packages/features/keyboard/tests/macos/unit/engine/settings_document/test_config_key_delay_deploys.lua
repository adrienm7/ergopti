--- tests/unit/keyboard/engine/settings_document/test_config_key_delay_deploys.lua

--- ==============================================================================
--- MODULE: A Key's Own Delay, From The File To The Rules
--- DESCRIPTION:
--- tap_hold.toml holds seconds and Karabiner takes whole milliseconds: whatever
--- delay the user writes, on every keyboard or on one, no time of the built rules
--- is a fraction.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")
local Player = require("tests.support.keyboard.engine.keyboards_player")
local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields

local PAD = "046d_c31c"
local ESCAPE, SHIFT = "escape", "left_shift"

local function action(id, key) return { id = id, label = id, karabiner_to = key and { { key_code = key } } or {} } end
local ACTIONS = { action("none"), action("copy", "1"), action("cut", "2"), action("paste", "3"),
	action("ctrl", "left_control"), action("shift", "left_shift") }

local KEYS = {}
for index, id in ipairs({ ESCAPE, SHIFT }) do
	KEYS[index] = { id = id, label = id, from = { key_code = id, modifiers = { optional = { "any" } } } }
end

--- Loads a file and builds its rules.
--- @param body string What tap_hold.toml holds after its head.
--- @param rows string|nil Rows of [tap_holds] in config.toml, beside its switch.
--- @return table built { state, times = every time of the rules, taps, waits, said }
local function deploy(body, rows)
	local built = {}
	World.with(World.META .. body, "[tap_holds]\nenabled = true\n" .. (rows or ""), function(world)
		built.state = world.config.load_user_config(KEYS, {}, World.TAP_HOLD)
		built.said = World.said(world, "warn")
	end)
	local graph, err = Player.Generator.build_karabiner_json(built.state, ACTIONS, KEYS, {}, {},
		helpers.driver_root() .. "keyboard/data/", Player.TOKEN)
	helpers.assert_nil(err)
	built.taps, built.waits = Player.Generator.last_tap_timeouts(), Player.Generator.last_tap_waits()
	built.times = {}
	local function walk(value)
		for name, nested in pairs(value) do
			if type(nested) == "table" then walk(nested)
			elseif type(nested) == "number" then built.times[#built.times + 1] = nested
			elseif name == "expression" or name == "expression_if" then
				for number in nested:gmatch("%d+%.%d+") do built.times[#built.times + 1] = tonumber(number) end
			end
		end
	end
	walk(graph)
	return built
end

--- The rules hold this time, and no fraction.
local function assert_whole(built, expected)
	local held = false
	for _, ms in ipairs(built.times) do
		helpers.assert_eq(ms % 1, 0, tostring(ms))
		held = held or ms == expected
	end
	helpers.assert_true(held, "no rule holds " .. expected)
end

local function key(place, delay, more)
	return ("[%s]\ntap_action = \"copy\"\nhold_modifier = \"ctrl\"\ntime_activation_seconds = %s\n%s"):format(place, delay, more or "")
end

helpers.describe("a key's own delay between two milliseconds", function()
	helpers.it("deploys as the nearest whole one, however the file writes it", function()
		for _, delay in ipairs({ "0.3005", "3.005e-1", "0.300_5" }) do
			local built = deploy(key("tap_hold.keys.escape", delay))
			helpers.assert_eq(built.state.tap_hold_config.escape.timeout_ms, 300.5)
			helpers.assert_eq(built.taps.escape, 301)
			assert_whole(built, 301)
		end
	end)

	helpers.it("deploys whole in a tap-dance", function()
		local built = deploy(key("tap_hold.keys.escape", "0.3005", FIELDS.taps[2] .. " = \"cut\"\n"))
		helpers.assert_eq(built.waits, { escape = 602 })
		assert_whole(built, 301)
	end)

	helpers.it("deploys whole on a keyboard set apart, tap-dance included", function()
		local place = "keyboards." .. PAD .. ".keys.Escape"
		for _, more in ipairs({ "", FIELDS.taps[2] .. " = \"cut\"\n" }) do
			local built = deploy(key(place, "0.3005", more))
			helpers.assert_eq(built.state.keyboards_apart[PAD].keys.escape.timeout_ms, 300.5)
			helpers.assert_eq(built.taps.escape, 301)
			assert_whole(built, 301)
		end
	end)

	helpers.it("deploys whole beside the lone modifier window", function()
		for window, tap in pairs({ [0] = 301, [300] = 301, [500] = 500 }) do
			local built = deploy(key("tap_hold.keys.left_shift", "0.3005"),
				("lone_modifier_tap_max_ms = %d\n"):format(window))
			helpers.assert_eq(built.taps.left_shift, tap)
			assert_whole(built, tap)
		end
	end)

	helpers.it("a lone modifier window that is a fraction is named and not used", function()
		local built = deploy(key("tap_hold.keys.left_shift", "0.3"), "lone_modifier_tap_max_ms = 500.5\n")
		helpers.assert_eq(built.said, { World.outdated("tap_holds.lone_modifier_tap_max_ms", World.CONFIG,
			"a lone modifier tap window is 0 or a positive whole number of milliseconds; the canonical default is used") })
		assert_whole(built, built.taps.left_shift)
	end)
end)

helpers.describe("the global delay between two milliseconds (global-delay-fraction)", function()
	local ESCAPE_TAPS = "[tap_hold.keys.escape]\ntap_action = \"copy\"\nhold_modifier = \"ctrl\"\n"

	helpers.it("deploys as the nearest whole one, halves up, as on Linux and Windows", function()
		for delay, ms in pairs({ ["0.3005"] = 301, ["0.2504"] = 250, ["0.0014"] = 1, ["9.9996"] = 10000 }) do
			local built = deploy(("[tap_hold]\ntime_activation_seconds = %s\n%s"):format(delay, ESCAPE_TAPS))
			helpers.assert_eq({ built.said, built.taps.escape }, { {}, ms }, delay)
			assert_whole(built, ms)
		end
	end)

	helpers.it("deploys whole in a tap-dance, and beside the lone modifier window", function()
		local built = deploy("[tap_hold]\ntime_activation_seconds = 0.3005\n" .. ESCAPE_TAPS .. FIELDS.taps[2] .. " = \"cut\"\n")
		helpers.assert_eq(built.waits, { escape = 602 })
		assert_whole(built, 301)
		for window, tap in pairs({ [0] = 301, [301] = 301, [500] = 500 }) do
			built = deploy("[tap_hold]\ntime_activation_seconds = 0.3005\n[tap_hold.keys.left_shift]\ntap_action = \"copy\"\n"
				.. "hold_modifier = \"shift\"\n", ("lone_modifier_tap_max_ms = %d\n"):format(window))
			helpers.assert_eq(built.taps.left_shift, tap)
			assert_whole(built, tap)
		end
	end)
end)
