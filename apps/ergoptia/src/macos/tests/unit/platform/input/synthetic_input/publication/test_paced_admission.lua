--- tests/unit/platform/input/synthetic_input/publication/test_paced_admission.lua

--- ==============================================================================
--- MODULE: Paced Publication Admission
--- DESCRIPTION:
--- What prepare_collected_paced accepts, the budget it promises, and every change
--- of ownership authorize_collected_paced refuses before the commit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local assert_refused = Publication.assert_refused
local PREPARE = "adapters.synthetic_input.prepare_collected_paced: "
local AUTHORIZE = "adapters.synthetic_input.authorize_collected_paced: "
local BUDGET = "adapters.synthetic_input.paced_settlement_budget: "

--- Prepares and seals paced output, still inside its callback.
--- @param world table World.
--- @return table owner
--- @return table tx
--- @return table collector
local function sealed(world)
	local owner, tx, collector = world:prepare_paced()
	helpers.assert_not_nil(owner)
	world.api.seal(tx)
	return owner, tx, collector
end

--- Prepares a batch whose native events were tampered with.
--- @param tamper function Receives the batch and its collector.
--- @param cause string Expected cause.
local function refuse_tampered(tamper, cause)
	with_world(nil, function(world)
		local collector = world.api.enter_callback()
		local tx = world:collect({})
		tamper(tx.batches[1], collector)
		assert_refused(function()
			world.api.prepare_collected_paced(tx, 1, 20000, { id = "terminal" })
		end, PREPARE .. cause, cause)
		helpers.assert_eq(world:live(0.02), 0, "no timer is acquired for a refusal")
	end)
end

helpers.describe("prepare_collected_paced accepts only output its callback owns", function()
	helpers.it("answers nothing without a collector, without output and after a cancellation", function()
		with_world(nil, function(world)
			local app = { id = "terminal" }
			local tx = world.api.begin("unit.no-collector", "replacement")
			helpers.assert_nil(world.api.prepare_collected_paced(tx, 1, 20000, app), "no callback is active")
			world.api.enter_callback()
			helpers.assert_nil(world.api.prepare_collected_paced(tx, 1, 20000, app), "the transaction emitted nothing")
			local cancelled = world:collect({})
			world.api.cancel(cancelled)
			helpers.assert_nil(world.api.prepare_collected_paced(cancelled, 1, 20000, app), "its output was withdrawn")
			helpers.assert_eq(world:live(0.02), 0, "no timer is acquired for a refusal")
		end)
	end)

	helpers.it("refuses a request it could not deliver", function()
		with_world(nil, function(world)
			local api = world.api
			api.enter_callback()
			local tx = world:collect({ deletes = 1, text = "X" })
			local app = { id = "terminal" }
			assert_refused(function() api.prepare_collected_paced(tx, 1, 20000, nil) end,
				PREPARE .. "target application", "no target")
			assert_refused(function() api.prepare_collected_paced(tx, 0, 20000, app) end,
				PREPARE .. "delete_pairs", "no erase")
			assert_refused(function() api.prepare_collected_paced(tx, 3, 20000, app) end,
				PREPARE .. "collected batch is shorter", "more erases than output")
			assert_refused(function() api.prepare_collected_paced({}, 1, 20000, app) end,
				"platform.input.synthetic_input: invalid transaction", "a foreign transaction")
			helpers.assert_not_nil(api.prepare_collected_paced(tx, 2, 20000, app), "a batch of erases alone is enough")
			assert_refused(function() api.prepare_collected_paced(tx, 2, 20000, app) end,
				PREPARE .. "callback batch already has an owner", "a second owner")
		end)
	end)

	helpers.it("refuses events it could not post exactly once each", function()
		refuse_tampered(function(batch) batch.events[2] = {} end, "event cannot be posted")
		refuse_tampered(function(batch) batch.events[2] = 7 end, "event cannot be posted")
		refuse_tampered(function(batch) batch.events[2] = batch.events[1] end, "duplicate event identity")
		refuse_tampered(function(_, collector) table.remove(collector.events, 1) end, "batch is not fully owned")
		refuse_tampered(function(batch) batch.mode = "deferred" end, "callback batch already has an owner")
	end)

	helpers.it("accepts the userdata events the native binding builds", function()
		with_world(nil, function(world)
			local collector = world.api.enter_callback()
			local tx = world:collect({ deletes = 1, text = "" })
			local file = assert(io.tmpfile())
			local file_metatable = debug.getmetatable(file)
			local model = tx.batches[1].events[1]
			debug.setmetatable(file, { __index = { post = function(_, app) model:post(app) end } })
			tx.batches[1].events[1], collector.events[1] = file, file
			local owner = world.api.prepare_collected_paced(tx, 1, 20000, { id = "terminal" })
			helpers.assert_not_nil(owner)
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			world.api.leave_callback(true)
			world:settle()
			debug.setmetatable(file, file_metatable)
			file:close()
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(tx.completion_status, "complete")
		end)
	end)
end)

