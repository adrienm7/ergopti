--- tests/unit/shortcuts/engine/text_actions/wrap/test_plain_paste_recovery.lua

--- ==============================================================================
--- MODULE: Plain Paste Restore Recovery And Pause
--- DESCRIPTION:
--- A clipboard restore that is refused stays owned and is retried by a timer,
--- or by the lifecycle dispatcher when no timer can be armed. A pause cancels
--- the unsent paste and keeps a sent one on the clipboard for its full grace.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local DELAYS = World.DELAYS
local PLAIN = World.PLAIN_UTI
local logged = World.logged

--- Runs a plain paste up to the restore that follows the completed Cmd+V.
local function until_restore(world)
	helpers.assert_eq(world.text.paste_as_plain_text(), true)
	world.fire()
	world.complete("complete")
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

local function assert_owned(world)
	helpers.assert_eq(world.clipboard, { [PLAIN] = "ORIGINAL" })
	helpers.assert_eq(world.text.has_pending_text_action(), true)
	helpers.assert_eq(world.text.paste_as_plain_text(), false)
end

--- Pausing settles whatever is still owed.
local function settle_by_pause(world)
	helpers.assert_eq(world.text.pause_text_actions(), true)
	assert_restored(world)
end

local UNARMED = {
	{ name = "the dispatcher refuses", defer = "false" },
	{ name = "the dispatcher raises", defer = "throw" },
	{ name = "the dispatcher runs inline", defer = function(callback) callback() return true end },
	{ name = "there is no dispatcher", options = { no_defer = true } },
}

helpers.describe("plain paste: a refused restore is retried", function()
	helpers.it("retries on a timer until the clipboard is back", function()
		World.run(nil, function(world)
			until_restore(world)
			world.plan.restore = { "false", "false" }
			world.fire()
			assert_owned(world)
			helpers.assert_true(logged(world, "error", "clipboard restore refused"))
			helpers.assert_eq(#world.armed(), 1)
			helpers.assert_eq(world.fire(), DELAYS.clipboard_restore_ms)
			helpers.assert_true(logged(world, "error", "restore retry refused"))
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)

	for _, outcome in ipairs({ "nil", "throw" }) do
		helpers.it("uses the lifecycle dispatcher when the retry timer is " .. outcome, function()
			World.run(nil, function(world)
				until_restore(world)
				world.plan.restore = { "false" }
				world.plan.after = { outcome }
				world.fire()
				assert_owned(world)
				helpers.assert_eq(#world.armed(), 0)
				helpers.assert_eq(world.run_deferred(), 1)
				assert_restored(world)
			end)
		end)
	end

	helpers.it("keeps retrying after a deferred attempt is refused again", function()
		World.run(nil, function(world)
			until_restore(world)
			world.plan.restore = { "false", "false" }
			world.plan.after = { "nil" }
			world.fire()
			world.run_deferred()
			assert_owned(world)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("reports a raising deferred attempt", function()
		World.run(nil, function(world)
			until_restore(world)
			world.plan.restore = { "false", "false" }
			world.plan.after = { "nil" }
			world.fire()
			world.on_log = function(_, text)
				if text:find("retry refused", 1, true) then error("diagnostic sink failed") end
			end
			world.run_deferred()
			world.on_log = nil
			helpers.assert_true(logged(world, "error", "deferred restore callback failed"))
			settle_by_pause(world)
		end)
	end)
end)

helpers.describe("plain paste: a refused restore is retried, part 2", function()
	for _, case in ipairs(UNARMED) do
		helpers.it("keeps the snapshot and says so when " .. case.name, function()
			World.run(case.options, function(world)
				until_restore(world)
				world.plan.restore = { "false" }
				world.plan.after = { "nil" }
				if case.defer then world.plan.defer = { case.defer } end
				world.fire()
				assert_owned(world)
				helpers.assert_true(logged(world, "error", "restore retry could not be armed"))
				settle_by_pause(world)
			end)
		end)
	end

	helpers.it("waits for a half-acquired retry timer, then arms another", function()
		World.run(nil, function(world)
			until_restore(world)
			local half
			world.plan.restore = { "false" }
			world.plan.after = { function(timer) half = timer.handle return half end }
			world.plan.cancel = { "false" }
			world.fire()
			assert_owned(world)
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(#world.deferred, 0)
			world.settle(half)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("waits for the paste timer to stop before arming the retry", function()
		World.run(nil, function(world)
			world.plan.set = { function() world.destination.revoke() return true end }
			world.plan.restore = { "false" }
			world.plan.cancel = { "false" }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_true(logged(world, "error", "aborted at destination"))
			local paste = world.armed()[1]
			helpers.assert_eq(#world.armed(), 1, "only the unstoppable paste timer remains")
			world.settle(paste.handle)
			helpers.assert_eq(#world.armed(), 1)
			paste.callback()
			helpers.assert_eq(#world.pasted, 0, "the abandoned paste is never sent")
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("arms a single retry when a second stage fails too", function()
		World.run(nil, function(world)
			world.plan.paste = { "false" }
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(world.text.paste_as_plain_text(), true)
			world.fire()
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)
end)

-- A native key-down that was attempted owes the grace even when the paste
-- transaction ends badly
local HANDOFFS = {
	{ name = "a delivered batch", batch = {}, status = "dispatched" },
	{ name = "an attempted key-down", batch = { native_down_attempted = true }, status = "failed" },
}

helpers.describe("plain paste: pause and resume", function()
	helpers.it("cancels an unsent paste and restores at once", function()
		World.run(nil, function(world)
			world.text.paste_as_plain_text()
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
			helpers.assert_eq(#world.pasted, 0)
		end)
	end)

	helpers.it("keeps a completed paste on the clipboard for its grace", function()
		World.run(nil, function(world)
			until_restore(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.text.is_text_actions_paused(), true)
			helpers.assert_eq(world.clipboard, { [PLAIN] = "ORIGINAL" })
			helpers.assert_eq(#world.armed(), 1)
			local remaining = world.fire()
			helpers.assert_eq(remaining <= DELAYS.clipboard_restore_ms + 1e-9 and remaining > 0, true)
			assert_restored(world)
			helpers.assert_eq(world.text.resume_text_actions(), true)
			helpers.assert_eq(world.text.is_text_actions_paused(), false)
		end)
	end)

	for _, case in ipairs(HANDOFFS) do
		helpers.it("keeps the grace when cancellation follows " .. case.name, function()
			World.run(nil, function(world)
				world.text.paste_as_plain_text()
				world.fire()
				local tx = world.transactions[1]
				case.batch.tx, case.batch.events = tx, {}
				world.terminal(case.batch, case.status)
				helpers.assert_eq(world.text.pause_text_actions(), false)
				helpers.assert_eq(world.clipboard, { [PLAIN] = "ORIGINAL" })
				helpers.assert_eq(world.calls.input_cancel, 1)
				world.fire()
				assert_restored(world)
			end)
		end)
	end

	helpers.it("restores at once when an unsent native paste is canceled", function()
		World.run(nil, function(world)
			world.text.paste_as_plain_text()
			world.fire()
			helpers.assert_eq(world.text.pause_text_actions(), true)
			assert_restored(world)
		end)
	end)

	helpers.it("stays refused while a paused restore keeps failing", function()
		World.run(nil, function(world)
			world.text.paste_as_plain_text()
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.text.resume_text_actions(), true)
			assert_restored(world)
		end)
	end)
end)
