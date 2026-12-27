--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2b_wrap_restore_retries.lua

--- ==============================================================================
--- MODULE: Wrap Selection Restore Retries And Pause Cleanup
--- DESCRIPTION:
--- One restore attempt is made per occasion, a retry is asked from the
--- dispatcher only when no timer can carry it, and a pause restores once, after
--- the paste grace, without repeating what is already pending.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PLAIN = World.PLAIN_UTI
local logged = World.logged
local WRAPPED = { [PLAIN] = "(word)" }
local SETTLING = "wrap post-paste settling retry"
local RESTORING = "wrap clipboard restore retry"

local function wrap(world)
	return world.text.wrap_selection("word", "(", ")")
end

local function completed(world)
	helpers.assert_eq(wrap(world), true)
	world.complete("complete")
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
end

--- How many lines of one level hold a fragment.
local function occurrences(world, level, fragment)
	local count = 0
	for _, line in ipairs(world.logs) do
		if line.level == level and line.text:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

--- How many dispatcher callbacks of one label are queued.
local function queued(world, label)
	local count = 0
	for _, item in ipairs(world.deferred) do
		if item.label == label then count = count + 1 end
	end
	return count
end

--- Scripts a timer the native layer half acquires and cannot stop at once.
local function half_acquire(world)
	local holder = {}
	world.plan.after = { function(timer)
		holder.handle = timer.handle
		return timer.handle
	end }
	world.plan.cancel = { "false" }
	return holder
end

--- A refused restore whose retry timer is half acquired.
local function stuck_retry(world)
	completed(world)
	local holder = half_acquire(world)
	world.plan.restore = { "false" }
	world.fire()
	return holder
end

