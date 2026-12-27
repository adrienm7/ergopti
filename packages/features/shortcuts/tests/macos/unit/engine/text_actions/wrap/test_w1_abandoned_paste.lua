--- tests/unit/shortcuts/engine/text_actions/wrap/test_w1_abandoned_paste.lua

--- ==============================================================================
--- MODULE: Abandoned Plain Paste And Closed Surround
--- DESCRIPTION:
--- A plain paste that only owes its clipboard runs no later business stage and
--- takes a non-string native error for a failure; a surround already completed
--- by its producer releases nothing a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")
local S = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local World = H.World

--- A paste whose seal and cancellation are refused: it is abandoned while its
--- transaction stays pending, then completes after all.
local function abandon_pending(world)
	world.plan.seal = { "false" }
	world.plan.input_cancel = { "false" }
	helpers.assert_eq(world.text.paste_as_plain_text(), true)
	world.fire()
end

--- Fires the most recently armed timer, leaving the older ones armed.
local function fire_newest(world)
	local armed = world.armed()
	local timer = armed[#armed]
	world.settle(timer.handle)
	timer.callback()
end

helpers.describe("abandoned plain paste: its late restore stage", function()
	helpers.it("leaves the restore to the armed retry", function()
		World.run(nil, function(world)
			abandon_pending(world)
			world.complete("complete")
			helpers.assert_eq(#world.armed(), 2, "the retry and the late restore stage")
			fire_newest(world)
			H.assert_silent(world, "clipboard restore refused:")
			world.fire()
			H.assert_restored(world)
		end)
	end)

	helpers.it("arms no retry by itself after none could be armed", function()
		World.run({ no_defer = true }, function(world)
			world.plan.after = { true, "nil" }
			abandon_pending(world)
			H.assert_logged(world, "clipboard restore retry could not be armed:")
			world.complete("complete")
			world.fire()
			helpers.assert_eq(#world.armed(), 0)
		end)
	end)
end)

helpers.describe("plain paste: a clipboard write raising a non-string", function()
	helpers.it("sends no paste and restores the clipboard", function()
		World.run(nil, function(world)
			world.plan.set = { function() error(true) end }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			H.assert_logged(world, "aborted at clipboard write:")
			helpers.assert_eq(world.pasted, {})
			H.assert_restored(world)
		end)
	end)
end)

helpers.describe("parenthesis surround: completed during the closing dispatch", function()
	helpers.it("releases no retain afterwards", function()
		World.run(nil, function(world)
			local releases = 0
			world.plan.release = { function() releases = releases + 1 return false end }
			world.plan.dispatch = { true, function(batch)
				world.terminal(batch, "dispatched")
				world.complete("complete")
				return true
			end }
			S.open(world)
			world.fire()
			helpers.assert_eq(releases, 0)
			S.assert_done(world)
		end)
	end)
end)
