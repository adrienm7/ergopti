--- tests/unit/ai/engine/bridge/test_bridge_keys.lua

--- ==============================================================================
--- MODULE: Bridge Key Routing Tests
--- DESCRIPTION:
--- Which physical keys the bridge takes from the application while predictions
--- show, and what navigation and Escape leave of the two typing contexts. A key
--- taken without acting is a lost keystroke, and a key acted on without being
--- taken reaches the application as well: both answers are asserted each time.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local TAB, RETURN, ENTER, F16 = 48, 36, 76, 106
local LEFT, RIGHT, DOWN, UP = 123, 124, 125, 126
local DIGITS = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 }
local INJECT = "expander.perform_text_replacement"

--- A world showing the given number of predictions, texts "p1", "p2"…
local function with_predictions(count, callback, options)
	with_world(function(world)
		world.predictions = {}
		for index = 1, count do world.predictions[index] = { deletes = 0, to_type = "p" .. index } end
		callback(world)
	end, options)
end

--- The text the last acceptance typed, or nil.
local function typed(world)
	local calls = world.calls_of("utils.emit_text")
	return calls[#calls] and calls[#calls][1] or nil
end

helpers.describe("AI bridge: keys while no prediction can take them", function()
	helpers.it("every key is the application's while an action is in flight", function()
		with_predictions(2, function(world)
			world.on["engine.handle_chain_signal"] = function() return true end
			world.quarantine()
			for _, key in ipairs({ TAB, RETURN, ENTER, F16, UP, DIGITS[1] }) do
				helpers.assert_eq(world.bridge.handle_llm_keys(key, {}, false), false)
			end
			helpers.assert_eq(world.count("engine.handle_chain_signal"), 0)
			helpers.assert_eq(world.count("engine.consume"), 0)
		end)
	end)

	helpers.it("the chain signal is taken by the engine even with nothing on screen", function()
		with_world(function(world)
			world.on["engine.handle_chain_signal"] = function(key) return key == F16 end
			helpers.assert_eq(world.bridge.handle_llm_keys(F16, {}, false), true)
			helpers.assert_eq(world.bridge.handle_llm_keys(TAB, {}, false), false)
		end)
	end)

	helpers.it("a prediction no longer visible takes no key", function()
		with_predictions(2, function(world)
			world.on["engine.is_visible"] = function() return false end
			for _, key in ipairs({ TAB, RETURN, UP, DIGITS[1] }) do
				helpers.assert_eq(world.bridge.handle_llm_keys(key, {}, false), false)
			end
			helpers.assert_eq(world.count("engine.consume") + world.count("engine.navigate"), 0)
		end)
	end)

	helpers.it("an unrelated key is the application's and closes nothing", function()
		with_predictions(2, function(world)
			helpers.assert_eq(world.bridge.handle_llm_keys(0, {}, false), false)
			helpers.assert_eq(world.count("engine.reset"), 0)
		end)
	end)

	helpers.it("a dictionary completion takes Tab alone", function()
		with_predictions(2, function(world)
			world.on["engine.local_suggestion_visible"] = function() return true end
			for _, key in ipairs({ RETURN, ENTER, UP, DIGITS[1] }) do
				helpers.assert_eq(world.bridge.handle_llm_keys(key, {}, false), false)
			end
			helpers.assert_eq(world.count("engine.consume") + world.count("engine.navigate"), 0)
			helpers.assert_eq(world.bridge.handle_llm_keys(TAB, {}, false), true)
			helpers.assert_eq(typed(world), "p1")
		end)
	end)
end)

helpers.describe("AI bridge: moving through the predictions", function()
	for _, case in ipairs({ { "Left", LEFT, -1 }, { "Up", UP, -1 }, { "Right", RIGHT, 1 }, { "Down", DOWN, 1 } }) do
		helpers.it(case[1] .. " with the navigation chord moves by " .. case[3], function()
			with_predictions(2, function(world)
				world.navigation_mods = { "alt" }
				helpers.assert_eq(world.bridge.handle_llm_keys(case[2], { alt = true }, false), true)
				helpers.assert_eq(#world.calls_of("engine.navigate"), 1)
				helpers.assert_eq(world.calls_of("engine.navigate")[1][1], case[3])
				helpers.assert_eq(world.logged("debug"), { string.format("Prediction navigation: %+d.", case[3]) })
				helpers.assert_eq(world.count("engine.reset"), 0)
			end)
		end)
	end

	helpers.it("an arrow with another chord, or over one prediction, is the application's", function()
		with_predictions(2, function(world)
			world.navigation_mods = { "alt" }
			helpers.assert_eq(world.bridge.handle_llm_keys(DOWN, {}, false), false)
			world.predictions[2] = nil
			helpers.assert_eq(world.bridge.handle_llm_keys(DOWN, { alt = true }, false), false)
			helpers.assert_eq(world.count("engine.navigate"), 0)
		end)
	end)
end)

helpers.describe("AI bridge: accepting with a key", function()
	for _, case in ipairs({ { "Tab", TAB, "Tab" }, { "Return", RETURN, "Return" }, { "Enter", ENTER, "Return" } }) do
		helpers.it(case[1] .. " accepts the highlighted prediction", function()
			with_predictions(3, function(world)
				world.current_index = 3
				helpers.assert_eq(world.bridge.handle_llm_keys(case[2], {}, false), true)
				helpers.assert_eq(typed(world), "p3")
				helpers.assert_eq(world.count("engine.reset"), 1, "an accepted prediction is reset once")
				helpers.assert_eq(world.logged("debug")[1], case[3] .. " — accepting prediction #3.")
			end)
		end)

		helpers.it(case[1] .. " accepts the first prediction when none is highlighted", function()
			with_predictions(2, function(world)
				world.current_index = nil
				helpers.assert_eq(world.bridge.handle_llm_keys(case[2], {}, false), true)
				helpers.assert_eq(typed(world), "p1")
			end)
		end)

		helpers.it(case[1] .. " with a modifier is the application's", function()
			with_predictions(2, function(world)
				helpers.assert_eq(world.bridge.handle_llm_keys(case[2], { shift = true }, false), false)
				helpers.assert_eq(world.count("engine.consume"), 0)
			end)
		end)

		helpers.it(case[1] .. " that could not be applied is still taken, and closes the tooltip", function()
			with_predictions(1, function(world)
				world.current_index = 2
				helpers.assert_eq(world.bridge.handle_llm_keys(case[2], {}, false), true)
				helpers.assert_nil(typed(world))
				helpers.assert_eq(world.count("engine.reset"), 1)
			end)
		end)
	end

	helpers.it("each digit with the validation chord accepts its own prediction, the tenth with 0", function()
		with_predictions(10, function(world)
			world.validation_mods = { "alt" }
			for index, key in ipairs(DIGITS) do
				world.clear()
				helpers.assert_eq(world.bridge.handle_llm_keys(key, { alt = true }, false), true)
				helpers.assert_eq(typed(world), "p" .. index)
				helpers.assert_eq(world.count("engine.reset"), 1)
				helpers.assert_eq(world.logged("debug")[1], "Direct selection — prediction #" .. index .. ".")
			end
		end)
	end)

	helpers.it("a digit with another chord, or beyond the predictions shown, is typed", function()
		with_predictions(2, function(world)
			world.validation_mods = { "alt" }
			helpers.assert_eq(world.bridge.handle_llm_keys(DIGITS[1], {}, false), false)
			helpers.assert_eq(world.bridge.handle_llm_keys(DIGITS[3], { alt = true }, false), false)
			helpers.assert_eq(world.count("engine.consume"), 0)
			helpers.assert_eq(world.bridge.handle_llm_keys(DIGITS[2], { alt = true }, false), true)
			helpers.assert_eq(typed(world), "p2")
		end)
	end)

	helpers.it("a digit whose injection fails is still taken, and closes the tooltip", function()
		with_predictions(1, function(world)
			world.on["engine.consume"] = function() return nil, nil end
			helpers.assert_eq(world.bridge.handle_llm_keys(DIGITS[1], {}, false), true)
			helpers.assert_eq(world.count(INJECT), 0)
			helpers.assert_eq(world.count("engine.reset"), 1)
		end)
	end)
end)

helpers.describe("AI bridge: Escape seen by the keymap", function()
	helpers.it("Escape needs an initialised bridge", function()
		with_world(function(world)
			world.tooltip_visible = true
			helpers.assert_eq(world.bridge.check_escape_reset(), false)
			world.assert_logged("error", "'check_escape_reset' called before M.init()")
		end, { init = false })
	end)

	for _, reset in ipairs({ true, false }) do
		local kept = reset and "" or "some text "
		local suffix = " (AI context reset preference: " .. tostring(reset) .. ")"

		helpers.it("is taken by a visible tooltip and revokes the hotstring buffer" .. suffix, function()
			with_world(function(world)
				world.bridge.set_llm_reset_on_nav(reset)
				world.clear()
				world.tooltip_visible = true
				helpers.assert_eq(world.bridge.check_escape_reset(), true)
				helpers.assert_eq({ world.state.buffer, world.state.start_is_word_boundary, world.state.llm_buffer },
					{ "", false, kept })
				helpers.assert_eq(world.count("engine.reset"), 1)
				helpers.assert_eq(world.logged("debug"), { "Escape — tooltip dismissed." })
			end)
		end)

		helpers.it("without a tooltip goes to the application and still ends the predictions" .. suffix, function()
			with_world(function(world)
				world.bridge.set_llm_reset_on_nav(reset)
				world.clear()
				helpers.assert_eq(world.bridge.check_escape_reset(), false)
				helpers.assert_eq({ world.state.buffer, world.state.llm_buffer }, { reset and "" or "text ", kept })
				helpers.assert_eq(world.count("engine.reset"), 1)
				helpers.assert_eq(world.logged("debug"), reset and { "Escape — buffer cleared." } or {})
			end)
		end)

		helpers.it("during an action is taken by a hotstring row alone" .. suffix, function()
			with_world(function(world)
				local action = world.show_hotstring()
				world.bridge.set_llm_reset_on_nav(reset)
				world.quarantine()
				world.hotstring_visible = true
				helpers.assert_eq(world.bridge.check_escape_reset(), true)
				helpers.assert_eq({ world.state.buffer, world.state.start_is_word_boundary, world.state.llm_buffer },
					{ "", false, kept })
				helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
				helpers.assert_eq(world.count("tooltip.hide_forced"), 0)
				helpers.assert_eq(world.count("engine.reset"), 0)
				helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), false)
			end)
		end)

		helpers.it("during an action, over anything else, goes to the application" .. suffix, function()
			with_world(function(world)
				world.bridge.set_llm_reset_on_nav(reset)
				world.quarantine()
				world.tooltip_visible = true
				helpers.assert_eq(world.bridge.check_escape_reset(), false)
				helpers.assert_eq({ world.state.buffer, world.state.llm_buffer }, { reset and "" or "text ", kept })
				helpers.assert_eq(world.count("tooltip.hide_forced_silent") + world.count("engine.reset"), 0)
			end)
		end)
	end
end)

