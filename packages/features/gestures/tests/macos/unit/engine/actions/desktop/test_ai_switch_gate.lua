--- tests/unit/gestures/engine/actions/desktop/test_ai_switch_gate.lua

--- ==============================================================================
--- MODULE: AI Action Gate (macOS)
--- DESCRIPTION:
--- Which actions the AI switch covers, what counts as switched off, and how the
--- layers that claim keys are told of a switch, one failing layer included.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local ENGINE = "ai.engine.prediction.engine"
local TAG = "shortcuts.ai_actions"
local OWNED = { "shortcuts.engine.ai_actions", ENGINE, "core.logger.engine.logger" }

--- Loads the gate over one prediction engine.
--- @param engine any The loaded engine, nil when it never loaded.
--- @param body function fn(Gate, log)
local function with_gate(engine, body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded[ENGINE] = engine
		body(require("shortcuts.engine.ai_actions"), log)
	end)
end

local function engine(answer) return { get_llm_enabled = function() return answer end } end

helpers.describe("the actions the AI switch covers (macOS)", function()
	helpers.it("only the ids of the AI family belong to it", function()
		with_gate(engine(true), function(Gate)
			for id, expected in pairs({ llm_generate_prediction = true, llm_ = true, llm = false, copy = false,
				my_llm_action = false, [42] = false }) do
				helpers.assert_eq(Gate.is_ai_action(id), expected, tostring(id))
			end
			helpers.assert_eq(Gate.is_ai_action(nil), false)
		end)
	end)

	helpers.it("the switch is off unless the engine answers exactly that it is on", function()
		local cases = { { nil, true }, { "not a module", true }, { {}, true }, { engine(false), true },
			{ engine("yes"), true }, { engine(true), false } }
		for index = 1, #cases do
			with_gate(cases[index][1], function(Gate)
				helpers.assert_eq(Gate.off(), cases[index][2], "engine " .. index)
				helpers.assert_eq(Gate.blocked("llm_ask"), cases[index][2], "an AI action follows the switch")
				helpers.assert_eq(Gate.blocked("copy"), false, "any other action never does")
			end)
		end
	end)
end)

helpers.describe("the layers told of the AI switch (macOS)", function()
	helpers.it("each layer is told once, by name order, until it unsubscribes", function()
		with_gate(engine(true), function(Gate)
			local told = {}
			for _, name in ipairs({ "tap_keys", "gestures", "keyboard" }) do
				Gate.subscribe(name, function() told[#told + 1] = name end)
			end
			Gate.subscribe("gestures", function() told[#told + 1] = "gestures again" end)
			Gate.notify()
			helpers.assert_eq(told, { "gestures again", "keyboard", "tap_keys" })
			told = {}
			Gate.unsubscribe("keyboard")
			Gate.notify()
			helpers.assert_eq(told, { "gestures again", "tap_keys" })
		end)
	end)

	helpers.it("a failing layer is named in the log and the others still follow", function()
		with_gate(engine(true), function(Gate, log)
			local told = {}
			Gate.subscribe("gestures", function() error("no hotkey") end)
			Gate.subscribe("keyboard", function() told[#told + 1] = "keyboard" end)
			Gate.notify()
			helpers.assert_eq(told, { "keyboard" })
			log.assert_one("error", TAG, "gestures", "no hotkey")
		end)
	end)

	helpers.it("a layer another one just removed is skipped without an error", function()
		with_gate(engine(true), function(Gate, log)
			Gate.subscribe("gestures", function() Gate.unsubscribe("keyboard") end)
			Gate.subscribe("keyboard", function() error("must not be told") end)
			Gate.notify()
			log.assert_silent(TAG)
		end)
	end)

	helpers.it("a layer without a name or without a function is refused, each with its reason", function()
		with_gate(engine(true), function(Gate)
			local cases = { { nil, print, "layer name is required" }, { "", print, "layer name is required" },
				{ 7, print, "layer name is required" }, { "keyboard", nil, "function is required" } }
			for index = 1, #cases do
				local ok, message = pcall(Gate.subscribe, cases[index][1], cases[index][2])
				helpers.assert_eq(ok, false, "case " .. index)
				helpers.assert_true(tostring(message):find(cases[index][3], 1, true) ~= nil, tostring(message))
			end
		end)
	end)
end)
