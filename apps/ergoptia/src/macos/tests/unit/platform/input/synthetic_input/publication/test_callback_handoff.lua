--- tests/unit/platform/input/synthetic_input/publication/test_callback_handoff.lua

--- ==============================================================================
--- MODULE: Callback Handoff
--- DESCRIPTION:
--- What an eventtap callback returns to Quartz, what its failure withdraws, and
--- how a bookkeeping fault is reported without vetoing the user's output.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local assert_refused = Publication.assert_refused
local LEAVE = "adapters.synthetic_input.leave_callback: "

--- Emits one key pair in a transaction of its own.
--- @param world table World.
--- @param key string Key.
--- @param effect string|nil Effect.
--- @param guard table|nil Publication authority.
--- @return table tx
local function emit(world, key, effect, guard)
	local tx = world.api.begin("unit.callback", effect or "replacement", guard)
	world.api.emit_key_stroke({}, key, 0, tx)
	world.api.seal(tx)
	return tx
end

--- Makes the epoch bookkeeping of one transaction raise.
--- @param tx table Transaction.
local function break_epoch(tx)
	setmetatable(tx, { __newindex = function(self, key, value)
		if key == "action_epoch_published" then error("epoch bookkeeping refused") end
		rawset(self, key, value)
	end })
end

--- Joins the keys of returned events.
--- @param events table|nil Events.
--- @return string keys
local function keys(events)
	local names = {}
	for index, event in ipairs(events or {}) do names[index] = event.key end
	return table.concat(names)
end

helpers.describe("leave_callback returns what the callback emitted", function()
	helpers.it("consumes the original exactly when it was answered", function()
		for _, case in ipairs({
			{ emits = false, consume = false }, { emits = true, consume = true },
			{ emits = false, asked = true, consume = true }, { emits = true, asked = false, consume = false },
		}) do
			with_world(nil, function(world)
				world.api.enter_callback()
				local tx = case.emits and emit(world, "a") or nil
				local consume, events = world.api.leave_callback(case.asked)
				helpers.assert_eq(consume, case.consume)
				helpers.assert_eq(keys(events), case.emits and "aa" or "")
				helpers.assert_eq(events == nil, not case.emits, "no empty table reaches Quartz")
				helpers.assert_eq(world.api.is_collecting_callback(), false)
				if tx then
					helpers.assert_eq(tx.batches[1].status, "handed_off")
					helpers.assert_eq(tx.completed, false, "Quartz has not taken the events yet")
				end
				world:settle()
				if tx then helpers.assert_eq(tx.completion_status, "complete") end
				world:assert_quiet("one callback")
			end)
		end
	end)

	helpers.it("puts older output before its own", function()
		with_world(nil, function(world)
			world:deferred("a")
			world:deferred("b")
			world.api.enter_callback()
			emit(world, "c")
			local consume, events = world.api.leave_callback()
			helpers.assert_eq(consume, true)
			helpers.assert_eq(keys(events), "aabbcc")
			world:settle()
			helpers.assert_eq(world.native.trigger_posts, 0, "nothing is left for the pump")
			world:assert_quiet("three pairs")
		end)
	end)

	helpers.it("does not consume an original it only accompanies with older output", function()
		with_world(nil, function(world)
			local batch = world:deferred("a")
			local events = batch.events
			world.api.enter_callback()
			local consume, returned = world.api.leave_callback()
			helpers.assert_eq(consume, false)
			helpers.assert_eq(rawequal(returned, events), true, "one older pair is handed over without a copy")
		end)
	end)

	helpers.it("ends an ambient transaction it opened for the emitter", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local _, batch = world.api.emit_key_stroke({}, "a", 0)
			world.api.leave_callback()
			world:settle()
			helpers.assert_eq(batch.tx.completion_status, "complete")
			world.api.enter_callback()
			world.api.emit_key_stroke({}, "b", 0)
			local seal = world.api.seal
			world.api.seal = function() error("seal refused") end
			local _, events = world.api.leave_callback()
			world.api.seal = seal
			helpers.assert_eq(keys(events), "bb", "a seal fault does not veto the output")
			helpers.assert_eq(world:logged("error"), 0, "the tap writes no log line itself")
			world:settle()
			helpers.assert_eq(world:logged("error", "seal refused"), 1)
			helpers.assert_eq(world:logged("error", "implicit transaction"), 1)
		end)
	end)
