--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2a_surround_release.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Transaction Ownership
--- DESCRIPTION:
--- When the surround transaction is released, canceled or completed by the
--- adapter, the action is free again exactly when nothing is owed, and reports a
--- refusal with the adapter's own answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")
local Surround = require("tests.unit.shortcuts.engine.text_actions.wrap.surround_helpers")

local World = H.World
local start, open, close_last = Surround.start, Surround.open, Surround.close_last

--- Opens a surround and sends its closing batch.
local function closing(world)
	open(world)
	world.fire()
end

local function pending(world)
	return world.text.has_pending_text_action()
end

helpers.describe("surround: the adapter's completion", function()
	helpers.it("ignores the completion of another transaction", function()
		World.run(nil, function(world)
			open(world)
			world.transactions[1].on_complete({}, "complete")
			world.fire()
			close_last(world)
			Surround.assert_done(world)
		end)
	end)

	helpers.it("releases nothing twice after a completion that overtook the closing", function()
		World.run(nil, function(world)
			open(world)
			local releases = 0
			world.plan.release = { function() releases = releases + 1 return false end }
			world.plan.dispatch = { function(batch)
				world.complete("complete")
				world.terminal(batch, "dispatched")
				return true
			end }
			world.fire()
			helpers.assert_eq(releases, 0)
			helpers.assert_eq(pending(world), false)
		end)
	end)

	helpers.it("waits for the completion of a canceled opening", function()
		World.run(nil, function(world)
			world.plan.key = { "false" }
			world.plan.input_cancel = { function() return true end }
			helpers.assert_eq(start(world), false)
			helpers.assert_eq(pending(world), true)
			world.complete("cancelled")
			helpers.assert_eq(pending(world), false)
		end)
	end)

	helpers.it("frees a failed opening whose transaction already completed", function()
		World.run(nil, function(world)
			world.plan.dispatch = { function(batch)
				world.complete("failed")
				world.terminal(batch, "failed")
				return false
			end }
			helpers.assert_eq(start(world), false)
			helpers.assert_eq(pending(world), false)
		end)
	end)

	helpers.it("retries the debt of a failed opening at the next press", function()
		World.run(nil, function(world)
			start(world)
			world.plan.input_cancel = { "false" }
			world.terminal(world.batches[1], "failed")
			helpers.assert_eq(start(world), true)
		end)
	end)

	helpers.it("retries the debt of a refused release at the next press", function()
		World.run(nil, function(world)
			closing(world)
			world.plan.release = { "false" }
			world.plan.input_cancel = { "false" }
			close_last(world)
			helpers.assert_eq(pending(world), true)
			helpers.assert_eq(start(world), true)
		end)
	end)
end)

helpers.describe("surround: the adapter's completion, part 2", function()
	helpers.it("takes a release still completing as done", function()
		World.run(nil, function(world)
			closing(world)
			world.plan.release = { function() return true end }
			close_last(world)
			helpers.assert_eq(world.calls.input_cancel, 0)
			H.assert_silent(world, "retain release failed")
			world.complete("complete")
			helpers.assert_eq(pending(world), false)
		end)
	end)

	helpers.it("releases quietly on the healthy path", function()
		World.run(nil, function(world)
			closing(world)
			close_last(world)
			Surround.assert_done(world)
			H.assert_silent(world, "retain release failed")
			H.assert_silent(world, "closing dispatch was not accepted")
		end)
	end)

	helpers.it("cancels a transaction whose token went inactive", function()
		World.run(nil, function(world)
			closing(world)
			world.transactions[1].retain_token.active = false
			local releases = 0
			world.plan.release = { function() releases = releases + 1 return true end }
			close_last(world)
			helpers.assert_eq(releases, 0)
			helpers.assert_eq(world.calls.input_cancel, 1)
			helpers.assert_eq(pending(world), false)
		end)
	end)
end)

-- How each refused cleanup is reported: the adapter's answer, or what it raised
local DETAILS = {
	{ name = "a refused release", port = "release", step = "false",
		says = "retain release failed: false" },
	{ name = "a raising release", port = "release", step = "throw",
		says = "scripted release failure" },
	{ name = "a refused cancel after a release", port = "input_cancel", step = "false",
		says = "terminal cleanup remains pending: false", also = "release" },
	{ name = "a raising cancel after a release", port = "input_cancel", step = "throw",
		says = "scripted input_cancel failure", also = "release" },
}

helpers.describe("surround: refusal details", function()
	for _, case in ipairs(DETAILS) do
		helpers.it("reports " .. case.name, function()
			World.run(nil, function(world)
				closing(world)
				world.plan[case.port] = { case.step }
				if case.also then world.plan[case.also] = { "false" } end
				close_last(world)
				H.assert_logged(world, case.says)
			end)
		end)
	end

	for _, case in ipairs({ { step = "false", says = "cancellation remains pending after failed: false" },
		{ step = "throw", says = "scripted input_cancel failure" } }) do
		helpers.it("reports a " .. case.step .. " cancel of a failed opening", function()
			World.run(nil, function(world)
				start(world)
				world.plan.input_cancel = { case.step }
				world.terminal(world.batches[1], "failed")
				H.assert_logged(world, case.says)
			end)
		end)
	end

	helpers.it("stays quiet when an accepted cancel of a failed opening completes later", function()
		World.run(nil, function(world)
			start(world)
			world.plan.input_cancel = { function() return true end }
			world.terminal(world.batches[1], "failed")
			H.assert_silent(world, "cancellation remains pending")
		end)
	end)

	helpers.it("stays quiet when an accepted fallback cancel completes later", function()
		World.run(nil, function(world)
			closing(world)
			world.plan.release = { "false" }
			world.plan.input_cancel = { function() return true end }
			close_last(world)
			H.assert_silent(world, "terminal cleanup remains pending")
		end)
	end)
end)

helpers.describe("surround: pause while the opening is uncertain", function()
	helpers.it("does not resume before the opening terminal", function()
		World.run(nil, function(world)
			start(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.text.is_text_actions_paused(), true)
		end)
	end)
end)
