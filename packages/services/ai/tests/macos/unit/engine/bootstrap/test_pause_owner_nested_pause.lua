--- tests/unit/ai/engine/bootstrap/test_pause_owner_nested_pause.lua

--- ==============================================================================
--- MODULE: Pause Landing Inside A Replay
--- DESCRIPTION:
--- A resume replays the paused install, and the user may pause again while the
--- replay runs. That replay is refused, but nothing failed: the newer pause owns
--- the intent and its own resume must replay it.
---
--- ROOT CAUSE ENCODED:
--- Every replay that did not answer true was consumed as a failure, so a ready
--- runtime was reported as failed and its waiting callers were told so.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")

--- Publishes a pause under a new epoch, as ScriptControl does.
local function pause(world)
	world.epoch, world.paused = world.epoch + 1, true
	return world.owner.pause()
end

--- Publishes the resume of the current pause.
local function resume(world)
	world.epoch, world.paused = world.epoch + 1, false
	return world.owner.resume()
end

helpers.describe("a pause that lands inside a replay", function()
	for label, refuse in pairs({
		["and is announced to the owner"] = function(world) pause(world); return false end,
		["and is only published yet"] = function(world)
			world.epoch, world.paused = world.epoch + 1, true
			return false
		end,
	}) do
		helpers.it("keeps the intent for the next resume when it lands " .. label, function()
			World.run(function(controller, world)
				local token = World.committed(controller)
				pause(world)
				world.replay = function() return refuse(world) end
				resume(world)
				world.fire()
				helpers.assert_eq(#world.replays, 1)
				helpers.assert_eq(world.failures, {}, "a paused replay is no failure")
				helpers.assert_eq(World.errors(world), 0)
				helpers.assert_nil(controller.capture(token), "a paused intent has no authority")
				world.owner.pause()
				world.replay = true
				helpers.assert_eq(resume(world), true)
				world.fire()
				helpers.assert_eq(#world.replays, 2, "the newer resume replays the same intent")
				helpers.assert_not_nil(controller.capture(token))
			end)
		end)
	end

	helpers.it("still reports a replay that raised, whatever was published meanwhile", function()
		World.run(function(controller, world)
			World.committed(controller)
			pause(world)
			world.replay = function() world.epoch = world.epoch + 1; error("broken replay") end
			resume(world)
			world.fire()
			helpers.assert_eq(#world.failures, 1)
		end)
	end)
end)