helpers.describe("wrap restore: one attempt per occasion", function()
	helpers.it("attempts once when the retry armed after a settlement fires", function()
		World.run(nil, function(world)
			local holder = stuck_retry(world)
			world.plan.restore = { "false" }
			world.settle(holder.handle)
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			local before = world.calls.restore
			world.fire()
			helpers.assert_eq(world.calls.restore, before + 1)
			helpers.assert_eq(world.clipboard, WRAPPED)
		end)
	end)

	helpers.it("attempts once when the restore rearmed after the paste fires", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.fire()
			world.complete("complete")
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			local before = world.calls.restore
			world.fire()
			helpers.assert_eq(world.calls.restore, before + 1)
			helpers.assert_eq(world.clipboard, WRAPPED)
		end)
	end)

	helpers.it("attempts once when the retry armed by the dispatcher fires", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.fire()
			world.plan.after = { "nil", "nil" }
			world.complete("complete")
			world.run_deferred()
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			local before = world.calls.restore
			world.fire()
			helpers.assert_eq(world.calls.restore, before + 1)
			helpers.assert_eq(world.clipboard, WRAPPED)
		end)
	end)

	helpers.it("keeps the dispatcher fallback on the attempt made at a settlement", function()
		World.run(nil, function(world)
			local holder = stuck_retry(world)
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			world.settle(holder.handle)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.run_deferred()
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap restore: what a stuck timer leaves pending", function()
	helpers.it("asks the dispatcher for nothing while a half-acquired retry will settle", function()
		World.run(nil, function(world)
			stuck_retry(world)
			helpers.assert_eq(queued(world, RESTORING), 0)
		end)
	end)

	helpers.it("restores once when two dispatcher retries are queued", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.fire()
			local first = half_acquire(world)
			world.complete("complete")
			helpers.assert_eq(queued(world, SETTLING), 1)
			local second = half_acquire(world)
			world.settle(first.handle)
			helpers.assert_eq(queued(world, SETTLING), 2)
			world.now = world.now + 1
			world.plan.cancel = { "false" }
			world.run_deferred()
			world.run_deferred()
			helpers.assert_eq(world.clipboard, world.initial)
			helpers.assert_eq(occurrences(world, "debug", "Selection wrapped"), 1)
			helpers.assert_true(logged(world, "error",
				"Paste settling timer was refused: prior restore timer cleanup remains pending."))
			world.settle(second.handle)
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap restore: what the dispatcher is asked", function()
	helpers.it("asks nothing while the timers are accepted", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.now = world.now + 0.1
			world.complete("complete")
			world.fire()
			helpers.assert_eq(#world.deferred, 0)
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("reports nothing when the restore is rearmed after a late paste", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.fire()
			world.complete("complete")
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(#world.armed(), 1)
		end)
	end)

	helpers.it("asks for one settling retry, not a chain", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.fire()
			world.plan.after = { "nil", "nil", "nil" }
			world.complete("complete")
			helpers.assert_eq(queued(world, SETTLING), 1)
			world.run_deferred()
			helpers.assert_eq(queued(world, SETTLING), 0)
		end)
	end)

	for _, accepted in ipairs({ true, false }) do
		helpers.it("reports an unrestorable clipboard only when the dispatcher refuses: "
			.. tostring(not accepted), function()
			World.run(nil, function(world)
				completed(world)
				world.plan.restore = { "false" }
				world.plan.after = { "nil" }
				-- The first deferred call is the refusal diagnostic, the second the retry
				local pass = function() return true end
				world.plan.defer = { pass, accepted and pass or "false" }
				world.fire()
				world.run_deferred()
				helpers.assert_eq(logged(world, "error", "no retry dispatcher was available"),
					not accepted)
			end)
		end)
	end

	helpers.it("does nothing for a retry that runs while paused", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.restore = { "false" }
			world.plan.after = { "nil" }
			world.fire()
			world.plan.restore = { "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			local before = world.calls.restore
			world.run_deferred()
			helpers.assert_eq(world.calls.restore, before)
			helpers.assert_eq(world.clipboard, WRAPPED)
		end)
	end)
end)

helpers.describe("wrap pause cleanup", function()
	helpers.it("cancels no producer once the paste completed", function()
		World.run(nil, function(world)
			completed(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.calls.input_cancel, 0)
		end)
	end)

	helpers.it("leaves the restore to the pending grace timer", function()
		World.run(nil, function(world)
			completed(world)
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.now = world.now + 1
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.clipboard, WRAPPED)
			world.fire()
			assert_restored(world)
		end)
	end)

	helpers.it("reports nothing about a restore that succeeded", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			helpers.assert_eq(world.text.pause_text_actions(), true)
			world.run_deferred()
			helpers.assert_eq(logged(world, "error", "remains pending"), false)
		end)
	end)

	helpers.it("stays paused while the restore is refused", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.plan.restore = { "false", "false" }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			helpers.assert_eq(world.text.resume_text_actions(), false)
			helpers.assert_eq(world.text.is_text_actions_paused(), true)
		end)
	end)

	helpers.it("reports a pause whose timer stop was refused, even once it settled", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			world.plan.cancel = { function(handle)
				world.settle(handle)
				return false
			end }
			helpers.assert_eq(world.text.pause_text_actions(), false)
			assert_restored(world)
			helpers.assert_eq(world.text.pause_text_actions(), true)
		end)
	end)

	helpers.it("arms the grace once the unstoppable restore timer settles", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.cancel = { "false" }
			local handle = world.armed()[1].handle
			helpers.assert_eq(world.text.pause_text_actions(), false)
			world.settle(handle)
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap pause cleanup, part 2", function()
	helpers.it("names the restore timer whose settlement cannot be observed", function()
		World.run(nil, function(world)
			world.plan.observe = { "false" }
			helpers.assert_eq(wrap(world), true)
			helpers.assert_true(logged(world, "error",
				"Wrap clipboard restore timer settlement observer was refused"))
		end)
	end)

	helpers.it("names the grace timer whose settlement cannot be observed", function()
		World.run(nil, function(world)
			completed(world)
			world.plan.observe = { "false" }
			world.text.pause_text_actions()
			helpers.assert_true(logged(world, "error",
				"Wrap paste grace cleanup timer settlement observer was refused"))
		end)
	end)
end)
