--- tests/unit/platform/input/synthetic_input/publication/test_pending_adoption.lua

--- ==============================================================================
--- MODULE: Pending Output Adoption
--- DESCRIPTION:
--- Real input takes the older deferred output with it, in order and exactly once,
--- up to the first output that must keep its own cadence, target or gate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local UNDELIVERED = { deliver_trigger = false }

--- Joins the keys of returned events, one letter per edge.
--- @param events table|nil Events.
--- @return string keys
local function keys(events)
	local names = {}
	for index, event in ipairs(events or {}) do names[index] = tostring(event.unicode or event.key) end
	return table.concat(names)
end

--- The keys the pump last returned to Quartz.
local function last_delivery(world)
	local delivery = world.native.pump_deliveries[#world.native.pump_deliveries]
	return delivery and keys(delivery.events) or nil
end

helpers.describe("a physical event carries the older deferred output", function()
	helpers.it("takes the posted head and its siblings in queue order", function()
		with_world(UNDELIVERED, function(world)
			local first, second = world:deferred("a"), world:deferred("b")
			world:tick(0)
			helpers.assert_eq(world.native.trigger_posts, 1)
			helpers.assert_eq(world:live(world.api.PUMP_DELIVERY_TIMEOUT_SEC), 1)
			local records = world.api.stats().records
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(keys(fence.events), "aabb")
			helpers.assert_eq(#fence.batches, 2)
			helpers.assert_eq(fence.consume_original, nil)
			helpers.assert_eq(first.status .. "," .. second.status, "handed_off,handed_off")
			helpers.assert_eq(world.api.stats().pending, 0)
			helpers.assert_eq(world.api.stats().records, records - 1, "the retired trigger keeps no record")
			helpers.assert_eq(world:live(world.api.PUMP_DELIVERY_TIMEOUT_SEC), 0, "its watchdog is stopped")
			local consume, events = world.native.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the late trigger is swallowed")
			helpers.assert_eq(events, nil, "and types nothing twice")
			world.native.deliver_trigger = true
			local third = world:deferred("c")
			world:settle()
			helpers.assert_eq(third.status, "dispatched", "the queue accepts new output")
			world:assert_quiet("an adopted queue")
		end)
	end)

	helpers.it("stops the unused broker turn and arms a new one for later output", function()
		with_world(nil, function(world)
			local batch = world:deferred("a")
			local broker = world.native.timers[1]
			local events = batch.events
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(rawequal(fence.events, events), true, "one batch is handed over without a copy")
			helpers.assert_eq(broker.stopped, true)
			collectgarbage("collect")
			helpers.assert_eq(world.one_shots[1], nil, "the native timer is released")
			local later = world:deferred("b")
			world:settle()
			helpers.assert_eq(later.status, "dispatched")
			helpers.assert_eq(#world.native.pump_deliveries, 1)
			world:assert_quiet("one adopted pair")
		end)
	end)

	helpers.it("stops at paced output and keeps what follows it", function()
		with_world(nil, function(world)
			local first = world:deferred("a")
			local broker = world.native.timers[1]
			world.api.enter_callback()
			local tx = world:collect({})
			local owner = world.api.prepare_collected_paced(tx, 1, Publication.PACE_US, { id = "terminal" })
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			local later = world:deferred("b")
			local consume, returned = world.api.leave_callback(true)
			helpers.assert_eq(consume, true)
			helpers.assert_eq(keys(returned), "aa", "the older pair leaves with the callback")
			helpers.assert_eq(first.status, "handed_off")
			helpers.assert_eq(world.api.stats().pending, 2)
			helpers.assert_eq(broker.stopped, false, "the kept output still has its broker turn")
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(fence.consume_original, true)
			helpers.assert_eq(fence.events, nil)
			local before_key
			world.before_post = function(event) if event.key == "k" then before_key = last_delivery(world) end end
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up k:down")
			helpers.assert_eq(before_key, "bb", "Quartz already holds the older output when the key comes")
			helpers.assert_eq(later.status, "dispatched")
			world:assert_quiet("paced output between two pairs")
		end)
	end)
end)

helpers.describe("an unopened reservation lets only its predecessor through", function()
	--- Queues a reservation followed by its predecessor's pair and a foreign one.
	--- @param world table World.
	--- @param ready boolean Whether the gate is open.
	--- @return table owner
	--- @return table predecessor
	--- @return table token
	--- @return table foreign
	local function reservation(world, ready)
		local owner, predecessor, token = world:reserved()
		if ready then world.api.activate_reserved_successor(owner) end
		world:deferred("t", { tx = predecessor, token = token })
		local foreign = world:deferred("o")
		return owner, predecessor, token, foreign
	end

	helpers.it("takes the predecessor's output and holds the rest in order", function()
		with_world(nil, function(world)
			world:deferred("a")
			local owner, predecessor, token, foreign = reservation(world, false)
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(keys(fence.events), "aatt")
			helpers.assert_eq(fence.consume_original, true)
			helpers.assert_eq(world.api.stats().pending, 3, "the terminator, the foreign pair and the key")
			for _ = 1, 12 do
				world:tick(0)
				world:tick(world.api.PERIODIC_OWNER_TICK_SEC)
			end
			helpers.assert_eq(world:posted() .. foreign.status, "queued", "nothing overtakes the closed gate")
			world.api.release(predecessor, token)
			helpers.assert_eq(world.api.activate_reserved_successor(owner), true)
			local before_key
			world.before_post = function(event) if event.key == "k" then before_key = last_delivery(world) end end
			world:settle()
			helpers.assert_eq(world:posted(), "return:down return:up k:down")
			helpers.assert_eq(before_key, "oo", "Quartz already holds the older output when the key comes")
			helpers.assert_eq(foreign.status, "dispatched")
			world:assert_quiet("a closed reservation")
		end)
	end)

	helpers.it("takes nothing past an open one", function()
		with_world(nil, function(world)
			local _, predecessor, token = reservation(world, true)
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(fence.events, nil)
			helpers.assert_eq(world.api.stats().pending, 4)
			world.api.release(predecessor, token)
			world:settle()
			world:assert_quiet("an open reservation")
		end)
	end)

	helpers.it("does not take a paced or reserved output of the predecessor", function()
		with_world(nil, function(world)
			local _, predecessor = world:reserved()
			local second = world:prepare_reserved(predecessor)
			world.api.authorize_reserved_successor(second)
			world.api.commit_reserved_successor(second)
			second.batch.tx = predecessor
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(fence.events, nil)
			helpers.assert_eq(second.batch.status, "queued")
		end)
	end)
end)

helpers.describe("revoked output is dropped where real input meets it", function()
	helpers.it("fails the revoked pair, keeps its sibling and the pump", function()
		with_world(nil, function(world)
			world:deferred("w")
			world:settle()
			world.native.deliver_trigger = false
			local tap = world.native.active_tap
			local authority = Publication.authority()
			local revoked, tx = world:deferred("a", { authority = authority })
			world:deferred("b")
			world:tick(0)
			authority.cached = false
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(keys(fence.events), "bb")
			helpers.assert_eq(revoked.status, "failed")
			helpers.assert_contains(tx.failure, "publication is no longer current")
			helpers.assert_eq(world.api.stats().pending, 0)
			helpers.assert_eq(world:logged("error"), 0, "the tap writes no log line itself")
			helpers.assert_eq(tap.enabled, true, "the pump stays to swallow the late trigger")
			world.native.deliver_trigger = true
			local later = world:deferred("c")
			world:settle()
			helpers.assert_eq(later.status, "dispatched")
			helpers.assert_eq(tx.completion_status, "failed")
			world:assert_quiet("a revoked head", 1)
		end)
	end)

	helpers.it("has nothing to return when every pair was revoked", function()
		with_world(nil, function(world)
			local authority = Publication.authority()
			world:deferred("a", { authority = authority })
			authority.cached = false
			helpers.assert_nil(world.api.claim_physical_fence(world:key("k", true, 40)))
			helpers.assert_eq(world.api.stats().pending, 0)
			helpers.assert_eq(world.api.stats().records, 0)
			local later = world:deferred("b")
			world:settle()
			helpers.assert_eq(later.status, "dispatched")
		end)
	end)
end)

helpers.describe("a queue that lost its accounting is not adopted", function()
	--- Breaks one of two queued pairs and expects the event to pass.
	--- @param cause string Logged cause.
	--- @param change function Receives the second batch.
	local function refuse(cause, change)
		with_world(UNDELIVERED, function(world)
			local first, second = world:deferred("a"), world:deferred("b")
			change(second)
			helpers.assert_nil(world.api.claim_physical_fence(world:key("k", true, 40)))
			helpers.assert_eq(first.status, "queued", "the sound pair is untouched")
			helpers.assert_eq(world.native.timers[1].stopped, false, "and keeps its broker turn")
			world:tick(0)
			world:tick(0)
			helpers.assert_eq(world:logged("error", cause), 1, cause)
		end)
	end

	helpers.it("reports the queue it cannot take whole", function()
		refuse("pending FIFO count cannot be adopted atomically", function(batch) batch.status = "handed_off" end)
		refuse("queued batch is not adoption-ready", function(batch) batch.pending_counted = false end)
		refuse("queued batch is not adoption-ready", function(batch) batch.events = {} end)
		refuse("queued batch is not adoption-ready", function(batch) batch.events = "ab" end)
	end)
end)
