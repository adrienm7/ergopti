--- tests/unit/shortcuts/engine/mouse_and_pixel/test_r1_mouse_paused_before_native.lua

--- ==============================================================================
--- MODULE: Screen Action Paused Before Its Native Call
--- DESCRIPTION:
--- A pause that lands between the admission of a lock or emoji action and its
--- native call never lets that action report success.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

helpers.describe("screen action paused while announcing itself", function()
	for _, case in ipairs({
		{ action = "lock_screen", success = "Screen locked." },
		{ action = "open_emoji_picker", success = "Emoji picker triggered." },
	}) do
		helpers.it("answers failure from " .. case.action, function()
			F.with_mouse(function(fx)
				local logger = package.loaded["core.logger.engine.logger"]
				local start = logger.start
				logger.start = function(...)
					start(...)
					helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
				end
				helpers.assert_eq(fx.subject[case.action](), false)
				helpers.assert_true(not fx.logged("success", case.success))
				helpers.assert_true(fx.logged("error", case.action, "failed"))
			end)
		end)
	end
end)
