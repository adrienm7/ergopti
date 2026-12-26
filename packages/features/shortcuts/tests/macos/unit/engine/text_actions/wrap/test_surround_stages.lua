--- tests/unit/shortcuts/engine/text_actions/wrap/test_surround_stages.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Stages And Refusals
--- DESCRIPTION:
--- surround_with_parens types an opening and a closing parenthesis around the
--- line. A refused opening types nothing and says why; once the opening landed
--- the closing one is retried until it lands, even across a pause.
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

local function assert_done(world, typed)
	helpers.assert_eq(world.typed, typed or BOTH)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

local function assert_pending(world)
	helpers.assert_eq(world.text.has_pending_text_action(), true)
	helpers.assert_eq(start(world), false)
end

local function assert_logged(world, fragment)
	helpers.assert_true(logged(world, "error", fragment), "missing: " .. fragment)
end

helpers.describe("surround: the healthy path", function()
	helpers.it("types the closing parenthesis after a short delay, then is free again", function()
		World.run(nil, function(world)
			open(world)
			helpers.assert_eq(world.typed, { "cmd+left", "(" })
			helpers.assert_eq(world.fire(), 0.04)
			close_last(world)
			assert_done(world)
			helpers.assert_eq(world.transactions[1].done, true)
			helpers.assert_eq(world.calls.input_cancel, 0)
			helpers.assert_eq(world.borrowers.foreign_holder("other"), nil)
			helpers.assert_eq(start(world), true)
		end)
	end)

	helpers.it("runs beside a family that borrows the clipboard, which it never touches", function()
		World.run(nil, function(world)
			world.borrowers.register("apps", function() return true end)
			open(world)
			helpers.assert_eq(world.borrowers.foreign_holder("apps"), nil)
			helpers.assert_eq(world.calls.set, 0)
		end)
	end)

	helpers.it("ignores a repeated or foreign terminal", function()
		World.run(nil, function(world)
			open(world)
			world.terminal(world.batches[1], "dispatched")
			world.terminal({ tx = world.batches[1].tx, events = {} }, "failed")
			for _, observer in ipairs(world.transactions[1].dispatched) do
				observer({}, world.batches[1], "failed")
			end
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			close_last(world)
			close_last(world)
			assert_done(world)
		end)
	end)

	helpers.it("answers true when both terminals arrive inside dispatch", function()
		World.run(nil, function(world)
			world.plan.dispatch = { function(batch)
				world.terminal(batch, "dispatched")
				world.terminal(batch, "failed")
				return true
			end, function(batch)
				world.terminal(batch, "dispatched")
				world.terminal(batch, "failed")
				return true
			end }
			helpers.assert_eq(start(world), true)
			world.fire()
			assert_done(world)
		end)
	end)

	helpers.it("answers true for a terminal delivered inside a dispatch that answered false", function()
		World.run(nil, function(world)
			world.plan.dispatch = { function(batch)
				world.terminal(batch, "dispatched")
				return false
			end }
			helpers.assert_eq(start(world), true)
		end)
	end)

	helpers.it("answers false for an opening that failed inside dispatch", function()
		World.run(nil, function(world)
			world.plan.dispatch = { function(batch)
				world.terminal(batch, "failed")
				return true
			end }
			helpers.assert_eq(start(world), false)
			assert_done(world, {})
		end)
	end)
end)

-- Refusals before any output: the port refused and what the log then names
local OPENING = {
	{ name = "no transaction", plan = { begin = { "nil" } }, says = "surround transaction was not created" },
	{ name = "a raising begin", plan = { begin = { "throw" } }, says = "acquisition failed" },
	{ name = "no retain token", plan = { retain = { "nil" } }, says = "retain token was not created",
		cancels = 1 },
	{ name = "a refused completion observer", plan = { on_complete = { "throw" } },
		says = "acquisition failed", cancels = 1 },
	{ name = "no opening batch", plan = { begin_batch = { "nil" } }, says = "opening batch was not created",
		cancels = 1 },
	{ name = "a refused cursor movement", plan = { key = { "false" } },
		says = "opening cursor movement was refused", cancels = 1 },
	{ name = "a refused parenthesis", plan = { chars = { "false" } },
		says = "opening parenthesis was refused", cancels = 1 },
	{ name = "a refused dispatch observer", plan = { on_dispatched = { "throw" } },
		says = "dispatch observer failed", cancels = 1 },
}

