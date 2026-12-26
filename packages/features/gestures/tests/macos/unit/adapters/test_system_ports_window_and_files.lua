--- tests/unit/gestures/adapters/test_system_ports_window_and_files.lua

--- ==============================================================================
--- MODULE: Focused Window, Hidden Files and System Voice Ports
--- DESCRIPTION:
--- Each small macOS port over a recording Hammerspoon double: what it asks the
--- system, what it answers, and what it logs when the system refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local eq = helpers.assert_eq

local OWNED = {
	"gestures.adapters.focused_window", "gestures.adapters.hidden_files", "gestures.adapters.speech",
	"platform.input.synthetic_input", "core.logger.engine.logger",
}

--- Loads one adapter over the given Hammerspoon fields and recording doubles.
local function with_port(name, fields, body)
	helpers.with_fresh_modules(OWNED, function()
		local record = { errors = {}, strokes = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(module_name, message) record.errors[#record.errors + 1] = module_name .. ": " .. message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["platform.input.synthetic_input"] = {
			emit_key_stroke = function(mods, key, delay)
				record.strokes[#record.strokes + 1] = { mods = mods, key = key, delay = delay }
				return record.stroke_result
			end,
		}
		local held = {}
		for key, value in pairs(fields) do held[key], _G.hs[key] = _G.hs[key], value end
		local ok, failure = pcall(function() body(require(name), record) end)
		for key in pairs(fields) do _G.hs[key] = held[key] end
		if not ok then error(failure, 0) end
	end)
end

helpers.describe("macOS focused window port", function()
	helpers.it("answers the focused window, or none", function()
		local window = {}
		local answer = window
		with_port("gestures.adapters.focused_window", { window = { focusedWindow = function() return answer end } },
			function(Port)
				local read, result = Port.get()
				eq(read, true)
				helpers.assert_true(rawequal(result, window))
				answer = nil
				eq({ Port.get() }, { true })
			end)
	end)

	helpers.it("answers the raised error with its traceback", function()
		with_port("gestures.adapters.focused_window",
			{ window = { focusedWindow = function() error("accessibility refused") end } },
			function(Port)
				local read, failure = Port.get()
				eq(read, false)
				helpers.assert_true(failure:find("accessibility refused", 1, true) ~= nil, failure)
				helpers.assert_true(failure:find("stack traceback", 1, true) ~= nil, failure)
			end)
	end)
end)

helpers.describe("macOS hidden files port", function()
	local function with_keys(map, body)
		with_port("gestures.adapters.hidden_files", { keycodes = { map = map } }, body)
	end

	helpers.it("presses Command, Shift and the period at once", function()
		with_keys({ ["."] = 47, [";"] = 41 }, function(Port, record)
			eq(Port.key(), ".")
			record.stroke_result = true
			eq(Port.press(), true)
			eq(record.strokes, { { mods = { "cmd", "shift" }, key = ".", delay = 0 } })
		end)
	end)

	helpers.it("uses the semicolon key where the period has no key code", function()
		for _, map in ipairs({ { [";"] = 41 }, { ["."] = "47", [";"] = 41 } }) do
			with_keys(map, function(Port) eq(Port.key(), ";") end)
		end
	end)

	helpers.it("presses nothing when no key types it", function()
		with_keys({}, function(Port, record)
			record.stroke_result = true
			eq(Port.key(), nil)
			eq(Port.press(), false)
			eq(record.strokes, {})
		end)
	end)

	helpers.it("reports a stroke the input owner did not confirm", function()
		with_keys({ ["."] = 47 }, function(Port, record)
			for _, result in ipairs({ false, "queued", 1 }) do
				record.stroke_result = result
				eq(Port.press(), false)
			end
			record.stroke_result = nil
			eq(Port.press(), false)
		end)
	end)
end)

--- A speech double whose voices count what they are asked.
local function speech_double(state)
	return { new = function()
		state.built = state.built + 1
		if state.no_voice then return nil end
		return {
			isSpeaking = function() return state.speaking end,
			speak = function(self, text)
				if state.refuse then return nil end
				state.spoken[#state.spoken + 1] = text
				return self
			end,
			stop = function() state.stops = state.stops + 1 end,
		}
	end }
end

local function with_voice(body)
	local state = { built = 0, stops = 0, spoken = {}, speaking = false }
	with_port("gestures.adapters.speech", { speech = speech_double(state) }, function(Voice, record)
		body(Voice, state, record)
	end)
end

helpers.describe("macOS system voice port", function()
	helpers.it("is silent and builds no voice before the first reading", function()
		with_voice(function(Voice, state)
			eq(Voice.is_speaking(), false)
			Voice.stop()
			eq(state.built, 0)
			eq(state.stops, 0)
		end)
	end)

	helpers.it("speaks with one kept voice, says whether it talks and stops it", function()
		with_voice(function(Voice, state, record)
			eq(Voice.speak("un"), true)
			eq(Voice.speak("deux"), true)
			eq(state.spoken, { "un", "deux" })
			eq(state.built, 1)
			eq(Voice.is_speaking(), false)
			state.speaking = "yes"
			eq(Voice.is_speaking(), false, "only a true answer counts")
			state.speaking = true
			eq(Voice.is_speaking(), true)
			Voice.stop()
			eq(state.stops, 1)
			eq(record.errors, {})
		end)
	end)

	helpers.it("says when macOS offers no voice, and asks again next time", function()
		with_voice(function(Voice, state, record)
			state.no_voice = true
			eq(Voice.speak("un"), false)
			eq(record.errors, { "gestures.speech: macOS offers no voice." })
			state.no_voice = false
			eq(Voice.speak("un"), true)
			eq(state.built, 2)
		end)
	end)

	helpers.it("says when the voice refuses the text", function()
		with_voice(function(Voice, state, record)
			state.refuse = true
			eq(Voice.speak("un"), false)
			eq(record.errors, { "gestures.speech: The system voice refused the text." })
		end)
	end)
end)
