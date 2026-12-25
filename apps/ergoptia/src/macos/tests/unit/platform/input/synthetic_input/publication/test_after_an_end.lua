--- tests/unit/platform/input/synthetic_input/publication/test_after_an_end.lua

--- ==============================================================================
--- MODULE: Synthetic Input After an End
--- DESCRIPTION:
--- The end of one serialized output changes nothing for the next: observers are
--- told after the current turn, a cause stays the first one, a refused timer owes
--- exactly its own stop, and the output in flight keeps its turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world

--- Whether the end of a transaction is told inside the call that ends it.
local function told_inline(world)
	local told = false
	local tx = world.api.begin("unit.probe", "action")
	world.api.on_complete(tx, function() told = true end)
	world.api.seal(tx)
	local inline = told
	world:settle()
	helpers.assert_eq(told, true, "it is told in the end")
	return inline
end

--- The scheduler ticks a paced output needs until its observer hears of it.
local function ticks_until_told(world)
	local _, tx = world:paced()
	local told = false
	world.api.on_complete(tx, function() told = true end)
	for count = 1, 12 do
		world:tick(Publication.PACE_SEC)
		if told then return count end
	end
	error("the paced output never ended")
end

helpers.describe("observers after a serialized output", function()
	helpers.it("still hear of the next transaction after the current turn", function()
		with_world(nil, function(world)
			local first = ticks_until_told(world)
			helpers.assert_eq(told_inline(world), false, "after one paced output")
			helpers.assert_eq(ticks_until_told(world), first, "a second one is told on the same tick as the first")
			helpers.assert_eq(told_inline(world), false, "after two")
		end)
	end)

	helpers.it("still hear of it after withdrawn reservations", function()
		with_world(nil, function(world)
			for round = 1, 2 do
				local owner, told = world:reserved(), nil
				world.api.on_reserved_complete(owner, function(_, status) told = status end)
				helpers.assert_eq(world.api.cancel_reserved_successor(owner), true)
				helpers.assert_eq(told, "cancelled", "the withdrawal answers at once, round " .. round)
				helpers.assert_eq(told_inline(world), false, "round " .. round)
			end
		end)
	end)

	helpers.it("read the first cause when the output ended well after a failure", function()
		with_world(nil, function(world)
			local _, tx = world:paced()
			helpers.assert_eq(world.api.fail(tx, "the producer gave up"), true)
			world:settle()
			helpers.assert_eq({ tx.completion_status, tx.failure }, { "failed", "the producer gave up" })
		end)
	end)
end)

helpers.describe("a transaction that is over", function()
	helpers.it("takes no loopback, and says why", function()
		with_world(nil, function(world)
			local tx = world.api.begin("unit.over", "action")
			world.api.seal(tx)
			Publication.assert_refused(function() world.api.emit_loopback_key_stroke({}, "f16", 0, tx) end,
				"transaction is no longer active", "a loopback of a finished transaction")
			world:settle()
			world:assert_quiet("nothing was opened")
		end)
	end)

	helpers.it("ends a guarded pair cancelled by its own key without a second report", function()
		with_world(nil, function(world)
			local tx = world.api.begin("unit.guarded", "action", Publication.authority().guard)
			local batch_key = world.api.keyStroke
			world.api.keyStroke = function(batch, ...)
				local answer = batch_key(batch, ...)
				world.api.cancel(tx)
				return answer
			end
			helpers.assert_eq(pcall(world.api.emit_guarded_key_stroke, { "cmd" }, "v", tx), false)
			world.api.keyStroke = batch_key
			world:settle()
			helpers.assert_eq(world:posted(), "")
			world:assert_quiet("a pair cancelled while it was built")
		end)
	end)
end)

helpers.describe("the output in flight", function()
	helpers.it("keeps its turn when a reservation behind it is withdrawn", function()
		with_world({ deliver_trigger = false }, function(world)
			world:deferred("a")
			local owner = world:reserved()
			world:deferred("b")
			world:tick(0)
			helpers.assert_eq(world.native.trigger_posts, 1, "the first output is in flight")
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), true)
			for _ = 1, 6 do world:tick(0) end
			helpers.assert_eq(world.native.trigger_posts, 1, "the next one waits for it")
			world.native.deliver_posted_trigger()
			world.native.deliver_trigger = true
			world:settle()
			helpers.assert_eq(#world.native.pump_deliveries, 2)
		end)
	end)

	helpers.it("lets output behind it wait when the broker turn is refused", function()
		with_world(nil, function(world)
			local _, paced = world:paced()
			local tx = world.api.begin("unit.behind", "action")
			local batch = world.api.begin_batch(tx)
			world.api.keyStroke(batch, {}, "z")
			world.api.seal(tx)
			world.native.fail_next_do_after = true
			helpers.assert_eq(world.api.dispatch(batch), true, "the paced output will wake the queue itself")
			world:settle()
			helpers.assert_eq({ paced.completion_status, tx.completion_status }, { "complete", "complete" })
			world:assert_quiet("a refused turn behind paced output", 1)
		end)
	end)

	helpers.it("posts a guarded key-down before its key-up, even when its post runs the pump", function()
		with_world(nil, function(world)
			local _, batch = world:guarded()
			world.before_post = function() batch.paced_owner.pump() end
			world:settle()
			helpers.assert_eq(world:posted(), "v:down v:up")
		end)
	end)
end)

helpers.describe("an output whose timer was refused", function()
	helpers.it("may be prepared again in the same callback", function()
		with_world({ timer_start_modes_by_call = { [1] = "false" } }, function(world)
			local refused, tx = world:prepare_paced()
			helpers.assert_nil(refused)
			local owner = world.api.prepare_collected_paced(tx, 1, Publication.PACE_US, { id = "terminal" })
			helpers.assert_not_nil(owner, "the refusal left no owner behind")
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			world.api.leave_callback(true)
			world:settle()
			helpers.assert_eq(tx.completion_status, "complete")
		end)
	end)

	helpers.it("ends a guarded pair by itself, although it was cancelled while its timer stops", function()
		with_world({ timer_stop_failures = 2 }, function(world)
			local tx = world:guarded()
			for _ = 1, 2 do world:tick(world.api.PERIODIC_OWNER_TICK_SEC) end
			helpers.assert_eq(world:posted(), "v:down v:up")
			helpers.assert_nil(tx.completion_status, "its timer has not stopped yet")
			helpers.assert_eq(world.api.cancel(tx), false, "the pair is out and ends by itself")
			world:settle()
			helpers.assert_eq(tx.completion_status, "cancelled")
		end)
	end)
end)

helpers.describe("a replay whose timer was refused", function()
	--- Claims a fence behind paced output while the next timer start is refused.
	local function refused_replay(stop_failures)
		local debt
		with_world({ timer_start_modes_by_call = { [2] = "false" }, timer_stop_failures_by_call = { [2] = stop_failures } }, function(world)
			world:paced()
			helpers.assert_nil(world.api.claim_physical_fence(world:key("k", true, 40)), "the key passes untouched")
			debt = world.api.stats().pending_periodic_cleanup
			world:settle()
			helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 0, "the stop is settled in the end")
		end)
		return debt
	end

	helpers.it("owes its stop only while it is refused too", function()
		helpers.assert_eq(refused_replay(0), 0, "a timer already stopped owes nothing")
		helpers.assert_eq(refused_replay(3), 1, "a timer that may still run holds the lifecycle open")
	end)
end)
