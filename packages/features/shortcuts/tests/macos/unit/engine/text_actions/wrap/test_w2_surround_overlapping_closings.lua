--- tests/unit/shortcuts/engine/text_actions/wrap/test_w2_surround_overlapping_closings.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Overlapping Closings
--- DESCRIPTION:
--- Two closing attempts may overlap, and the adapter may report late or without
--- a batch: the closing parenthesis is still typed once, nothing is armed for an
--- attempt already made and the retained transaction is released once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Surround = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local open = Surround.open
local close_last = Surround.close_last
local assert_done = Surround.assert_done
local assert_logged = Surround.assert_logged

local PENDING = "closing recovery remains pending"

--- Fires the retry, armed second, ahead of the delay timer due with it.
local function fire_retry_first(world)
	local retry = world.armed()[2]
	world.settle(retry.handle)
	retry.callback()
end

--- Pauses while the delay timer is being observed: it and a retry both get armed.
local function open_with_two_closing_timers(world)
	local scheduler = require("core.events.timer_scheduler")
	local observe = scheduler.onSettled
	scheduler.onSettled = function(handle, observer)
		scheduler.onSettled = observe
		world.text.pause_text_actions()
		return observe(handle, observer)
	end
	open(world)
	helpers.assert_eq(#world.armed(), 2)
end

helpers.describe("surround: a second closing overtakes the first build", function()
	helpers.it("arms no retry once the other closing is in flight", function()
		World.run(nil, function(world)
			open_with_two_closing_timers(world)
			world.plan.key = { function() world.fire() return false end }
			world.fire()
			assert_logged(world, PENDING)
			helpers.assert_eq(#world.armed(), 0)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("arms no retry once the other closing already landed", function()
		World.run(nil, function(world)
			open_with_two_closing_timers(world)
			world.plan.release = { "false" }
			world.plan.input_cancel = { "false" }
			world.plan.dispatch = { function(batch) world.terminal(batch, "dispatched") return true end }
			world.plan.key = { function() world.fire() return false end }
			world.fire()
			helpers.assert_eq(world.typed, Surround.BOTH)
			helpers.assert_eq(#world.armed(), 0)
		end)
	end)

	helpers.it("reports the closing as pending while a refused retry finds one in flight", function()
		World.run(nil, function(world)
			open_with_two_closing_timers(world)
			world.plan.chars = { "false" }
			world.plan.after = { function() world.fire() return nil end }
			fire_retry_first(world)
			assert_logged(world, PENDING)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("types nothing from a late timer once the closing landed but stays retained", function()
		World.run(nil, function(world)
			open_with_two_closing_timers(world)
			world.fire()
			world.plan.release = { "false" }
			world.plan.input_cancel = { "false" }
			close_last(world)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			world.fire()
			helpers.assert_eq(#world.batches, 2)
			helpers.assert_eq(world.typed, Surround.BOTH)
		end)
	end)
end)

helpers.describe("surround: a retry given up on", function()
	helpers.it("rebuilds nothing when its timer settles after a later build was kept", function()
		World.run(nil, function(world)
			local half
			world.plan.after = { true, function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false" }
			-- The pause types the closing itself, and its partial batch cannot be discarded
			world.plan.chars = { true, "false" }
			world.plan.discard = { "false" }
			local scheduler = require("core.events.timer_scheduler")
			local observe = scheduler.onSettled
			scheduler.onSettled = function(handle, observer)
				scheduler.onSettled = observe
				world.text.pause_text_actions()
				return observe(handle, observer)
			end
			open(world)
			assert_logged(world, "partial closing batch remains pending")
			world.settle(half)
			helpers.assert_eq(#world.batches, 1)
		end)
	end)
end)

helpers.describe("surround: what the adapter reports late", function()
	helpers.it("ignores a terminal naming no batch after the closing failed", function()
		World.run(nil, function(world)
			open(world)
			world.fire()
			world.terminal(world.batches[2], "failed")
			local tx = world.transactions[1]
			tx.dispatched[1](tx, nil, "dispatched")
			world.fire()
			helpers.assert_eq(#world.batches, 3, "the failed closing is still owed")
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("releases the retain once when the release answers before the completion", function()
		World.run(nil, function(world)
			open(world)
			world.fire()
			local releases = 0
			local answered_first = function() releases = releases + 1 return true end
			world.plan.release = { answered_first, answered_first }
			close_last(world)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			world.text.pause_text_actions()
			helpers.assert_eq(releases, 1)
			helpers.assert_eq(world.calls.input_cancel, 1)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)
