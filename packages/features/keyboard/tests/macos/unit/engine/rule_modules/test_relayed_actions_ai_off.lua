--- tests/unit/keyboard/engine/rule_modules/test_relayed_actions_ai_off.lua

--- ==============================================================================
--- MODULE: The Relay While The AI Is Off
--- DESCRIPTION:
--- The hotkeys that hear Karabiner's numbers are held for the actions that can
--- run: an AI action alone does not hold them while the AI is off. The numbers
--- never depend on the switch, since rules built before it are still read after.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "keyboard.engine.runtime.relayed_actions"
local ENGINE, GATE = "ai.engine.prediction.engine", "shortcuts.engine.ai_actions"
local CATALOGUE = { { id = "none" }, { id = "copy" } }
local AI = "llm_generate_prediction"

--- Runs body(relay, switch) with three actions on offer; switch.on is the AI's.
local function with_relay(body)
	helpers.with_fresh_modules({ MODULE, ENGINE, GATE, "core.logger.engine.logger" }, function()
		local switch = { on = false }
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded[ENGINE] = { get_llm_enabled = function() return switch.on end }
		local relay = require(MODULE)
		relay.provide(function()
			return { get_hotstring_action_choices = function() return { { value = AI }, { value = "track_play" } } end }
		end)
		body(relay, switch)
	end)
end

--- One keyboard with a key and a chord.
local function pad(binding, tap)
	return { pad = { keys = { KeyA = binding }, definitions = {}, chords = { { name = "ctrl_KeyB", tap = tap } } } }
end

helpers.describe("Relayed actions: the hotkeys while the AI is off (relayed-actions-ai-off)", function()
	helpers.it("are held only for an action that can run", function()
		with_relay(function(relay, switch)
			for _, case in ipairs({
				{ pad({ tap = AI, hold = "none" }, "none"), false }, { pad({ tap = "none", tap_action_2 = AI }, "copy"), false },
				{ pad({ tap = "copy" }, AI), false }, { pad({ tap = "track_play" }, AI), true }, { pad({ tap = AI }, "track_play"), true },
			}) do
				switch.on = false
				helpers.assert_eq(relay.wanted(case[1], CATALOGUE), case[2], "off: " .. helpers.inspect(case[1]))
				switch.on = true
				helpers.assert_eq(relay.wanted(case[1], CATALOGUE), true, "on: " .. helpers.inspect(case[1]))
			end
		end)
	end)

	helpers.it("read the same numbers on and off", function()
		with_relay(function(relay, switch)
			local off = { relay.complete({})[AI], relay.complete({}).track_play }
			switch.on = true
			helpers.assert_eq({ relay.complete({})[AI], relay.complete({}).track_play }, off)
			helpers.assert_eq(#off, 2)
		end)
	end)

	helpers.it("leave the user's bindings as they are written", function()
		with_relay(function(relay)
			local keyboards = pad({ tap = AI, hold = "none", timeout_ms = 300 }, AI)
			local written = helpers.inspect(keyboards)
			helpers.assert_eq(relay.armed(keyboards), { pad = { keys = { KeyA = { tap = "none", hold = "none", timeout_ms = 300 } },
				definitions = {}, chords = {} } })
			helpers.assert_eq(helpers.inspect(keyboards), written)
			helpers.assert_nil(relay.armed(nil))
		end)
	end)
end)
