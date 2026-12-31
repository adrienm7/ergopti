--- tests/unit/platform/input/synthetic_input/publication/test_late_turns.lua

--- ==============================================================================
--- MODULE: Turns, Stops And Failures That Come Late
--- DESCRIPTION:
--- A timer macOS refused may still fire, a stop may be refused and asked again,
--- and work may be queued from the end of other work. Nothing is typed out of its
--- turn, nothing queued is lost, and no debt outlives its last retry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local assert_eq, with_world, PACE = helpers.assert_eq, Publication.with_world, Publication.PACE_SEC

--- Runs a scenario over a doAfter that can refuse a timer yet keep its callback:
--- `world.native.keep_next = true`, then `world.native.late()`.
local function with_kept_callbacks(scenario)
	local make = Native.make
	Native.make = function(options)
		local fixture = make(options)
		local after = fixture.hs_overrides.timer.doAfter
		fixture.hs_overrides.timer.doAfter = function(delay, callback)
			if not fixture.keep_next then return after(delay, callback) end
			fixture.keep_next, fixture.late = false, callback
			return nil
		end
		return fixture
	end
	local ok, failure = pcall(with_world, { deliver_trigger = false }, scenario)
	Native.make = make
	if not ok then error(failure, 0) end
end

--- Dispatches a key whose broker timer is refused.
local function refused_turn(world)
	local tx = world.api.begin("unit.refused", "replacement")
	local batch = world.api.begin_batch(tx)
	world.api.keyStroke(batch, {}, "a")
	world.native.keep_next = true
	world.api.dispatch(batch)
end

