--- tests/unit/keyboard/engine/generator_build/test_generator_build_key_delays.lua

--- ==============================================================================
--- MODULE: How Long Each Key Waits for Its Tap
--- DESCRIPTION:
--- A key takes its own delay, or the global one, or the lone modifier window
--- when that is longer; a delay out of bounds is not deployed. The field check
--- and the copy watch read the same numbers back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local MAX_MS = require("keyboard.engine.runtime.defaults").tap_hold_max_timeout_ms

--- Builds one key and gives the tap timeout its rule carries and the one reported.
--- @param key_code string
--- @param binding table
--- @param fields table|nil State fields.
--- @return number|nil deployed Milliseconds in the rule.
--- @return number reported Milliseconds M.last_tap_timeouts gives.
local function delays(key_code, binding, fields)
	local deployed, reported
	World.with(function(world)
		local state = World.state(fields)
		state.tap_hold_config = { [key_code] = binding }
		local rules = world.build({ keys = { World.key(key_code, "Key") }, state = state }).rules
		for _, line in ipairs(World.lines(rules)) do
			if line:sub(1, 5) == "Key: " then deployed = tonumber(line:match("tap=(%d+)")) end
		end
		reported = world.Generator.last_tap_timeouts()[key_code]
	end)
	return deployed, reported
end

-- The key's own delay, and the one deployed.
local OWN = {
	{ 350, 350, "its own delay" }, { 1, 1, "the shortest delay" }, { MAX_MS, MAX_MS, "the longest delay" },
	{ MAX_MS + 1, 200, "a delay past the longest" }, { 0, 200, "no delay" }, { -5, 200, "a negative delay" },
	{ 0 / 0, 200, "no number" }, { "350", 200, "a text" }, { 350.4, 350, "a delay just above a millisecond" },
	{ 350.5, 351, "a delay between two milliseconds" }, { 0.2, 1, "a delay under a millisecond" },
}

helpers.describe("the delay of a tap-hold key", function()
	for _, case in ipairs(OWN) do
		helpers.it("is " .. case[2] .. " for " .. case[3], function()
			local deployed, reported = delays("caps_lock", { tap = "escape", hold = "layer", timeout_ms = case[1] })
			helpers.assert_eq(deployed, case[2])
			helpers.assert_eq(reported, case[2])
			helpers.assert_eq(math.type(deployed), "integer", "Karabiner takes whole milliseconds")
		end)
	end

	-- name, key, binding, window, the delay deployed.
	for _, case in ipairs({
		{ "a modifier pressed alone taps up to the window", "caps_lock", { tap = "escape", hold = "cmd" }, 500, 500 },
		{ "a delay of its own longer than the window wins", "caps_lock",
			{ tap = "escape", hold = "cmd", timeout_ms = 700 }, 500, 700 },
		{ "a delay of its own shorter than the window gives way", "caps_lock",
			{ tap = "escape", hold = "cmd", timeout_ms = 100 }, 500, 500 },
		{ "a window as long as the global delay replaces a shorter one of its own", "caps_lock",
			{ tap = "escape", hold = "cmd", timeout_ms = 100 }, 200, 200 },
		{ "a window shorter than the global delay changes nothing", "caps_lock", { tap = "escape", hold = "cmd" }, 150, 200 },
		{ "a window of nothing keeps the global delay", "caps_lock", { tap = "escape", hold = "cmd" }, 0, 200 },
		{ "a key that holds no modifier ignores the window", "caps_lock", { tap = "escape", hold = "layer" }, 500, 200 },
	}) do
		helpers.it(case[1], function()
			local deployed, reported = delays(case[2], case[3], { lone_modifier_tap_max_ms = case[4] })
			helpers.assert_eq(deployed, case[5])
			helpers.assert_eq(reported, case[5])
		end)
	end

	helpers.it("ignores the window an older release's settings do not have", function()
		helpers.assert_eq((delays("caps_lock", { tap = "escape", hold = "cmd" })), 200)
	end)
end)

