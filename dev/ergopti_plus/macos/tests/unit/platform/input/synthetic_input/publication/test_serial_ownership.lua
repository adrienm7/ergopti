--- tests/unit/platform/input/synthetic_input/publication/test_serial_ownership.lua

--- ==============================================================================
--- MODULE: Serial Queue Ownership
--- DESCRIPTION:
--- Each queued output is woken by its own periodic timer alone: a sibling's turn,
--- a late broker turn or a stale timer never starts it early, twice or not at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local PACE = Publication.PACE_SEC
local with_world = Publication.with_world

helpers.describe("a periodic turn starts only its own queue head", function()
	helpers.it("leaves a sibling alone while another output is under way", function()
		with_world(nil, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			world:paced()
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(fence.consume_original, true)
			helpers.assert_eq(world:turns(tick, 1), "0", "the key is not the head")
			helpers.assert_eq(world:turns(PACE, 1), "2")
			helpers.assert_eq(world:turns(tick, 2), "0,0", "the head is under way")
			helpers.assert_eq(world:turns(PACE, 2), "2,0")
			helpers.assert_eq(world:turns(tick, 2), "1,0")
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up k:down")
			world:assert_quiet("a key behind paced output")
		end)
	end)

	helpers.it("takes over from the broker without starting a sibling early", function()
		with_world({ deliver_trigger = false }, function(world)
			world:paced()
			local second = world:deferred("b")
			local broker = world.native.timers[#world.native.timers]
			helpers.assert_eq(world:live(0), 1, "the sibling asked for a broker turn")
			helpers.assert_eq(world:turns(PACE, 1), "2")
			helpers.assert_eq(broker.stopped, true, "the head took over, the broker turn is stopped")
			collectgarbage("collect")
			helpers.assert_eq(world.one_shots[1], nil, "and its native timer is released")
			local third = world:deferred("c")
			local fourth = world:deferred("d")
			world:turns(PACE, 2)
			helpers.assert_eq(world.native.trigger_posts, 1, "the sibling follows on the settlement turn")
			helpers.assert_eq(second.status, "queued")
			world.native.deliver_posted_trigger()
			helpers.assert_eq(world:live(0) > 0, true)
			world:tick(0)
			helpers.assert_eq(second.status, "dispatched")
			broker.callback()
			helpers.assert_eq(world.native.trigger_posts, 1, "a late delivery of the stopped turn is inert")
			world.native.deliver_trigger = true
			world:settle()
			helpers.assert_eq(third.status .. "," .. fourth.status, "dispatched,dispatched")
			world:assert_quiet("a broker overtaken by its head")
		end)
	end)

	helpers.it("starts one ordinary sibling at a time after a completion that queued two", function()
		with_world({ deliver_trigger = false }, function(world)
			local _, tx = world:paced()
			world.api.on_complete(tx, function()
				world:deferred("a")
				world:deferred("b")
			end)
			world:turns(PACE, 3)
			helpers.assert_eq(world.native.trigger_posts, 1)
			world:tick(0)
			world:tick(0)
			helpers.assert_eq(world.native.trigger_posts, 1, "a waiting broker turn does not start the second")
		end)
	end)

	helpers.it("does nothing for an output that is not queued or not committed", function()
		for _, field in ipairs({ "committed", "status" }) do
			with_world(nil, function(world)
				local owner = world:paced()
				if field == "committed" then owner.committed = false else owner.batch.status = "cancelled" end
				helpers.assert_eq(world:turns(PACE, 1), "0")
				world:tick(0)
				helpers.assert_eq(world:logged("error"), 0, "and it is no fault")
			end)
		end
	end)
end)

helpers.describe("a periodic owner stops with its generation", function()
	for _, case in ipairs({
		{ name = "a superseded generation", change = function(owner) owner.generation = owner.generation + 1 end },
		{ name = "a requested cleanup", change = function(owner) owner.cleanup_requested = true end },
	}) do
		helpers.it("retires its timer on " .. case.name .. " and posts nothing", function()
			with_world({ timer_stop_failures = 1 }, function(world)
				local owner = world:paced()
				case.change(owner)
				helpers.assert_eq(world:turns(PACE, 1), "0")
				helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 1, "a refused stop stays owed")
				world:tick(0)
				helpers.assert_eq(world:logged("error", "Periodic synthetic owner"), 1, "the debt names its owner")
				helpers.assert_eq(world:turns(PACE, 2), "0,-")
				helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 0)
				helpers.assert_eq(world:logged("error", "Periodic synthetic owner"), 1, "and is reported once")
			end)
		end)
	end

	helpers.it("owes the stop of a timer that ran although its start was refused", function()
		-- Two refusals: the scheduler retries once by itself before its next timer.
		with_world({ timer_start_modes_by_call = { "false" }, timer_stop_failures_by_call = { 2 } }, function(world)
			local owner = world:prepare_paced()
			helpers.assert_nil(owner)
			helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 1)
			helpers.assert_eq(world:turns(PACE, 1), "0")
			helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 0)
		end)
	end)

	helpers.it("owes nothing for a refused start already stopped", function()
		with_world({ timer_start_mode = "false" }, function(world)
			helpers.assert_nil((world:prepare_paced()))
			helpers.assert_eq(world.api.stats().pending_periodic_cleanup, 0)
		end)
	end)