end)

helpers.describe("leave_callback returns what the callback emitted, part 2", function()
	helpers.it("drops only the output whose authority is gone", function()
		with_world(nil, function(world)
			local authority = Publication.authority()
			world.api.enter_callback()
			local revoked = emit(world, "a", "action", authority.guard)
			local kept = emit(world, "b")
			local handoffs = world.api.stats().action_handoffs
			authority.cached = false
			local _, events = world.api.leave_callback()
			helpers.assert_eq(keys(events), "bb")
			helpers.assert_eq(revoked.batches[1].status, "failed")
			helpers.assert_eq(world.api.stats().action_handoffs, handoffs)
			helpers.assert_eq(world.api.stats().records, 2)
			world:settle()
			helpers.assert_eq(revoked.completion_status .. "," .. kept.completion_status, "failed,complete")
		end)
	end)
end)

helpers.describe("leave_callback validates its collector before handing off", function()
	helpers.it("refuses a missing collector and a consume flag that is no boolean", function()
		with_world(nil, function(world)
			assert_refused(function() world.api.leave_callback(true) end, LEAVE .. "no active callback collector", "none")
			world.api.enter_callback()
			assert_refused(function() world.api.leave_callback("yes") end, LEAVE .. "consume must be boolean", "text")
			helpers.assert_eq(world.api.is_collecting_callback(), true, "the collector is still there to abort")
		end)
	end)

	helpers.it("refuses a batch already handed off and keeps every sibling", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local first = emit(world, "a")
			local second = emit(world, "b")
			second.batches[1].status = "handed_off"
			local _, failure = pcall(world.api.leave_callback, true)
			helpers.assert_eq(failure, LEAVE .. "collector batch already handed off", "a second handoff")
			helpers.assert_eq(first.batches[1].status, "building")
			helpers.assert_eq(world.api.abort_callback(), true)
			helpers.assert_eq(first.completion_status, "cancelled")
		end)
	end)

	helpers.it("accepts queued output only as paced output of this very callback", function()
		for _, case in ipairs({
			{ change = function() end, accepted = true },
			{ change = function(batch) batch.mode = "deferred" end },
			{ change = function(batch) batch.status = "handed_off" end },
			{ change = function(batch) batch.paced_owner = nil end },
			{ change = function(batch) batch.paced_owner.collector = {} end },
		}) do
			with_world(nil, function(world)
				local owner, tx = world:prepare_paced()
				world.api.seal(tx)
				world.api.authorize_collected_paced(owner)
				world.api.commit_collected_paced(owner)
				case.change(owner.batch)
				local returned, failure = pcall(world.api.leave_callback, true)
				helpers.assert_eq(returned or failure, case.accepted or LEAVE .. "collector batch already handed off",
					"only paced output still bound to its collector is kept")
			end)
		end
	end)

	helpers.it("returns nothing for output that already failed or was cancelled", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local tx = emit(world, "a")
			world.api.cancel(tx)
			local other = world.api.begin("unit.callback", "replacement")
			local _, batch = world.api.emit_key_stroke({}, "b", 0, other)
			world.api.discard_batch(batch)
			batch.status = "failed"
			local consume, events = world.api.leave_callback()
			helpers.assert_eq(consume, false)
			helpers.assert_eq(events, nil)
		end)
	end)
end)

