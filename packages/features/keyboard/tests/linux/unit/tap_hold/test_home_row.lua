--- tests/unit/keyboard/tap_hold/test_home_row.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers End To End (Linux)
--- DESCRIPTION:
--- The `[home_row]` table of a real tap_hold.toml, read by the real loader and
--- run by the real keyboard hook in front of the real tap-hold engine. The
--- shared corpus pins what the machine decides; this file pins what the desktop
--- receives, and that nothing the machine holds outlives a pause.
--- ==============================================================================

local helpers = require("tests.helpers")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
local EV_KEY = 1
local DOWN, UP, REPEAT = 1, 0, 2
local CAPS, SPACE, ESC, ALT_LAYER = 58, 57, 1, 56
local KEY_A, KEY_D, KEY_F, KEY_J, KEY_K, KEY_U, KEY_T = 30, 32, 33, 36, 37, 22, 20

local ON = "[home_row]\nenabled = true\n"
local ONE_SHOTS = "[home_row]\nlayer_one_shots = true\n"

--- Runs a stream on a fresh hook and manager configured by `text`.
--- @param text string The user's tap_hold.toml.
--- @param events table { code, value, at_ms, source|nil }, in order.
--- @param during function|nil during(manager, hook, code, value) as each key leaves.
--- @return string emitted "code:value …", table chars, table hook, table manager
local function run(text, events, during)
	local Fixture = require("tests.support.keyboard.tap_hold_fixture")
	local Hook = helpers.load_module("platform.input.keyboard_hook")
	local Manager = helpers.load_module("tap_hold.engine.manager")
	local dir = os.tmpname()
	os.remove(dir)
	os.execute('mkdir "' .. dir .. '"')
	require("tests.support.nav_layer_fixture").write(dir)
	for name, content in pairs({ ["tap_hold.toml"] = Fixture.with_preset(text), ["config.toml"] = Fixture.config(text) }) do
		local handle = assert(io.open(dir .. "/" .. name, "w"))
		handle:write(content)
		handle:close()
	end
	Manager.init({ keyboard_hook = Hook, execute_action = function() end, action_names = function() return {} end,
		on_text_injected = function() end, defaults_path = DEFAULTS, user_path = dir .. "/tap_hold.toml" })
	local emitted, chars, stream = {}, {}, {}
	for index, event in ipairs(events) do
		stream[index] = { type = EV_KEY, code = event[1], value = event[2], at_ms = event[3] }
	end
	Hook._test_drive(stream, {
		onEmitRaw = function(code, value)
			emitted[#emitted + 1] = code .. ":" .. value
			if during then during(Manager, Hook, code, value) end
			return true
		end,
		onChar = function(text_typed) chars[#chars + 1] = text_typed end,
	}, true)
	Manager._reset_for_test()
	os.execute('rm -rf "' .. dir .. '"')
	return table.concat(emitted, " "), chars
end

helpers.describe("home row modifiers (linux)", function()

	helpers.it("types a tapped letter, which the hotstrings see", function()
		local emitted, chars = run(ON, { { KEY_F, DOWN, 1000 }, { KEY_F, UP, 1080 } })
		helpers.assert_eq(emitted, "33:1 33:0")
		helpers.assert_eq(#chars, 1, "one character reached the text path")
	end)

	helpers.it("sends a real Shift for the index held under the other hand's key", function()
		helpers.assert_eq(run(ON, { { KEY_F, DOWN, 1000 }, { KEY_U, DOWN, 1040 }, { KEY_U, UP, 1090 }, { KEY_F, UP, 1120 } }),
			"42:1 22:1 22:0 42:0")
	end)

	helpers.it("sends a shortcut with the hand's two modifiers", function()
		helpers.assert_eq(run(ON, { { KEY_D, DOWN, 1000 }, { KEY_F, DOWN, 1030 }, { KEY_U, DOWN, 1080 }, { KEY_U, UP, 1120 },
			{ KEY_F, UP, 1150 }, { KEY_D, UP, 1160 } }), "29:1 42:1 22:1 22:0 42:0 29:0")
	end)

	helpers.it("sends the letters of a word at their key-downs", function()
		helpers.assert_eq(run(ON, { { KEY_U, DOWN, 1000 }, { KEY_F, DOWN, 1080 }, { KEY_U, UP, 1090 }, { KEY_J, DOWN, 1150 },
			{ KEY_F, UP, 1160 }, { KEY_J, UP, 1220 } }), "22:1 33:1 22:0 36:1 33:0 36:0")
	end)

	helpers.it("gives the tap-hold keys struck around a letter what they get without it", function()
		local streams = {
			{ { KEY_F, DOWN, 1000 }, { CAPS, DOWN, 1040 }, { KEY_F, UP, 1070 }, { CAPS, UP, 1130 } },
			{ { KEY_F, DOWN, 1000 }, { KEY_F, UP, 1060 }, { CAPS, DOWN, 1070 }, { CAPS, UP, 1150 } },
			{ { SPACE, DOWN, 1000 }, { KEY_F, DOWN, 1060 }, { SPACE, UP, 1080 }, { KEY_F, UP, 1130 } },
			{ { CAPS, DOWN, 1000 }, { KEY_J, DOWN, 1300 }, { CAPS, UP, 1330 }, { KEY_J, UP, 1400 } },
			{ { ALT_LAYER, DOWN, 1000 }, { KEY_J, DOWN, 1300 }, { KEY_J, UP, 1330 }, { ALT_LAYER, UP, 1400 } },
		}
		for index, stream in ipairs(streams) do
			helpers.assert_eq(run(ON, stream), run("", stream), "stream " .. index)
		end
	end)

	helpers.it("types a rolled Space after the letter", function()
		helpers.assert_eq(run(ON, { { KEY_F, DOWN, 1000 }, { SPACE, DOWN, 1060 }, { KEY_F, UP, 1080 }, { SPACE, UP, 1130 } }),
			"33:1 57:1 33:0 57:0")
	end)

	helpers.it("is a letter under a tap-hold modifier", function()
		helpers.assert_eq(run(ON, { { CAPS, DOWN, 1000 }, { KEY_F, DOWN, 1300 }, { KEY_F, UP, 1350 }, { CAPS, UP, 1400 } }),
			"29:1 33:1 33:0 29:0")
	end)

	helpers.it("holds the modifier once the delay has passed, and masks its lone release", function()
		-- The little finger is Super: alone, its release would open the launcher.
		helpers.assert_eq(run(ON, { { KEY_A, DOWN, 1000 }, { KEY_A, REPEAT, 1300 }, { KEY_A, UP, 2600 } }),
			"125:1 194:1 194:0 125:0")
	end)
end)

helpers.describe("home row modifiers (linux): the driver's own states", function()

	helpers.it("lets go of everything when the driver is paused", function()
		local paused = false
		local emitted = run(ON, { { KEY_F, DOWN, 1000 }, { KEY_U, DOWN, 1300 }, { KEY_U, UP, 1350 }, { KEY_F, UP, 1400 } },
			function(manager, _, code, value)
				if code == KEY_U and value == DOWN and not paused then
					paused = true
					manager.set_paused(true)
				end
			end)
		helpers.assert_true(paused, "the pause came while Shift was down")
		helpers.assert_eq(emitted, "42:1 22:1 42:0 22:0", "Shift goes up at the pause and F leaves no release behind")
	end)

	helpers.it("does nothing without the setting", function()
		helpers.assert_eq(run("", { { KEY_F, DOWN, 1000 }, { KEY_F, REPEAT, 1500 }, { KEY_F, UP, 1600 } }), "33:1 33:2 33:0")
	end)

	helpers.it("follows the user's own keys, hands and times", function()
		local text = ON .. "hold_ms = 400\n[home_row.keys]\nKeyF = \"ctrl\"\n[home_row.hands]\nKeyT = \"right\"\n"
		helpers.assert_eq(run(text, { { KEY_D, DOWN, 1000 }, { KEY_D, UP, 1050 } }), "32:1 32:0", "D holds nothing")
		helpers.assert_eq(run(text, { { KEY_F, DOWN, 1000 }, { KEY_T, DOWN, 1040 }, { KEY_T, UP, 1090 }, { KEY_F, UP, 1120 } }),
			"29:1 20:1 20:0 29:0", "T is the right hand's")
		helpers.assert_eq(run(text, { { KEY_F, DOWN, 1000 }, { KEY_K, DOWN, 1350 }, { KEY_F, UP, 1390 }, { KEY_K, UP, 1450 } }),
			"33:1 37:1 33:0 37:0", "350 ms is no hold yet")
	end)

	helpers.it("arms a one-shot modifier on the layer for the next key", function()
		-- Left Alt holds the navigation layer in the shipped keys.
		helpers.assert_eq(run(ONE_SHOTS, { { ALT_LAYER, DOWN, 1000 }, { KEY_D, DOWN, 1300 }, { KEY_D, UP, 1350 },
			{ ALT_LAYER, UP, 1500 }, { KEY_U, DOWN, 3000 }, { KEY_U, UP, 3050 }, { KEY_U, DOWN, 3100 }, { KEY_U, UP, 3150 } }),
			"29:1 29:0 29:1 22:1 22:0 29:0 22:1 22:0")
	end)

	helpers.it("forgets the armed modifier on Escape, which is not sent", function()
		helpers.assert_eq(run(ONE_SHOTS, { { ALT_LAYER, DOWN, 1000 }, { KEY_D, DOWN, 1300 }, { KEY_D, UP, 1350 },
			{ ALT_LAYER, UP, 1500 }, { ESC, DOWN, 2000 }, { ESC, UP, 2050 }, { KEY_U, DOWN, 3000 }, { KEY_U, UP, 3050 } }),
			"29:1 29:0 22:1 22:0")
	end)

	helpers.it("leaves the letters alone when only the one-shots are on", function()
		helpers.assert_eq(run(ONE_SHOTS, { { KEY_F, DOWN, 1000 }, { KEY_F, REPEAT, 1500 }, { KEY_F, UP, 1600 } }), "33:1 33:2 33:0")
	end)
end)

-- Space is its own key on a tap and has a hold: the engine that decides it checks
-- where each key came from, and a letter this stage held back comes late.
local SPACE_LAYER = "[tap_hold]\ninherit_defaults = false\n[tap_hold.keys.space]\nhold_layer = \"nav\"\n"
local SPACE_SHIFT = "[tap_hold]\ninherit_defaults = false\n[tap_hold.keys.space]\nhold_modifier = \"shift\"\n"

--- Drives streams on a session with the real reader and source ownership.
--- @param text string The user's tap_hold.toml.
--- @param streams table Each a list of { code, value, at_ms }.
--- @return table What the desktop received for each stream.
local function read_by_the_kernel(text, streams)
	local received = {}
	require("tests.support.core.input_owner_fixture").with_manager_session({ tap_hold_text = text, nav_fixture = true,
		action_names = {} }, function(session)
		for index, events in ipairs(streams) do
			local before, out = #session.rows, {}
			for _, event in ipairs(events) do session.edge("a", event[1], event[2], event[3]) end
			for row = before + 1, #session.rows do out[#out + 1] = session.rows[row][1] .. ":" .. session.rows[row][2] end
			received[index] = table.concat(out, " ")
		end
	end)
	return received
end

helpers.describe("home row modifiers (linux): beside a typing key with a hold", function()

	helpers.it("types and shortcuts as without that key", function()
		local got = read_by_the_kernel(SPACE_SHIFT .. ON, {
			{ { KEY_F, DOWN, 1000 }, { KEY_F, UP, 1080 } },
			{ { KEY_D, DOWN, 2000 }, { KEY_U, DOWN, 2040 }, { KEY_U, UP, 2090 }, { KEY_D, UP, 2120 } },
			{ { KEY_F, DOWN, 3000 }, { KEY_J, DOWN, 3060 }, { KEY_F, UP, 3090 }, { KEY_J, UP, 3140 } },
		})
		helpers.assert_eq(got[1], "33:1 33:0")
		helpers.assert_eq(got[2], "29:1 22:1 22:0 29:0")
		helpers.assert_eq(got[3], "33:1 36:1 33:0 36:0")
	end)

	helpers.it("leaves the letters around a Space to the order of the releases", function()
		local streams = {
			{ { SPACE, DOWN, 1000 }, { KEY_F, DOWN, 1060 }, { SPACE, UP, 1090 }, { KEY_F, UP, 1140 } },
			{ { SPACE, DOWN, 3000 }, { KEY_F, DOWN, 3060 }, { KEY_F, UP, 3120 }, { SPACE, UP, 3180 } },
			{ { KEY_F, DOWN, 5000 }, { SPACE, DOWN, 5060 }, { KEY_F, UP, 5080 }, { SPACE, UP, 5130 } },
		}
		local without, with = read_by_the_kernel(SPACE_SHIFT, streams), read_by_the_kernel(SPACE_SHIFT .. ON, streams)
		for index = 1, #streams do helpers.assert_eq(with[index], without[index], "stream " .. index) end
	end)

	helpers.it("types the letter struck right after a Space that may still be its layer", function()
		local typed = { { SPACE, DOWN, 1000 }, { KEY_D, DOWN, 1060 }, { SPACE, UP, 1090 }, { KEY_D, UP, 1140 } }
		local armed = { { SPACE, DOWN, 3000 }, { KEY_D, DOWN, 3900 }, { KEY_D, UP, 3950 }, { SPACE, UP, 4000 },
			{ KEY_U, DOWN, 5000 }, { KEY_U, UP, 5050 } }
		local got = read_by_the_kernel(SPACE_LAYER .. ONE_SHOTS, { typed, armed })
		helpers.assert_eq(got[1], "57:1 57:0 32:1 32:0")
		helpers.assert_eq(got[2], "29:1 29:0 29:1 22:1 22:0 29:0", "held for its layer, D arms Ctrl")
	end)
end)
