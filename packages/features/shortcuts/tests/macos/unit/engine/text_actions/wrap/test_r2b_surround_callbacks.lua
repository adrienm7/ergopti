--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2b_surround_callbacks.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Native Callbacks
--- DESCRIPTION:
--- The surround action obeys only the terminals of its own batches, types one
--- closing parenthesis whenever a callback runs early or re-entrantly, and
--- retries a stuck closing on a pause or on the next request.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Surround = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local start = Surround.start
local open = Surround.open
local close_last = Surround.close_last
local assert_done = Surround.assert_done
local assert_logged = Surround.assert_logged

--- Leaves an opened surround whose closing could be neither built nor timed.
local function strand(world)
	world.plan.chars = { "false", "false" }
	world.plan.after = { "nil", "nil" }
	world.fire()
	helpers.assert_eq(#world.batches, 1)
	helpers.assert_eq(#world.armed(), 0)
end

helpers.describe("surround: whose terminal counts", function()
	helpers.it("ignores the terminal another transaction reports", function()
		World.run(nil, function(world)
			helpers.assert_eq(start(world), true)
			world.transactions[1].dispatched[1]({}, world.batches[1], "failed")
			world.terminal(world.batches[1], "dispatched")
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("ignores an opening terminal delivered before the opening is dispatched", function()
		World.run(nil, function(world)
			local opening
			world.plan.begin_batch = { function(tx)
				opening = { tx = tx, events = {} }
				return opening
			end }
			world.plan.on_dispatched = { function(tx, callback)
				tx.dispatched[#tx.dispatched + 1] = callback
				callback(tx, opening, "failed")
			end }
			open(world)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("ignores a foreign batch reported while the closing is being dispatched", function()
		World.run(nil, function(world)
			open(world)
			world.plan.dispatch = { function(batch)
				batch.tx.dispatched[1](batch.tx, {}, "failed")
				return true
			end }
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("releases a closing whose terminal arrives inside its own dispatch", function()
		World.run(nil, function(world)
			-- No timer: the closing is typed from the opening terminal itself
			world.plan.after = { "nil" }
			world.plan.dispatch = { "pass", function(batch)
				world.terminal(batch, "dispatched")
				return true
			end }
			open(world)
			assert_done(world)
		end)
	end)
end)

-- What the log says about an answer the action cannot interpret
local UNCERTAIN = {
	{ port = "seal", outcome = "nil", says = "seal remains uncertain: nil." },
	{ port = "seal", outcome = "throw", says = "scripted seal failure" },
	{ port = "dispatch", outcome = "nil", says = "opening dispatch remains uncertain: nil." },
	{ port = "dispatch", outcome = "throw", says = "scripted dispatch failure" },
}

helpers.describe("surround: uncertain native answers", function()
	for _, case in ipairs(UNCERTAIN) do
		helpers.it("reports what " .. case.port .. " answered: " .. case.outcome, function()
			World.run(nil, function(world)
				world.plan[case.port] = { case.outcome }
				start(world)
				assert_logged(world, case.says)
			end)
		end)
	end
end)

helpers.describe("surround: a stuck closing is retried", function()
	helpers.it("retries on the next request after an uncertain opening dispatch", function()
		World.run(nil, function(world)
			world.plan.dispatch = { "false" }
			helpers.assert_eq(start(world), false)
			world.terminal(world.batches[1], "dispatched")
			strand(world)
			helpers.assert_eq(start(world), false)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("arms one retry timer on pause, without typing at once", function()
		World.run(nil, function(world)
			open(world)
			strand(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.batches, 1)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("types the closing during a pause that can arm no timer", function()
		World.run(nil, function(world)
			open(world)
			strand(world)
			world.plan.chars = { "false" }
			world.plan.after = { "nil", "nil" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.batches, 2)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("refuses to resume while the closing is still owed", function()
		World.run(nil, function(world)
			open(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.text.is_text_actions_paused(), true)
			world.fire()
			close_last(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
			assert_done(world)
		end)
	end)
end)
