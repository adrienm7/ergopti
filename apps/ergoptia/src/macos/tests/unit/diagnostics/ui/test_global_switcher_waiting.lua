--- tests/unit/diagnostics/ui/test_global_switcher_waiting.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe Waiting and Release Debts
--- DESCRIPTION:
--- While a helper or a key delivery is outstanding the probe posts nothing and
--- claims nothing. A slow answer is waited for, a late one is not credited, and
--- every key it may still hold is released before it can report.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.global_switcher_world")

--- Advances tick by tick until the probe reaches a state, or fails the test.
local function reach(world, reached, name)
	for _ = 1, 40 do
		if reached() then return end
		World.tick(world, 1)
	end
	error("the probe never " .. name)
end

--- Advances until the probe waits on a helper, and keeps that helper unanswered.
local function held_helper(faults)
	local world = World.start(faults)
	reach(world, function() return #world.pending > 0 end, "started a helper")
	local held = world.pending
	world.pending = {}
	return world, held
end

--- Swallows the delivery of one posted key so the test can deliver it later.
local function swallowing(number)
	local faults = {}
	faults.swallow = function(world, event)
		if #world.posts == number and not world.late then world.late = event; return true end
	end
	return faults
end

helpers.describe("global switcher probe slow helper", function()
	helpers.it("posts nothing and publishes nothing while the helper has not answered", function()
		local world, held = held_helper()
		World.tick(world, 4)
		helpers.assert_eq(#world.posts, 0)
		helpers.assert_eq(#world.constructed, 1)
		helpers.assert_eq(world.publications, 0)
		helpers.assert_true(world.owner.cancelled ~= true)
		world.pending = held
		World.tick(world, 40)
		helpers.assert_eq(world.report.status, "observed")
	end)

	helpers.it("publishes the debt of a helper it cannot retire", function()
		local world = World.run({ is_running = function() return true end })
		helpers.assert_eq(world.report.status, "pending")
		helpers.assert_eq(world.report.reason, "hardware_not_retired")
		helpers.assert_eq(world.report.cleanup_debt, true)
		helpers.assert_eq(#world.posts, 0)
	end)

	helpers.it("never starts a helper replaced while it was built, and retires it", function()
		local replaced = false
		local world, report = World.run({
			constructor = function() replaced = true end,
			attributes = function(_, path)
				if replaced and path == "/pin/hardware" then return false end
			end,
		})
		helpers.assert_eq(world.starts, 0)
		helpers.assert_eq(next(world.owner.tasks), nil)
		helpers.assert_eq(report.status, "refused")
		helpers.assert_eq(report.cleanup_debt, false)
	end)

	helpers.it("treats a constructor that answers false as acquiring nothing", function()
		local world, report = World.run({ prepare = function(_, env)
			env.hs.task.new = function() return false end
		end })
		helpers.assert_eq(report.reason, "hardware_constructor_refused")
		helpers.assert_eq(report.status, "refused")
		helpers.assert_eq(next(world.owner.tasks), nil)
	end)
end)

helpers.describe("global switcher probe late and early deliveries", function()
	helpers.it("waits for a key that is delivered a tick after its post", function()
		local world = World.start(swallowing(1))
		reach(world, function() return world.late ~= nil end, "posted the key")
		World.tick(world, 2)
		helpers.assert_eq(#world.posts, 1)
		world.observer(world.late)
		World.tick(world, 40)
		helpers.assert_eq(world.report.status, "observed")
		helpers.assert_eq(#world.posts, 4)
	end)

	helpers.it("does not credit a delivery that arrives after it gave up on it", function()
		local world = World.start(swallowing(2))
		reach(world, function() return world.late ~= nil end, "posted the key")
		world.owner.cancelled = true
		World.tick(world, 1)
		world.observer(world.late)
		World.tick(world, 40)
		helpers.assert_eq(#world.report.observations, 1)
		helpers.assert_eq(world.report.status, "refused")
		helpers.assert_eq(world.report.cleanup_debt, false)
	end)

	helpers.it("releases Tab after its down was already acknowledged", function()
		local world = World.run({ before_tick = function(w)
			if w.owner.phase == 3 then w.owner.cancelled = true end
		end })
		helpers.assert_eq(world.posts[3], { key = 48, down = false, tag = 0x47534F80, command = true })
		helpers.assert_eq(world.posts[4], { key = 55, down = false, tag = 0x47534F81, command = false })
		helpers.assert_eq(#world.report.observations, 2)
		helpers.assert_eq(world.report.cleanup_debt, false)
	end)

	helpers.it("starts nothing else in the tick that acknowledges a key", function()
		local world = World.start()
		reach(world, function() return #world.posts > 0 end, "posted a key")
		world.owner.cancelled = true
		local constructed = #world.constructed
		World.tick(world, 1)
		helpers.assert_eq(#world.constructed, constructed)
		helpers.assert_eq(world.publications, 0)
		World.tick(world, 1)
		helpers.assert_eq(#world.constructed, constructed + 1)
	end)

	helpers.it("keeps eight event tuples while it repeats a release nobody sees", function()
		local world = World.run({ swallow = function(w) return #w.posts > 1 end,
			before_tick = function(w) if #w.posts == 2 then w.owner.cancelled = true end end })
		helpers.assert_true(#world.posts > 8)
		-- A helper that will not stop is the next thing that makes the probe publish.
		world.faults.is_running = function() return true end
		World.tick(world, 3)
		helpers.assert_eq(#world.report.event_identity, 8)
		helpers.assert_eq(world.report.event_identity_truncated, true)
		helpers.assert_eq(world.report.status, "pending")
		helpers.assert_eq(world.report.cleanup_debt, true)
	end)
end)