helpers.describe("surround: a refused opening types nothing", function()
	for _, case in ipairs(OPENING) do
		helpers.it(case.name, function()
			World.run(nil, function(world)
				world.plan = case.plan
				helpers.assert_eq(start(world), false)
				assert_done(world, {})
				helpers.assert_eq(#world.batches, 0)
				helpers.assert_eq(world.calls.input_cancel, case.cancels or 0)
				assert_logged(world, case.says)
			end)
		end)
	end

	local PAUSES = {
		{ port = "begin_batch", says = "revoked before opening output" },
		{ port = "key", says = "revoked during opening output" },
		{ port = "chars", says = "revoked before opening callback registration" },
	}
	for _, case in ipairs(PAUSES) do
		helpers.it("stops when a pause arrives inside " .. case.port, function()
			World.run(nil, function(world)
				world.plan[case.port] = { function(first)
					world.text.pause_text_actions()
					if case.port == "begin_batch" then return { tx = first, events = {} } end
					return true
				end }
				helpers.assert_eq(start(world), false)
				helpers.assert_eq(#world.batches, 0)
				helpers.assert_eq(world.text.has_pending_text_action(), false)
				assert_logged(world, case.says)
			end)
		end)
	end

	helpers.it("types nothing when a pause arrives while observing the dispatch", function()
		World.run(nil, function(world)
			world.plan.on_dispatched = { function() world.text.pause_text_actions() end }
			helpers.assert_eq(start(world), false)
			helpers.assert_eq(#world.batches, 0)
			assert_logged(world, "dispatch observer failed")
		end)
	end)

	helpers.it("keeps a transaction it could not cancel until a pause cancels it", function()
		World.run(nil, function(world)
			world.plan.on_complete = { "throw" }
			world.plan.input_cancel = { "false", "false" }
			helpers.assert_eq(start(world), false)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			helpers.assert_eq(world.text.pause_text_actions(), true)
		end)
	end)

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("waits for the terminal when the opening dispatch is " .. outcome, function()
			World.run(nil, function(world)
				world.plan.dispatch = { outcome }
				helpers.assert_eq(start(world), false)
				assert_logged(world, "opening dispatch remains uncertain")
				assert_pending(world)
				world.terminal(world.batches[1], "dispatched")
				world.fire()
				close_last(world)
				assert_done(world)
			end)
		end)
	end

	for _, outcome in ipairs({ "nil", "throw" }) do
		helpers.it("reports a seal that answered " .. outcome, function()
			World.run(nil, function(world)
				world.plan.seal = { outcome }
				helpers.assert_eq(start(world), true)
				assert_logged(world, "seal remains uncertain")
			end)
		end)
	end

	for _, outcome in ipairs({ "true", "false" }) do
		helpers.it("accepts a seal that answered " .. outcome, function()
			World.run(nil, function(world)
				world.plan.seal = { function() return outcome == "true" end }
				helpers.assert_eq(start(world), true)
				helpers.assert_eq(logged(world, "error", "seal remains"), false)
			end)
		end)
	end

	helpers.it("reports a cancellation refused after a failed opening", function()
		World.run(nil, function(world)
			helpers.assert_eq(start(world), true)
			world.plan.input_cancel = { "false" }
			world.terminal(world.batches[1], "failed")
			assert_logged(world, "cancellation remains pending after failed")
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			helpers.assert_eq(world.text.pause_text_actions(), true)
		end)
	end)

	helpers.it("cancels quietly after a failed opening", function()
		World.run(nil, function(world)
			helpers.assert_eq(start(world), true)
			world.terminal(world.batches[1], "failed")
			assert_done(world, {})
			helpers.assert_eq(logged(world, "error", "cancellation remains"), false)
		end)
	end)
end)
