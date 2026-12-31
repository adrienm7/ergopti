--- tests/unit/hotstrings/engine/expander/typing/test_tap_hold_and_one_shot.lua

--- ==============================================================================
--- MODULE: Keymap Tap-Hold Markers And One-Shot Shift
--- DESCRIPTION:
--- What a tap-hold marker does to the typed word, which shortcuts belong to a
--- held modifier, when a one-shot Shift arms and what a few settings publish.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local Sentinels = require("hotstrings.engine.expander.control_sentinels")

--- Sends one marker to the keymap.
local function marker(w, signal, flags) w.keymap.observe_tap_hold_signal(signal, flags) end

helpers.describe("keymap tap-hold command marker", function()
	it("starts a new word at once and says so after the callback", function()
		for resets, word in pairs({ [true] = "yes", [false] = "no" }) do
			World.with(function(w)
				w.keymap.set_tap_hold_resets_word(resets)
				w.type("ab")
				w.clear()
				marker(w, Sentinels.TAP_HOLD_COMMAND)
				helpers.assert_eq(w.state.buffer, resets and "" or "ab")
				helpers.assert_eq(w.state.start_is_word_boundary, resets and true or w.state.start_is_word_boundary)
				helpers.assert_eq(w.deferred[1].label ~= "", true)
				w.run_deferred()
				helpers.assert_eq(w.logged("debug", "marker received (word reset: " .. word .. ")."), 1)
			end)
		end
	end)

	it("keeps only the modifiers both holds saw as the hand's own", function()
		for _, flag in ipairs({ "cmd", "ctrl", "alt" }) do
			World.with(function(w)
				marker(w, Sentinels.TAP_HOLD_MODIFIER, { [flag] = true })
				marker(w, Sentinels.TAP_HOLD_MODIFIER, { [flag] = true })
				w.keymap.observe_modifier_edge({ [flag] = true })
				helpers.assert_eq(w.state.tap_hold_modifier_hand, nil, flag .. " is the hand's own")
			end)
			World.with(function(w)
				marker(w, Sentinels.TAP_HOLD_MODIFIER, {})
				marker(w, Sentinels.TAP_HOLD_MODIFIER, { [flag] = true })
				w.keymap.observe_modifier_edge({ [flag] = true })
				helpers.assert_eq(w.state.tap_hold_modifier_hand ~= nil, true, flag .. " is the hold's")
			end)
		end
	end)
end)

helpers.describe("keymap one-shot Shift", function()
	--- A started keymap whose one-shot owner records each delay it is armed with.
	local function with_one_shot(timeout, body)
		local armed = {}
		local remap = { get_sticky_timeout = function() return timeout end }
		World.with({ modules = {
			["keyboard.engine"] = remap,
			["keyboard.adapters.one_shot_shift"] = { new = function()
				return setmetatable({ arm = function(seconds) armed[#armed + 1] = seconds end },
					{ __index = function() return function() return false end end })
			end },
		} }, function(w)
			assert(w.keymap.start() == true)
			body(w, armed, remap)
		end)
	end

	it("arms for the configured delay in seconds", function()
		with_one_shot(1500, function(w, armed)
			helpers.assert_eq(w.keymap.arm_one_shot_shift(), true)
			helpers.assert_eq(armed, { 1.5 })
		end)
	end)

	it("refuses while stopped, paused or closed to synthetic output", function()
		with_one_shot(1500, function(w, armed)
			w.admission = false
			helpers.assert_eq(w.keymap.arm_one_shot_shift(), false)
			w.admission = true
			w.keymap.pause_processing()
			helpers.assert_eq(w.keymap.arm_one_shot_shift(), false)
			w.keymap.resume_processing()
			w.keymap.stop()
			helpers.assert_eq(w.keymap.arm_one_shot_shift(), false)
			helpers.assert_eq(armed, {})
		end)
	end)

	it("arms nothing when the remap engine never loaded", function()
		with_one_shot(1500, function(w, armed)
			package.loaded["keyboard.engine"] = nil
			helpers.assert_eq({ pcall(w.keymap.arm_one_shot_shift) }, { true, false })
			helpers.assert_eq(armed, {})
		end)
	end)

	it("fails fast on a loaded remap engine without its configuration", function()
		for _, broken in ipairs({ false, true, {} }) do
			with_one_shot(1500, function(w)
				package.loaded["keyboard.engine"] = broken
				local ok, err = pcall(w.keymap.arm_one_shot_shift)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(tostring(err):find("requires the initialized remap configuration", 1, true) ~= nil,
					true)
			end)
		end
	end)
end)

helpers.describe("keymap published settings", function()
	it("publishes typed languages and refuses anything but a table", function()
		local published = {}
		World.with({ modules = { ["hotstrings.engine.expander.language_filter"] = setmetatable({
			publish = function(value) published[#published + 1] = value end },
			{ __index = function() return function() return false end end }) } }, function(w)
			w.clear()
			helpers.assert_eq(w.keymap.set_language_settings(3), false)
			helpers.assert_eq(w.logged("error", "Typed-language settings refused: not a table."), 1)
			local settings = {}
			helpers.assert_eq(w.keymap.set_language_settings(settings), true)
			helpers.assert_eq(published[1] == settings, true)
		end)
	end)

	it("publishes the dictionary settings it is given, or the defaults", function()
		World.with(function(w)
			local seen = {}
			require("dictionary.engine.dictionary_layer").publish = function(value)
				seen[#seen + 1] = value
				return "committed"
			end
			local settings = { enabled = false }
			helpers.assert_eq(w.keymap.set_dictionary_settings(settings), "committed")
			helpers.assert_eq(seen[1] == settings, true)
			w.keymap.set_dictionary_settings(nil)
			helpers.assert_eq(seen[2], {})
		end)
	end)

	it("answers the reminder mode it was set to, starting from the default", function()
		World.with(function(w)
			helpers.assert_eq(w.keymap.get_reminder_mode(), w.keymap.DEFAULT_STATE.reminder_mode)
			w.keymap.set_reminder_mode("strict")
			helpers.assert_eq(w.keymap.get_reminder_mode(), "strict")
		end)
	end)

	it("seeds the reminder with the default mode at load", function()
		local modes = {}
		World.with({ modules = { ["hotstrings.engine.expander.reminder"] = { new = function()
			return { set_mode = function(mode) modes[#modes + 1] = mode return true end,
				mode = function() return "off" end }
		end } } }, function(w)
			helpers.assert_eq(modes, { w.keymap.DEFAULT_STATE.reminder_mode })
		end)
	end)

	it("forgets what was typed while paused when processing resumes", function()
		World.with(function(w)
			w.keymap.pause_processing()
			w.state.buffer = "left over"
			w.keymap.resume_processing()
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)
end)
