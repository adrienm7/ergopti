--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2a_surround_retries.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Closing Retry Ownership
--- DESCRIPTION:
--- The owed closing parenthesis keeps at most one retry, is never typed twice by
--- overlapping timers, and is reported as pending exactly when no attempt could
--- be made.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")
local Surround = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local World = H.World
local start, open, close_last = Surround.start, Surround.open, Surround.close_last
local assert_done = Surround.assert_done

local PENDING = "closing recovery remains pending"

--- Opens a surround, then fails the closing build with a refused retry timer.
local function refuse_retry(world, plan)
	open(world)
	for port, steps in pairs(plan) do world.plan[port] = steps end
	world.fire()
end

--- Pauses while the delay timer is being observed: it and a retry both get armed.
local function pause_at_delay_timer(world)
	local scheduler = require("core.events.timer_scheduler")
	local observe = scheduler.onSettled
	scheduler.onSettled = function(handle, observer)
		scheduler.onSettled = observe
		world.text.pause_text_actions()
		return observe(handle, observer)
	end
end

helpers.describe("surround: one retry at a time", function()
	helpers.it("arms a new retry after a retry that failed too", function()
		World.run(nil, function(world)
			open(world)
			world.plan.chars = { "false", "false" }
			world.fire()
			world.fire()
			helpers.assert_eq(#world.batches, 1, "a retry waits for its own delay")
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("ignores the late settlement of a refused delay timer", function()
		World.run(nil, function(world)
			local half = H.half_timer(world, 0)
			world.plan.chars = { true, "false" }
			open(world)
			world.settle(half.handle)
			helpers.assert_eq(#world.batches, 1, "the armed retry still owns the closing")
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.armed(), 1)
		end)
	end)

	helpers.it("lets a half-acquired delay timer hold the pause, not a second retry", function()
		World.run(nil, function(world)
			H.half_timer(world, 0)
			world.plan.chars = { true, "false", "false" }
			world.plan.discard = { true, "false" }
			open(world)
			world.fire()
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.armed(), 0)
		end)
	end)

	helpers.it("types one closing when a pause interleaves with the delay timer", function()
		World.run(nil, function(world)
			pause_at_delay_timer(world)
			open(world)
			while #world.armed() > 0 do world.fire() end
			helpers.assert_eq(#world.batches, 2)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("keeps one retry when the other timer's closing fails", function()
		World.run(nil, function(world)
			pause_at_delay_timer(world)
			open(world)
			world.fire()
			world.terminal(world.batches[2], "failed")
			helpers.assert_eq(#world.armed(), 1)
			H.assert_logged(world, PENDING)
		end)
	end)

	helpers.it("processes an opening terminal delivered twice around the seal once", function()
		World.run(nil, function(world)
			world.plan.dispatch = { function(batch) world.terminal(batch, "dispatched") return true end }
			world.plan.seal = { function()
				world.terminal(world.batches[1], "dispatched")
				return true
			end }
			start(world)
			helpers.assert_eq(#world.armed(), 1)
		end)
	end)
end)

helpers.describe("surround: one retry at a time, part 2", function()
	-- With the delay timer refused, no later timer delivery can free the owner
	for _, completed in ipairs({ false, true }) do
		helpers.it("frees a closing that ends inside its dispatch, completion first: "
			.. tostring(completed), function()
			World.run(nil, function(world)
				start(world)
				world.plan.after = { "nil" }
				world.plan.dispatch = { function(batch)
					if completed then world.complete("complete") end
					world.terminal(batch, "dispatched")
					return true
				end }
				world.terminal(world.batches[1], "dispatched")
				helpers.assert_eq(world.text.has_pending_text_action(), false)
			end)
		end)
	end

	helpers.it("types nothing and arms nothing once the transaction ended mid-build", function()
		World.run(nil, function(world)
			open(world)
			world.plan.key = { function() world.complete("cancelled") return true end }
			world.fire()
			helpers.assert_eq(#world.armed(), 0)
			H.assert_logged(world, PENDING)
		end)
	end)

	helpers.it("still closes on pause after a delay timer that was never acquired", function()
		World.run(nil, function(world)
			world.plan.after = { "nil", "nil", "nil" }
			world.plan.chars = { true, "false", "false" }
			open(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)
end)

-- A refused retry timer rebuilds at once: whether that attempt leaves it pending
local DIRECT = {
	{ name = "the rebuilt batch is sent", plan = {}, logs = 0 },
	{ name = "its terminal arrives although the dispatch answered false", logs = 0,
		plan = { dispatch = { function() return false end } }, terminal = true },
	{ name = "its dispatch answers false with no terminal", logs = 1,
		plan = { dispatch = { "false" } } },
	{ name = "the rebuilt batch cannot be discarded", logs = 1,
		plan = { chars = { "false", "false" }, discard = { true, "false" } } },
	{ name = "the rebuilt batch fails too", logs = 2,
		plan = { chars = { "false", "false" }, after = { "nil", "nil" } } },
}

helpers.describe("surround: the immediate rebuild", function()
	for _, case in ipairs(DIRECT) do
		helpers.it("reports pending " .. case.logs .. " time(s) when " .. case.name, function()
			World.run(nil, function(world)
				local plan = { chars = { "false" }, after = { "nil" } }
				for port, steps in pairs(case.plan) do plan[port] = steps end
				if case.terminal then
					plan.dispatch = { function(batch) world.terminal(batch, "dispatched") return false end }
				end
				refuse_retry(world, plan)
				helpers.assert_eq(H.count(world, PENDING), case.logs)
			end)
		end)
	end

	helpers.it("reports nothing when the transaction completed while the timer was refused", function()
		World.run(nil, function(world)
			refuse_retry(world, { chars = { "false" },
				after = { function() world.complete("cancelled") return nil end } })
			helpers.assert_eq(H.count(world, PENDING), 0)
		end)
	end)

	helpers.it("rebuilds at once again at the next refused retry timer", function()
		World.run(nil, function(world)
			refuse_retry(world, { chars = { "false" }, after = { "nil" } })
			world.plan.after = { "nil" }
			world.terminal(world.batches[2], "failed")
			helpers.assert_eq(#world.batches, 3)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("never rebuilds twice in a row", function()
		World.run(nil, function(world)
			refuse_retry(world, { chars = { "false", "false", "false" }, after = { "nil", "nil" } })
			helpers.assert_eq(#world.batches, 1)
			helpers.assert_eq(#world.armed(), 0)
		end)
	end)

	helpers.it("reports a failed terminal it cannot retry", function()
		World.run(nil, function(world)
			open(world)
			world.fire()
			world.plan.after = { "nil" }
			world.plan.key = { "false" }
			world.plan.discard = { "false" }
			world.terminal(world.batches[2], "failed")
			helpers.assert_eq(H.count(world, PENDING), 1)
		end)
	end)

	helpers.it("waits without complaint for a half-acquired retry timer", function()
		World.run(nil, function(world)
			open(world)
			H.half_timer(world, 0)
			world.plan.chars = { "false" }
			world.fire()
			H.assert_logged(world, PENDING)
		end)
	end)
end)

-- The adapter's answer, or what it raised, for each refused closing step
local DETAILS = {
	{ name = "a refused discard", plan = { chars = { "false" }, discard = { "false" } },
		says = "partial closing batch remains pending: false" },
	{ name = "a raising discard", plan = { chars = { "false" }, discard = { "throw" } },
		says = "scripted discard failure" },
	{ name = "a refused dispatch", plan = { dispatch = { "false" } },
		says = "closing dispatch was not accepted: false" },
	{ name = "a raising dispatch", plan = { dispatch = { "throw" } },
		says = "scripted dispatch failure" },
}

helpers.describe("surround: closing diagnostics", function()
	for _, case in ipairs(DETAILS) do
		helpers.it("reports " .. case.name, function()
			World.run(nil, function(world)
				refuse_retry(world, case.plan)
				H.assert_logged(world, case.says)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "delay", observe = { "false" }, says = "Parenthesis surround closing timer" },
		{ name = "retry", observe = { true, "false" }, says = "Parenthesis surround closing retry timer" },
	}) do
		helpers.it("names the " .. case.name .. " timer it cannot observe", function()
			World.run(nil, function(world)
				world.plan.observe = case.observe
				refuse_retry(world, { chars = { "false" } })
				H.assert_logged(world, case.says .. " settlement observer was refused")
			end)
		end)
	end
end)
