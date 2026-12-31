--- tests/unit/hotstrings/engine/expander/owners/test_game_chat_capture_guards.lua

--- ==============================================================================
--- MODULE: Game Chat Capture, Its Guards
--- DESCRIPTION:
--- A game that left the front, a drawing outside its window, a caller that
--- forgot a port and a refusal before any drawing exists.
--- ==============================================================================

local helpers = require("tests.helpers")

local GAME = "com.example.game"
local NAMES = { "front_app", "front_window", "hint", "select_region", "capture_window", "match",
	"matcher_options", "reference_path", "ensure_dir", "copy", "remove", "save" }

local Capture = require("hotstrings.engine.expander.game_chat_capture")

local function ports_with(over)
	local record = { calls = {}, answers = {} }
	local ports = {}
	for _, name in ipairs(NAMES) do
		ports[name] = function() record.calls[#record.calls + 1] = name; return true end
	end
	for name, port in pairs(over) do ports[name] = port end
	record.run = function()
		Capture.run(ports, GAME, function(ok, reason) record.answers[#record.answers + 1] = { ok, reason } end)
	end
	return record
end

helpers.describe("game chat capture: guards", function()
	helpers.it("refuses a game that is no longer in front", function()
		local record = ports_with({ front_app = function() return "com.example.other" end })
		record.run()
		helpers.assert_eq(record.answers, { { false, "no_foreground_window" } })
		helpers.assert_eq(record.calls, {})
	end)

	helpers.it("removes no drawing when none was made", function()
		local record = ports_with({ front_app = function() return GAME end,
			front_window = function() return { id = 1 } end,
			select_region = function(callback) callback(nil, "capture_busy") end })
		record.run()
		helpers.assert_eq(record.calls, { "hint" })
	end)

	helpers.it("saves nothing for a region outside the window", function()
		local record = ports_with({ front_app = function() return GAME end,
			front_window = function() return { id = 1 } end,
			select_region = function(callback) callback("drawing.png") end,
			capture_window = function(_, callback) callback({ width = 100, height = 50 }) end,
			matcher_options = function() return { threshold = 0.5 } end,
			match = function(_, _, _, callback) callback({ { x = 200, y = 20, width = 30, height = 5 } }) end })
		record.run()
		helpers.assert_eq(record.answers, { { false, "outside_window" } })
		helpers.assert_eq(record.calls, { "hint", "remove" })
	end)

	helpers.it("names what the caller forgot, at the caller's line", function()
		local nothing = function() end
		for _, case in ipairs({ { nil, GAME, nothing }, { {}, nil, nothing }, { {}, GAME, nil } }) do
			local ok, message = pcall(function() Capture.run(case[1], case[2], case[3]) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(message), "needs its ports, the game and a callback")
			helpers.assert_contains(tostring(message), "test_game_chat_capture_guards.lua:")
		end
		local ok, message = pcall(function() Capture.run({}, GAME, nothing) end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(message), "test_game_chat_capture_guards.lua:")
	end)

	helpers.it("says why in the shared words", function()
		local Vision = require("layouts.engine.emulation.game_chat_vision")
		for _, reason in ipairs({ "outside_window", "no_foreground_window", "not_saved" }) do
			helpers.assert_eq(Capture.reason_key(reason), Vision.reason_key(reason))
		end
		helpers.assert_true(Capture.reason_key("outside_window") ~= nil)
	end)
end)