helpers.describe("prepare_collected_paced accepts only output its callback owns, part 2", function()
	helpers.it("leaves the output reversible when no periodic owner can be had", function()
		with_world(nil, function(world)
			world.native.fail_next_timer_new = true
			local owner, tx = world:prepare_paced()
			helpers.assert_nil(owner)
			helpers.assert_eq(world:logged("debug") + world.api.stats().pending_periodic_cleanup, 0)
			local retried = world.api.prepare_collected_paced(tx, 1, 20000, { id = "terminal" })
			helpers.assert_not_nil(retried, "the same output may ask again")
			world.api.cancel(tx)
			helpers.assert_eq(retried.status, "cancelled")
			world.api.leave_callback(false)
			world:settle()
			helpers.assert_eq(world.api.stats().active_transactions, 0, "the refused owner keeps no retain")
			helpers.assert_eq(world.api.stats().records, 0)
			helpers.assert_eq(world:logged("error", "periodic synthetic owner"), 1, "the refusal is reported")
		end)
	end)
end)

helpers.describe("the settlement budget bounds the whole paced delivery", function()
	helpers.it("counts one interval per paced pair, settle turn and trailing turn", function()
		for _, case in ipairs({
			{ spec = { deletes = 2, text = "XY" }, sec = 0.08 },
			{ spec = { deletes = 1, text = "XY", delay_us = 10000, settle_us = 35000 }, sec = 0.08 },
			{ spec = { deletes = 1, text = "X", delay_us = 12000 }, sec = 0.036 },
		}) do
			with_world(nil, function(world)
				local owner = world:prepare_paced(case.spec)
				local budget = world.api.paced_settlement_budget(owner)
				helpers.assert_true(math.abs(budget - case.sec) < 1e-9,
					("expected %.3f s, got %.6f s"):format(case.sec, budget))
			end)
		end
	end)

	helpers.it("refuses a foreign owner and an unusable budget", function()
		with_world(nil, function(world)
			local budget = world.api.paced_settlement_budget
			for _, foreign in ipairs({ 7, "owner", {}, { settlement_budget_sec = 1 } }) do
				assert_refused(function() budget(foreign) end, BUDGET .. "invalid owner", "a foreign owner")
			end
			assert_refused(function() budget(nil) end, BUDGET .. "invalid owner", "no owner")
			local owner = world:prepare_paced()
			for _, value in ipairs({ 0, -1, "1", false }) do
				owner.settlement_budget_sec = value
				assert_refused(function() budget(owner) end, BUDGET .. "owner has no valid budget", tostring(value))
			end
			owner.settlement_budget_sec = 0.001
			helpers.assert_eq(budget(owner), 0.001)
		end)
	end)
end)

