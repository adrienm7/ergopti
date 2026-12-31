--- tests/unit/hotstrings/engine/injector/test_paste_owner_lost.lua

--- ==============================================================================
--- MODULE: A Paste Whose Output Owner Changed While It Was Prepared (Linux)
--- DESCRIPTION:
--- A text with a line break goes to a chat application as one paste. When the
--- output changes hands while the clipboard is being prepared, nothing is erased
--- yet: the text is typed instead, and the borrowed clipboard is given back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")
local Policy = require("hotstrings.engine.matcher.insertion_policy")
local EvdevCodes = require("platform.input.evdev_codes")

helpers.describe("a paste whose output owner changed while it was prepared", function()
	helpers.it("is typed instead, after its clipboard is given back", function()
		World.with(nil, function(world, injector)
			World.broker(world)
			injector.set_insertion_rule(function() return Policy.shipped("linux").rule("com.slack.Slack") end)
			world.on.stage_prepare = function()
				world.on.output_current = function()
					world.on.output_current = nil
					return false
				end
				return true
			end
			local result = injector.inject(2, "a\nb")
			helpers.assert_eq(result.ok, true, tostring(result.error))
			helpers.assert_eq(world.calls.stage_close, 1, "the clipboard is given back")
			helpers.assert_nil(world.calls.stage_paste, "and nothing is pasted")
			local typed = table.concat(world.events, " ")
			helpers.assert_contains(typed, "30:1 30:0", "the first letter is typed")
			helpers.assert_contains(typed, EvdevCodes.KEY_ENTER .. ":1")
			helpers.assert_contains(typed, "48:1 48:0", "and the last one")
		end)
	end)
end)
