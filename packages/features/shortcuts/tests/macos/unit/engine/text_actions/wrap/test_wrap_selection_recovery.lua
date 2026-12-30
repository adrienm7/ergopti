--- tests/unit/shortcuts/engine/text_actions/wrap/test_wrap_selection_recovery.lua

--- ==============================================================================
--- MODULE: Wrap Selection Restore Recovery And Pause
--- DESCRIPTION:
--- A wrap whose restore is refused keeps the clipboard and retries by timer,
--- then by the lifecycle dispatcher. A pause cancels an unsent paste, keeps a
--- sent one on the clipboard for its grace and stays closed until settled.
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
	helpers.assert_eq(#world.armed(), 0)
end

local function assert_owned(world)
	helpers.assert_eq(world.clipboard, WRAPPED)
	helpers.assert_eq(world.text.has_pending_text_action(), true)
	helpers.assert_eq(wrap(world), false)
end

local function reported(world, fragment)
	world.run_deferred()
	helpers.assert_true(logged(world, "error", fragment), "missing: " .. fragment)
end

--- A wrap whose paste completed, waiting for its restore timer.
local function completed(world)
	helpers.assert_eq(wrap(world), true)
	world.complete("complete")
end

local UNARMED = {
	{ name = "the dispatcher refuses", defer = { "false" } },
	{ name = "the dispatcher raises", defer = { "throw" } },
	{ name = "there is no dispatcher", options = { no_defer = true } },
}

helpers.describe("wrap selection: a refused restore is retried", function()
	helpers.it("retries after the paste settle delay", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.restore = { "false" }
			world.fire()
			assert_owned(world)
			helpers.assert_eq(world.armed()[1].delay, DELAYS.clipboard_paste_settle_ms)
			world.fire()
			assert_restored(world)
			reported(world, "Wrap clipboard restore failed: ")
		end)
	end)

	helpers.it("falls back to the dispatcher when no retry timer can be armed", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			world.fire()
			assert_owned(world)
			world.run_deferred()
			assert_restored(world)
		end)
	end)

	helpers.it("asks the dispatcher once, then keeps the snapshot", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.restore = { "false", "false" }
			world.plan.after = { "nil", "nil" }
			world.fire()
			world.run_deferred()
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.run_deferred()
			helpers.assert_true(logged(world, "error", "no retry dispatcher was available"))
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)

	for _, case in ipairs(UNARMED) do
		helpers.it("keeps the snapshot when " .. case.name, function()
			World.run(case.options, function(world)
				completed(world)
				world.plan.restore = { "false" }
				world.plan.after = { "nil" }
				world.plan.defer = case.defer
				world.fire()
				helpers.assert_eq(world.clipboard, WRAPPED)
				helpers.assert_eq(world.text.has_pending_text_action(), true)
				helpers.assert_eq(world.text.pause_text_actions(), true)
				assert_restored(world)
			end)
		end)
	end

	helpers.it("recovers a rollback whose restore is refused too", function()
		World.run(nil, function(world)
			world.plan.set = { "false" }
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			helpers.assert_eq(wrap(world), false)
			reported(world, "Wrap rollback could not restore the original clipboard: ")
			while #world.armed() > 0 do world.fire() end
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap selection: a refused restore is retried, part 2", function()
	helpers.it("waits for an unstoppable restore timer before retrying", function()
		World.run(nil, function(world)
			local half
			world.plan.after = { function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false", "false", "false" }
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			world.settle(half)
			assert_restored(world)
		end)
	end)

	helpers.it("retries once a half-acquired retry timer settles", function()
		World.run(nil, function(world)
			completed(world)
			local half
			world.plan.restore = { "false" }
			world.plan.after = { function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false" }
			world.fire()
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.settle(half)
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap selection: pause", function()
	helpers.it("cancels an unsent paste and restores at once", function()
		World.run(nil, function(world)
			wrap(world)
			helpers.assert_eq(world.text.pause_text_actions(), true)
			helpers.assert_eq(world.calls.input_cancel, 1)
			assert_restored(world)
		end)
	end)

	helpers.it("stays closed until a producer that refused cancellation ends", function()
		World.run(nil, function(world)
			wrap(world)
			world.plan.input_cancel = { "false", "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			helpers.assert_eq(#world.armed(), 0, "the restore timer is withdrawn")
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			helpers.assert_eq(world.text.is_text_actions_paused(), true)
			world.complete("cancelled")
			assert_restored(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
			helpers.assert_eq(wrap(world), true)
		end)
	end)

	helpers.it("keeps a sent paste for its grace, with one cleanup timer", function()
		World.run(nil, function(world)
			completed(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(#world.armed(), 1)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.fire()
			assert_restored(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
		end)
	end)

	helpers.it("tries the restore again when it is refused once as the grace ends", function()
		World.run(nil, function(world)
			completed(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.plan.restore = { "false" }
			world.fire()
			assert_restored(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
		end)
	end)

	helpers.it("restores at once when the grace already elapsed", function()
		World.run(nil, function(world)
			completed(world)
			world.now = world.now + 1
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)

	helpers.it("reports a refused grace timer and keeps the paste", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.after = { "nil" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			reported(world, "Paste grace cleanup timer was refused: ")
			world.now = world.now + 1
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap selection: pause, part 2", function()
	helpers.it("arms no grace timer while the old one cannot be stopped", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.cancel = { "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(#world.armed(), 1)
			helpers.assert_eq(world.armed()[1].delay, DELAYS.clipboard_restore_ms)
			helpers.assert_eq(world.clipboard, WRAPPED)
		end)
	end)

	helpers.it("reports a paused restore that stays refused", function()
		World.run(nil, function(world)
			wrap(world)
			world.plan.restore = { "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			reported(world, "Paused wrap clipboard restore remains pending: ")
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)

	helpers.it("keeps the grace of a key-down already attempted", function()
		World.run(nil, function(world)
			wrap(world)
			local tx = world.transactions[1]
			world.terminal({ tx = tx, events = {}, native_down_attempted = true }, "failed")
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.fire()
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap selection: how the paste producer ends", function()
	helpers.it("rolls back a paste that failed before delivery", function()
		World.run(nil, function(world)
			wrap(world)
			world.complete("failed")
			assert_restored(world)
			reported(world, "aborted at paste completion: failed")
		end)
	end)

	helpers.it("keeps the grace of a delivered paste that then failed", function()
		World.run(nil, function(world)
			wrap(world)
			world.terminal({ tx = world.transactions[1], events = {} }, "dispatched")
			world.complete("failed")
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.fire()
			assert_restored(world)
		end)
	end)
end)