helpers.describe("AI bridge: Escape over a tooltip with fewer operations", function()
	helpers.it("a tooltip without a hotstring reading takes nothing during an action", function()
		with_world(function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.check_escape_reset(), false)
		end, { without = { tooltip = { "is_hotstring_visible" } } })
	end)

	helpers.it("the row is hidden through the plain hide when there is no silent one", function()
		with_world(function(world)
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(world.bridge.check_escape_reset(), true)
			helpers.assert_eq(world.count("tooltip.hide_forced"), 1)
		end, { without = { tooltip = { "hide_forced_silent" } } })
	end)

	helpers.it("Escape stays taken when the row cannot be hidden", function()
		with_world(function(world)
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(world.bridge.check_escape_reset(), true)
		end, { without = { tooltip = { "hide_forced_silent", "hide_forced" } } })
		with_world(function(world)
			world.quarantine()
			world.hotstring_visible = true
			world.on["tooltip.hide_forced_silent"] = function() error("canvas broke") end
			helpers.assert_eq(world.bridge.check_escape_reset(), true)
		end)
	end)
end)

helpers.describe("AI bridge: navigation outside the predictions", function()
	helpers.it("navigation needs an initialised bridge", function()
		with_world(function(world)
			helpers.assert_nil(world.bridge.check_nav_reset())
			world.assert_logged("error", "'check_nav_reset' called before M.init()")
			helpers.assert_eq(world.count("engine.reset"), 0)
		end, { init = false })
	end)

	for _, reset in ipairs({ true, false }) do
		helpers.it("ends the predictions and keeps the AI context unless asked (" .. tostring(reset) .. ")", function()
			with_world(function(world)
				world.bridge.set_llm_reset_on_nav(reset)
				world.clear()
				world.bridge.check_nav_reset()
				helpers.assert_eq(world.count("engine.reset"), 1)
				helpers.assert_eq(world.state.llm_buffer, reset and "" or "some text ")
				helpers.assert_eq(world.state.llm_context_text, reset and "" or "some text ")
				helpers.assert_eq(world.state.buffer, "text ", "the caller owns the hotstring buffer")
				helpers.assert_eq(world.logged("debug"), {}, "no line may claim a context cleared when it is kept")
			end)
		end)
	end
end)