end)

helpers.describe("a broken queue entry is reported, never posted", function()
	--- Breaks one queued output and runs its next turn.
	--- @param cause string Logged cause.
	--- @param arrange function Receives the world; returns the tick interval.
	local function report(cause, arrange)
		with_world(nil, function(world)
			local interval = arrange(world)
			helpers.assert_eq(world:turns(interval, 1), "0")
			world:tick(0)
			helpers.assert_eq(world:logged("error", cause), 1, cause)
			helpers.assert_eq(world:logged("error", "Periodic synthetic owner failed"), 1, "the turn is contained")
		end)
	end

	--- Copies an owner without its identity or its commit.
	--- @param owner table Owner.
	--- @param field string Field to alter.
	--- @param value any Its new value.
	--- @return table copy
	local function altered(owner, field, value)
		local copy = {}
		for key, held in pairs(owner) do copy[key] = held end
		copy[field] = value
		return copy
	end

	for _, field in ipairs({ "_marker", "committed" }) do
		helpers.it("refuses an owner whose " .. field .. " is wrong", function()
			report("queued paced batch has no committed owner", function(world)
				local owner = world:paced()
				owner.batch.paced_owner = altered(owner, field, false)
				return PACE
			end)
			report("queued reserved successor has no committed owner", function(world)
				local owner = world:reserved()
				world.api.activate_reserved_successor(owner)
				owner.batch.reserved_owner = altered(owner, field, false)
				return world.api.PERIODIC_OWNER_TICK_SEC
			end)
		end)
	end

	helpers.it("refuses an output without an owner", function()
		report("queued paced batch has no committed owner", function(world)
			world:paced().batch.paced_owner = nil
			return PACE
		end)
	end)
end)

helpers.describe("the end of an owner never depends on its release", function()
	helpers.it("reports a refused release and leaves the queue running", function()
		with_world(nil, function(world)
			local owner = world:paced()
			local release = world.api.release
			world.api.release = function() error("release refused") end
			world:settle()
			world.api.release = release
			helpers.assert_eq(owner.batch.status, "dispatched")
			helpers.assert_eq(world:logged("error", "release refused"), 1)
		end)
	end)

	helpers.it("leaves an owner that is not its own alone", function()
		for _, foreign in ipairs({ "owner", { token = { active = true } } }) do
			with_world(nil, function(world)
				local batch, tx = world:deferred("a")
				batch.paced_owner = foreign
				helpers.assert_eq(world.api.cancel(tx), true)
				world:settle()
				world:assert_quiet("a foreign owner")
			end)
		end
	end)
end)