helpers.describe("the timers of a key's rule", function()
	--- The rule of one key.
	--- @param key_code string
	--- @param binding table
	--- @param window number The lone modifier window.
	--- @return string line
	local function rule_of(key_code, binding, window)
		return World.rules_named({ keys = { World.key(key_code, "Key") },
			state = World.state({ tap_hold_config = { [key_code] = binding }, lone_modifier_tap_max_ms = window }) }, "Key: ")[1]
	end

	helpers.it("are none for a tap that is the hold, unless the window is longer", function()
		local same = { tap = "cmd", hold = "cmd" }
		helpers.assert_nil(rule_of("caps_lock", same, 150):find("tap=", 1, true))
		helpers.assert_contains(rule_of("caps_lock", same, 500), "| tap=500")
	end)

	helpers.it("leave the last of several taps without a least duration", function()
		local second = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]
		local line = rule_of("fn", { [second] = "tab" }, 0)
		helpers.assert_contains(line, "| alone: tab | up:")
		helpers.assert_nil(line:find("tap_min", 1, true))
	end)
end)

helpers.describe("the delays of the last build", function()
	helpers.it("are none before any build, and a copy after it", function()
		World.with(function(world)
			helpers.assert_nil(world.Generator.last_tap_timeouts())
			helpers.assert_eq(next(world.Generator.last_tap_waits()), nil)
			world.build({ keys = { World.key("tab", "Tab"), World.key("caps_lock", "Caps") },
				state = World.state({ tap_hold_config = { tab = { tap = "escape", timeout_ms = 300 } } }) })
			local first = world.Generator.last_tap_timeouts()
			helpers.assert_true(helpers.deep_equal(first, { tab = 300, caps_lock = 200 }))
			first.tab = 1
			helpers.assert_eq(world.Generator.last_tap_timeouts().tab, 300)
		end)
	end)

	helpers.it("say how long a key with several taps waits for the next one", function()
		World.with(function(world)
			local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields
			local dance = { tap = "escape", hold = "cmd", timeout_ms = 300, [fields.taps[2]] = "tab" }
			world.build({ keys = { World.key("caps_lock", "Caps"), World.key("tab", "Tab") },
				state = World.state({ tap_hold_config = { caps_lock = dance } }) })
			local waits = world.Generator.last_tap_waits()
			helpers.assert_true(type(waits.caps_lock) == "number" and waits.caps_lock >= 300)
			helpers.assert_nil(waits.tab, "a key with one tap waits for nothing")
			waits.caps_lock = 1
			helpers.assert_true(world.Generator.last_tap_waits().caps_lock >= 300)
		end)
	end)

	helpers.it("stay those of the deployed graph when a build is refused", function()
		World.with(function(world)
			world.build({ keys = { World.key("tab", "Tab") } })
			world.build({ keys = { World.key("caps_lock", "Caps") }, state = World.state({ tap_hold_timeout_ms = 0 }) })
			helpers.assert_true(helpers.deep_equal(world.Generator.last_tap_timeouts(), { tab = 200 }))
		end)
	end)
end)

helpers.describe("a key bound to an action that is gone", function()
	helpers.it("is the only one the log warns of", function()
		World.with(function(world)
			world.build({ keys = { World.key("tab", "Tab key"), World.key("caps_lock", "Caps") },
				state = World.state({ tap_hold_config = { tab = { tap = "escape", hold = "cmd" } } }) })
			helpers.assert_nil(table.concat(world.logs, "\n"):find("warn ", 1, true))
		end)
	end)

	helpers.it("falls back to nothing and says which slot", function()
		World.with(function(world)
			local built = world.build({ keys = { World.key("tab", "Tab key") },
				state = World.state({ tap_hold_config = { tab = { tap = "gone", hold = "lost" } } }) })
			helpers.assert_contains(table.concat(World.lines(built.rules), "\n"), "Tab key: passthrough (variable tracked)")
			World.expect(world.logs, {
				"debug karabiner: Action 'layer': prepended F20 sentinel to nav-layer activation.",
				"debug karabiner: Action 'layer_cmd': prepended F20 sentinel to nav-layer activation.",
				"info karabiner: Prepended F20 sentinel to 2 nav-layer-activating action(s).",
				"info karabiner: Inserted the F19 exit sentinel into 2 nav-layer-deactivating event list(s).",
				"warn karabiner: Unknown tap action 'gone' for key 'tab' — falling back to none.",
				"warn karabiner: Unknown hold action 'lost' for key 'tab' — falling back to none.",
				"debug karabiner: Building config: tap/hold=200 ms, simultaneous=100 ms, symmetric=false, 3 rule(s).",
			})
		end)
	end)
end)
