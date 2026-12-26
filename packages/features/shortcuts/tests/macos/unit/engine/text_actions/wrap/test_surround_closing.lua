--- tests/unit/shortcuts/engine/text_actions/wrap/test_surround_closing.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Closing Recovery
--- DESCRIPTION:
--- Once the opening parenthesis landed, the closing one is owed: a refused
--- batch, dispatch, timer or release is retried or reported, never typed twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local logged = World.logged
local BOTH = { "cmd+left", "(", "cmd+right", ")" }

local function start(world)
	return world.text.surround_with_parens()
end

local function open(world)
	helpers.assert_eq(start(world), true)
	world.terminal(world.batches[1], "dispatched")
end

local function close_last(world)
	world.terminal(world.batches[#world.batches], "dispatched")
end

local function assert_done(world)
	helpers.assert_eq(world.typed, BOTH)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

local function assert_logged(world, fragment)
	helpers.assert_true(logged(world, "error", fragment), "missing: " .. fragment)
end

-- A closing batch that cannot be built is dropped and rebuilt later
local BUILD = {
	{ name = "no batch", port = "begin_batch", outcome = "nil", says = "closing batch was not created" },
	{ name = "a refused cursor movement", port = "key", outcome = "false",
		says = "closing cursor movement was refused" },
	{ name = "a refused parenthesis", port = "chars", outcome = "false",
		says = "closing parenthesis was refused" },
}

helpers.describe("surround: the closing half is owed", function()
	for _, case in ipairs(BUILD) do
		helpers.it("rebuilds after " .. case.name, function()
			World.run(nil, function(world)
				open(world)
				world.plan[case.port] = { case.outcome }
				world.fire()
				assert_logged(world, case.says)
				helpers.assert_eq(#world.batches, 1)
				helpers.assert_eq(world.fire(), 0.04)
				close_last(world)
				assert_done(world)
			end)
		end)
	end

	for _, case in ipairs({ { port = "begin_batch", says = "revoked before closing output" },
		{ port = "key", says = "revoked during closing output" } }) do
		helpers.it("types nothing once the transaction ended inside " .. case.port, function()
			World.run(nil, function(world)
				open(world)
				world.plan[case.port] = { function(first)
					world.complete("cancelled")
					if case.port == "begin_batch" then return { tx = first, events = {} } end
					return true
				end }
				world.fire()
				assert_logged(world, case.says)
				helpers.assert_eq(#world.batches, 1)
				helpers.assert_eq(world.text.has_pending_text_action(), false)
			end)
		end)
	end

	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("builds no second batch while a partial one cannot be discarded (" .. outcome .. ")",
			function()
				World.run(nil, function(world)
					open(world)
					world.plan.chars = { "false" }
					world.plan.discard = { outcome }
					world.fire()
					assert_logged(world, "partial closing batch remains pending")
					helpers.assert_eq(#world.armed(), 0)
					helpers.assert_eq(world.text.has_pending_text_action(), true)
				end)
			end)
	end

	for _, status in ipairs({ "failed", "cancelled" }) do
		helpers.it("retries a closing batch that ended " .. status, function()
			World.run(nil, function(world)
				open(world)
				world.fire()
				world.terminal(world.batches[2], status)
				assert_logged(world, "closing batch ended as " .. status)
				world.fire()
				close_last(world)
				assert_done(world)
				helpers.assert_eq(logged(world, "error", "recovery remains pending"), false)
			end)
		end)
	end

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("waits for the terminal of a closing dispatch that answered " .. outcome, function()
			World.run(nil, function(world)
				open(world)
				world.plan.dispatch = { outcome }
				world.fire()
				assert_logged(world, "closing dispatch was not accepted")
				helpers.assert_eq(#world.armed(), 0)
				helpers.assert_eq(world.text.pause_text_actions(), false)
				helpers.assert_eq(#world.batches, 2, "the closing batch may still land")
				close_last(world)
				assert_done(world)
			end)
		end)
	end

	helpers.it("closes at once when the delay timer is refused", function()
		World.run(nil, function(world)
			world.plan.after = { "nil" }
			open(world)
			assert_logged(world, "closing timer was refused")
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("rebuilds at once, once, when the retry timer is refused", function()
		World.run(nil, function(world)
			open(world)
			world.plan.chars = { "false" }
			world.plan.after = { "nil" }
			world.fire()
			assert_logged(world, "closing retry remains pending")
			helpers.assert_eq(#world.batches, 2)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("stops after one direct rebuild that fails too, until a pause", function()
		World.run(nil, function(world)
			open(world)
			world.plan.chars = { "false", "false" }
			world.plan.after = { "nil", "nil" }
			world.fire()
			helpers.assert_eq(#world.batches, 1)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			assert_logged(world, "closing recovery remains pending")
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("rebuilds once a half-acquired retry timer settles", function()
		World.run(nil, function(world)
			open(world)
			local half
			world.plan.chars = { "false" }
			world.plan.after = { function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false" }
			world.fire()
			helpers.assert_eq(#world.batches, 1)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.settle(half)
			helpers.assert_eq(#world.batches, 2)
			close_last(world)
			helpers.assert_eq(world.typed, BOTH)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("surround: pause", function()
	helpers.it("still closes a parenthesis opened before the pause", function()
		World.run(nil, function(world)
			open(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.armed(), 1, "the pending close keeps its single timer")
			helpers.assert_eq(#world.batches, 1)
			world.fire()
			close_last(world)
			assert_done(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
		end)
	end)

	helpers.it("waits for the terminal of an opening still in flight", function()
		World.run(nil, function(world)
			helpers.assert_eq(start(world), true)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.calls.input_cancel, 0)
			world.terminal(world.batches[1], "dispatched")
			world.fire()
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("types no second closing while one is in flight", function()
		World.run(nil, function(world)
			open(world)
			world.fire()
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.batches, 2)
			helpers.assert_eq(#world.armed(), 0)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("arms no extra timer beside a pending retry", function()
		World.run(nil, function(world)
			open(world)
			world.fire()
			world.terminal(world.batches[2], "failed")
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.armed(), 1)
		end)
	end)
end)

helpers.describe("surround: releasing the transaction", function()
	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("cancels when the release answers " .. outcome, function()
			World.run(nil, function(world)
				open(world)
				world.fire()
				world.plan.release = { outcome }
				close_last(world)
				assert_logged(world, "retain release failed")
				helpers.assert_eq(world.calls.input_cancel, 1)
				helpers.assert_eq(logged(world, "error", "terminal cleanup remains"), false)
				assert_done(world)
			end)
		end)

		helpers.it("reports a cancel refused after a " .. outcome .. " release", function()
			World.run(nil, function(world)
				open(world)
				world.fire()
				world.plan.release = { outcome }
				world.plan.input_cancel = { outcome }
				close_last(world)
				assert_logged(world, "terminal cleanup remains pending")
				helpers.assert_eq(world.text.has_pending_text_action(), true)
				world.text.pause_text_actions()
				helpers.assert_eq(world.text.has_pending_text_action(), false)
				helpers.assert_eq(world.text.pause_text_actions(), true)
			end)
		end)
	end
end)
