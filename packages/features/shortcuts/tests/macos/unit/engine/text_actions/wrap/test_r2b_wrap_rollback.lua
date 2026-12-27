--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2b_wrap_rollback.lua

--- ==============================================================================
--- MODULE: Wrap Selection Rollback Under Refusals
--- DESCRIPTION:
--- A wrap that fails while the clipboard, its restore timer or its paste
--- producer also refuses keeps the clipboard as long as output may still land,
--- gets it back afterwards and names the one stage that failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local DELAYS = World.DELAYS
local PLAIN = World.PLAIN_UTI
local logged = World.logged
local WRAPPED = { [PLAIN] = "(word)" }

local function wrap(world)
	return world.text.wrap_selection("word", "(", ")")
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
end

local function reported(world, fragment)
	world.run_deferred()
	helpers.assert_true(logged(world, "error", fragment), "missing: " .. fragment)
end

local function not_reported(world, fragment)
	world.run_deferred()
	for _, level in ipairs({ "error", "debug" }) do
		helpers.assert_eq(logged(world, level, fragment), false, "unexpected: " .. fragment)
	end
end

--- Scripts the focus loss that happens just before Cmd+V.
local function lose_focus_before_paste(world)
	world.plan.on_complete = { function(tx, callback)
		tx.on_complete = callback
		world.destination.revoke()
	end }
end

--- Scripts a completion observer refused after the paste was already delivered.
local function deliver_then_refuse_observer(world)
	world.plan.on_complete = { function(tx)
		world.terminal({ tx = tx, events = {} }, "dispatched")
		error("scripted observer failure")
	end }
end

--- Scripts a restore timer the native layer half acquires and hands back.
local function half_acquired(world, holder)
	return function(timer)
		holder.handle = timer.handle
		return timer.handle
	end
end

helpers.describe("wrap rollback: the restore is refused too", function()
	helpers.it("replaces the armed restore timer by the short retry", function()
		World.run(nil, function(world)
			world.plan.begin = { "throw" }
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(#world.armed(), 1)
			helpers.assert_eq(world.armed()[1].delay, DELAYS.clipboard_paste_settle_ms)
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("waits for a restore timer it cannot stop, then restores", function()
		World.run(nil, function(world)
			world.plan.begin = { "throw" }
			world.plan.cancel = { "false" }
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.settle(world.armed()[1].handle)
			assert_restored(world)
		end)
	end)

	helpers.it("asks the dispatcher when the retry timer is refused", function()
		World.run(nil, function(world)
			world.plan.set = { "false" }
			world.plan.restore = { "false", "false" }
			world.plan.after = { "nil" }
			helpers.assert_eq(wrap(world), false)
			world.run_deferred()
			assert_restored(world)
			not_reported(world, "Selection wrapped")
		end)
	end)

	helpers.it("reports a rollback, not a wrap, when the second attempt restores", function()
		World.run(nil, function(world)
			world.plan.set = { "false" }
			world.plan.restore = { "false" }
			helpers.assert_eq(wrap(world), false)
			assert_restored(world)
			not_reported(world, "Selection wrapped")
		end)
	end)

	helpers.it("leaves a half-acquired restore timer out of the rollback", function()
		World.run(nil, function(world)
			world.plan.after = { half_acquired(world, {}) }
			world.plan.cancel = { "false" }
			world.plan.restore = { "false" }
			helpers.assert_eq(wrap(world), false)
			reported(world, "Wrap rollback could not restore the original clipboard: ")
		end)
	end)

	helpers.it("names why the restore timer could not be armed", function()
		World.run(nil, function(world)
			world.plan.after = { "throw" }
			helpers.assert_eq(wrap(world), false)
			world.run_deferred()
			local found = false
			for _, line in ipairs(world.logs) do
				found = found or (line.text:find("aborted at restore timer: ", 1, true) ~= nil
					and line.text:find("scripted after failure", 1, true) ~= nil)
			end
			helpers.assert_true(found, "the scheduler's own error is reported")
		end)
	end)
end)

helpers.describe("wrap rollback: the paste producer", function()
	for _, port in ipairs({ "paste", "seal" }) do
		helpers.it("gets the clipboard back when canceling a refused " .. port .. " takes three tries",
			function()
				World.run(nil, function(world)
					world.plan[port] = { "false" }
					world.plan.input_cancel = { "false", "false" }
					helpers.assert_eq(wrap(world), false)
					assert_restored(world)
				end)
			end)
	end

	helpers.it("cancels nothing before any producer exists", function()
		World.run(nil, function(world)
			world.plan.read = { "nil" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.calls.input_cancel, 0)
		end)
	end)

	helpers.it("keeps the clipboard while an unobserved producer refuses to cancel", function()
		World.run(nil, function(world)
			world.plan.on_dispatched = { "throw" }
			world.plan.input_cancel = { "false", "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			reported(world, "aborted at paste dispatch observer: ")
			reported(world, "scripted on_dispatched failure")
		end)
	end)

	helpers.it("waits for the completion of a producer that accepted its cancellation", function()
		World.run(nil, function(world)
			local accept = function() return true end
			lose_focus_before_paste(world)
			world.plan.input_cancel = { accept, accept }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.complete("cancelled")
			assert_restored(world)
		end)
	end)

	helpers.it("names only the stage that failed", function()
		World.run(nil, function(world)
			lose_focus_before_paste(world)
			helpers.assert_eq(wrap(world), false)
			assert_restored(world)
			reported(world, "aborted at destination: focus changed")
			not_reported(world, "aborted at paste completion")
		end)
	end)
end)

helpers.describe("wrap rollback: a paste already delivered", function()
	helpers.it("settles at once a transaction whose completion cannot be observed", function()
		World.run(nil, function(world)
			deliver_then_refuse_observer(world)
			helpers.assert_eq(wrap(world), false)
			assert_restored(world)
			reported(world, "aborted at paste completion observer: ")
		end)
	end)

	helpers.it("keeps the snapshot of such a transaction when the restore is refused", function()
		World.run(nil, function(world)
			deliver_then_refuse_observer(world)
			world.plan.restore = { "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			not_reported(world, "Wrap rollback could not restore")
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)

	helpers.it("reports a refused seal of a delivered paste", function()
		World.run(nil, function(world)
			world.plan.seal = { function(tx)
				world.terminal({ tx = tx, events = {} }, "dispatched")
				return false
			end }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			reported(world, "Wrap transaction aborted at paste seal: operation failed.")
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("restores after one grace when a delivered paste completes as failed", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.now = world.now + 0.1
			world.terminal({ tx = world.transactions[1], events = {} }, "dispatched")
			world.complete("failed")
			world.fire()
			assert_restored(world)
			not_reported(world, "aborted at paste completion")
		end)
	end)
end)