helpers.describe("a bookkeeping fault never vetoes authorized output", function()
	helpers.it("returns the events, fails the transaction and reports the cause", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local tx = emit(world, "a", "action")
			break_epoch(tx)
			local consume, events = world.api.leave_callback()
			helpers.assert_eq(consume, true)
			helpers.assert_eq(keys(events), "aa")
			helpers.assert_eq(tx.completion_status, "failed")
			helpers.assert_contains(tx.failure, "epoch bookkeeping refused")
			helpers.assert_eq(world:logged("error", "epoch bookkeeping refused"), 1)
			world:settle()
			world:assert_quiet("a callback fault", 1)
		end)
	end)

	helpers.it("keeps an earlier cause", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local tx = emit(world, "a", "action")
			tx.failure = "earlier cause"
			break_epoch(tx)
			world.api.leave_callback()
			helpers.assert_eq(tx.failure, "earlier cause")
		end)
	end)

	helpers.it("reports a fault at the physical fence only after the tap returned", function()
		with_world(nil, function(world)
			local batch, tx = world:deferred("a", { effect = "action" })
			break_epoch(tx)
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(keys(fence.events), "aa")
			helpers.assert_eq(batch.status, "failed")
			helpers.assert_eq(world:logged("error"), 0, "the tap writes no log line itself")
			world:settle()
			helpers.assert_eq(world:logged("error", "epoch bookkeeping refused"), 1)
			local _, second = world:deferred("c", { effect = "action" })
			break_epoch(second)
			world.api.claim_physical_fence(world:key("l", true, 41))
			helpers.assert_eq(world:logged("error"), 1, "nor does the next one")
			world:settle()
			world.api.enter_callback()
			local later = emit(world, "b", "action")
			break_epoch(later)
			world.api.leave_callback()
			helpers.assert_eq(world:logged("error"), 3, "outside the fence the report is immediate")
		end)
	end)
end)

--- Commits paced output, then fails its callback.
--- @param authority table|nil Publication authority.
--- @param check function Receives world, tx, consume.
local function abort_committed(authority, check)
	with_world(nil, function(world)
		local owner, tx = world:prepare_paced({ authority = authority })
		world.api.seal(tx)
		world.api.authorize_collected_paced(owner)
		world.api.commit_collected_paced(owner)
		local _, consume = world.api.abort_callback()
		world:settle()
		check(world, tx, consume)
	end)
end

helpers.describe("abort_callback withdraws what a failed callback built", function()
	helpers.it("has nothing to withdraw without a collector", function()
		with_world(nil, function(world)
			local removed, consume = world.api.abort_callback()
			helpers.assert_eq(removed, false)
			helpers.assert_eq(consume, false)
		end)
	end)

	helpers.it("cancels every transaction once and lets the original through", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			local first, second = emit(world, "a"), emit(world, "b")
			world.api.cancel(second)
			local cancel, cancelled = world.api.cancel, {}
			world.api.cancel = function(tx)
				cancelled[#cancelled + 1] = tx
				return cancel(tx)
			end
			local removed, consume = world.api.abort_callback()
			world.api.cancel = cancel
			helpers.assert_eq(removed, true)
			helpers.assert_eq(consume, false)
			helpers.assert_eq(#cancelled, 1, "a cancelled sibling is left alone")
			helpers.assert_eq(rawequal(cancelled[1], first), true)
			helpers.assert_eq(world.api.is_collecting_callback(), false)
			world:settle()
			world:assert_quiet("an aborted callback")
		end)
	end)

	helpers.it("reports a transaction it could not cancel", function()
		with_world(nil, function(world)
			world.api.enter_callback()
			emit(world, "a")
			local cancel = world.api.cancel
			world.api.cancel = function() error("cancel refused") end
			helpers.assert_eq(world.api.abort_callback(), true)
			world.api.cancel = cancel
			world:settle()
			helpers.assert_eq(world:logged("error", "cancel refused"), 1)
			helpers.assert_eq(world:logged("error", "aborted callback"), 1)
		end)
	end)

	helpers.it("keeps the original consumed behind committed paced output", function()
		abort_committed(nil, function(world, tx, consume)
			helpers.assert_eq(consume, true)
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up")
			helpers.assert_eq(tx.completion_status, "complete")
		end)
		abort_committed(Publication.authority(), function(world, tx, consume)
			helpers.assert_eq(consume, true)
			helpers.assert_eq(world:posted(), "", "guarded output is withdrawn before its first post")
			helpers.assert_eq(tx.completion_status, "cancelled")
		end)
	end)

	helpers.it("lets the original through when its paced output already ended", function()
		with_world(nil, function(world)
			local owner, tx = world:prepare_paced()
			world.api.seal(tx)
			world.api.authorize_collected_paced(owner)
			world.api.commit_collected_paced(owner)
			world:turns(Publication.PACE_SEC, 3)
			helpers.assert_eq(owner.batch.status, "dispatched")
			local removed, consume = world.api.abort_callback()
			helpers.assert_eq(removed, true)
			helpers.assert_eq(consume, false)
		end)
	end)
end)