helpers.describe("a broker turn macOS refused, or that was taken over", function()
	helpers.it("starts nothing when it fires after all, a new turn being armed", function()
		with_kept_callbacks(function(world)
			refused_turn(world)
			world:deferred("b")
			world.native.late()
			assert_eq(#world.native.triggers, 0)
			world:tick(0)
			world:tick(0)
			assert_eq(#world.native.triggers, 1, "the armed turn starts it")
		end)
	end)

	helpers.it("starts nothing either between two outputs", function()
		with_kept_callbacks(function(world)
			refused_turn(world)
			world:paced()
			world:tick(PACE)
			world:deferred("b")
			world:deferred("c")
			world:turns(PACE, 4)
			assert_eq(#world.native.triggers, 1, "b is on its way")
			world.native.deliver_posted_trigger()
			world.native.late()
			assert_eq(#world.native.triggers, 1, "c waits for its own turn")
		end)
	end)

	helpers.it("is inert once paced output took the queue over", function()
		with_world({ deliver_trigger = false }, function(world)
			world:paced()
			world:tick(0)
			world:deferred("b")
			world:deferred("c")
			local late
			for _, entry in ipairs(world.native.timers) do if entry.delay == 0 then late = entry.callback end end
			helpers.assert_not_nil(late, "a turn was armed")
			world:turns(PACE, 6)
			local before = #world.native.triggers
			world.native.deliver_posted_trigger()
			late()
			assert_eq(#world.native.triggers, before)
		end)
	end)
end)

helpers.describe("work queued from the end of paced output", function()
	helpers.it("is typed whole, one output after the other", function()
		with_world({ deliver_trigger = false }, function(world)
			local owner, tx = world:prepare_paced()
			local ends = {}
			world.api.on_complete(tx, function()
				for _, key in ipairs({ "a", "b" }) do
					local _, next_tx = world:deferred(key)
					world.api.on_complete(next_tx, function(_, status) ends[#ends + 1] = key .. " " .. status end)
				end
			end)
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			world.api.leave_callback(true)
			world:turns(PACE, 6)
			for _ = 1, 3 do world:tick(0) end
			assert_eq(#world.native.triggers, 1, "one output in flight at a time")
			world.native.deliver_trigger = true
			world.native.deliver_posted_trigger()
			world:settle()
			assert_eq(ends, { "a complete", "b complete" })
			world:assert_quiet("two outputs queued by an end")
		end)
	end)
end)

helpers.describe("a transaction failed by its own dispatch observer", function()
	helpers.it("is told of its end before the failing call returns", function()
		with_world(nil, function(world)
			local owner, tx = world:prepare_paced()
			local heard = {}
			world.api.on_dispatched(tx, function()
				world.api.fail(tx, "refused by its producer")
				heard[#heard + 1] = "failed"
			end)
			world.api.on_complete(tx, function(_, status) heard[#heard + 1] = "ends " .. status end)
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			world.api.leave_callback(true)
			world:settle()
			assert_eq(heard, { "ends failed", "failed" })
		end)
	end)
end)

helpers.describe("a reserved successor whose timer refuses to stop", function()
	helpers.it("is stopped by the next cancellation", function()
		with_world({ timer_stop_failures_by_call = { [1] = 1 } }, function(world)
			local owner = world:reserved()
			world.api.cancel_reserved_successor(owner)
			assert_eq(world.api.stats().pending_periodic_cleanup, 1, "the refused stop is a debt")
			world.api.cancel_reserved_successor(owner)
			assert_eq(world.api.stats().pending_periodic_cleanup, 0)
		end)
	end)

	helpers.it("owes nothing once its timer is gone, though the stop said it failed", function()
		with_world(nil, function(world)
			local owner, cancel = world:reserved(), world.scheduler.cancel
			world.scheduler.cancel = function(timer) cancel(timer); error("too late", 0) end
			world.api.cancel_reserved_successor(owner)
			world.scheduler.cancel = cancel
			world.api.cancel_reserved_successor(owner)
			assert_eq(world.api.stats().pending_periodic_cleanup, 0)
		end)
	end)
end)

helpers.describe("a wait for idle whose timer cannot be stopped yet", function()
	helpers.it("is told once the stop is accepted, and not before", function()
		with_world(nil, function(world)
			local told, cancel, tick = 0, world.scheduler.cancel, world.api.IDLE_WAITER_TICK_SEC
			world.api.when_idle(function() told = told + 1 end)
			world.scheduler.cancel = function() return false end
			world:tick(tick)
			world:tick(tick)
			assert_eq(told, 0)
			world.scheduler.cancel = cancel
			world:tick(tick)
			assert_eq({ told, world.api.stats().pending_periodic_cleanup }, { 1, 0 })
		end)
	end)
end)

helpers.describe("a sealed paste that still waits", function()
	helpers.it("takes one more key of its own action", function()
		with_world(nil, function(world)
			local tx = world:guarded()
			assert_eq((world.api.emit_key_stroke({}, "z", 0, tx)), true)
		end)
	end)
end)

helpers.describe("an end that fails while it reports a sibling", function()
	--- Makes the next error line raise, as a full disk does.
	local function break_next_error_line(world)
		local write = world.native.logger.error
		world.native.logger.error = function(...)
			world.native.logger.error = write
			error("disk full", 0)
		end
	end

	helpers.it("is named in the log, confirmed or not", function()
		with_world(nil, function(world)
			world:deferred("a")
			world:deferred("b")
			world:tick(0)
			break_next_error_line(world)
			world.native.fail_next_do_after = true
			world:tick(0)
			world:settle()
			assert_eq(world:logged("error", "Synthetic dispatch confirmation failed - "), 1)
		end)
		with_world({ deliver_trigger = false }, function(world)
			world:deferred("a")
			world:deferred("b")
			world:tick(0)
			break_next_error_line(world)
			-- The confirmation's timer, then the one of the next turn, are refused.
			world.native.options.do_after_failures = 1
			world.native.options.fail_on_do_after_call = world.native.do_after_calls + 3
			world.native.deliver_posted_trigger()
			world:settle()
			assert_eq(world:logged("error", "Cannot terminate unconfirmed synthetic batch - "), 1)
		end)
	end)
end)