helpers.describe("authorize_collected_paced refuses any change since the preparation", function()
	--- Tampers with one sealed preparation and expects its refusal.
	--- @param cause string Expected cause.
	--- @param tamper function Receives owner, tx, collector, world.
	local function refuse_after(cause, tamper)
		with_world(nil, function(world)
			local owner, tx, collector = sealed(world)
			tamper(owner, tx, collector, world)
			assert_refused(function() world.api.authorize_collected_paced(owner) end, AUTHORIZE .. cause, cause)
			helpers.assert_eq(world.api.stats().pending, 0, "a refusal queues nothing")
		end)
	end

	helpers.it("refuses a foreign or already used owner", function()
		with_world(nil, function(world)
			local authorize = world.api.authorize_collected_paced
			assert_refused(function() authorize(nil) end, AUTHORIZE .. "invalid owner", "no owner")
			assert_refused(function() authorize("owner") end, AUTHORIZE .. "invalid owner", "text")
			assert_refused(function() authorize({ status = "prepared" }) end, AUTHORIZE .. "invalid owner", "a table")
			local owner = sealed(world)
			helpers.assert_eq(authorize(owner), true)
			assert_refused(function() authorize(owner) end, AUTHORIZE .. "owner is not prepared", "twice")
			helpers.assert_eq(world.api.commit_collected_paced(owner), true)
			helpers.assert_eq(owner.status, "queued")
			helpers.assert_eq(owner.remaining, nil, "the kept events now belong to the collector alone")
		end)
	end)

	helpers.it("refuses an inactive transaction or a lost owner", function()
		local inactive = "transaction is not sealed and active"
		refuse_after("owner is not prepared", function(owner) owner.committed = true end)
		refuse_after(inactive, function(_, tx) tx.sealed = false end)
		refuse_after(inactive, function(_, tx) tx.cancelled = true end)
		refuse_after(inactive, function(_, tx) tx.completed = true end)
		refuse_after("retain token is inactive", function(owner) owner.token = nil end)
		refuse_after("retain token is inactive", function(owner) owner.token.active = false end)
		refuse_after("periodic owner is not live", function(_, _, _, world) world.scheduler.cancelAll() end)
	end)

	helpers.it("refuses a callback that no longer owns the batch", function()
		local changed = "callback ownership changed"
		refuse_after(changed, function(_, _, _, world) world.api.enter_callback() end)
		refuse_after(changed, function(_, tx) tx.batches[1].collector = {} end)
		refuse_after(changed, function(_, tx) tx.batches[1].status = "queued" end)
		refuse_after(changed, function(_, tx) tx.batches[1].mode = "deferred" end)
	end)

	helpers.it("refuses added, missing or reordered events", function()
		local function swap(events) events[1], events[2] = events[2], events[1] end
		refuse_after("prepared output changed", function(_, tx) table.remove(tx.batches[1].events) end)
		refuse_after("prepared output changed", function(_, _, collector) table.remove(collector.events) end)
		refuse_after("batch order changed", function(_, tx) swap(tx.batches[1].events) end)
		refuse_after("collector order changed", function(_, _, collector) swap(collector.events) end)
	end)
end)

helpers.describe("a paced commit takes its own events and leaves the others", function()
	helpers.it("returns a sibling transaction's events in order", function()
		with_world(nil, function(world)
			local api = world.api
			api.enter_callback()
			local before = api.begin("unit.before", "replacement")
			api.emit_key_stroke({}, "a", 0, before)
			local tx = world:collect({})
			local after = api.begin("unit.after", "replacement")
			api.emit_key_stroke({}, "b", 0, after)
			local owner = api.prepare_collected_paced(tx, 1, 20000, { id = "terminal" })
			for _, transaction in ipairs({ before, tx, after }) do api.seal(transaction) end
			api.authorize_collected_paced(owner)
			api.commit_collected_paced(owner)
			local consume, events = api.leave_callback()
			helpers.assert_eq(consume, true)
			local keys = {}
			for index, event in ipairs(events) do keys[index] = event.key end
			helpers.assert_eq(table.concat(keys, ","), "a,a,b,b")
			helpers.assert_eq(api.stats().pending, 1)
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up")
			world:assert_quiet("three siblings")
		end)
	end)

	helpers.it("posts nothing while the prepared output is not committed", function()
		with_world(nil, function(world)
			local owner, tx = sealed(world)
			helpers.assert_eq(world:turns(0.02, 3), "0,0,0")
			helpers.assert_eq(owner.committed, false)
			world.api.cancel(tx)
			world:settle()
			helpers.assert_eq(world:posted(), "")
			world:assert_quiet("a withdrawn preparation")
		end)
	end)
end)
