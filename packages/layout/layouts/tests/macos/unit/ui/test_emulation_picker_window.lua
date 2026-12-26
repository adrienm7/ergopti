--- tests/unit/layouts/ui/test_emulation_picker_window.lua

--- ==============================================================================
--- MODULE: Emulation Picker Window — What Open Answers
--- DESCRIPTION:
--- open() tells its caller whether the picker is on screen: true for a window
--- that opened or took the focus, false when the native window was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local SessionWindow = require("tests.support.session_window_fixture")

local OPTIONS = { choices = function() return {} end, choose = function() return true end }

--- Runs `run` with the picker window over stubbed native owners.
--- @param size table|nil The manifest geometry, nil for a window it cannot size.
--- @param run function Receives the window module and the recorded context.
local function with_window(size, run)
	SessionWindow.with_window("layouts.ui.emulation_picker", { size = size }, {}, run)
end

helpers.describe("emulation picker window (macOS): what open answers", function()
	helpers.it("focuses the open window instead of building a second one", function()
		with_window({ width = 440, height = 520 }, function(window, context)
			helpers.assert_eq(window.open(OPTIONS), true)
			helpers.assert_eq(window.open(OPTIONS), true, "the second open succeeds")
			helpers.assert_eq(#context.views, 1, "one window")
			helpers.assert_true(context.focused, "which takes the focus")
		end)
	end)

	helpers.it("answers false when the window cannot be built", function()
		with_window(nil, function(window, context)
			helpers.assert_eq(window.open(OPTIONS), false)
			helpers.assert_eq(#context.views, 0)
		end)
	end)
end)
