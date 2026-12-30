--- tests/unit/platform/input/synthetic_input/publication/test_guarded_pair_faults.lua

--- ==============================================================================
--- MODULE: Guarded Key Pair Faults
--- DESCRIPTION:
--- The guarded pair posts Down at most once, owes one Up for every attempted Down,
--- and ends exactly once whatever its authority, its timer or Quartz does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local assert_refused = Publication.assert_refused

--- Makes one absent field raise when production first writes it.
--- @param target table Table to instrument.
--- @param field string Field name.
local function raise_on_write(target, field)
	setmetatable(target, { __newindex = function(self, key, value)
		if key == field then error("fault at " .. field) end
		rawset(self, key, value)
	end })
end

helpers.describe("a guarded pair settles one turn after its key-up", function()
	helpers.it("posts both edges on one turn and completes on the next", function()
		with_world(nil, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			local handoffs = world.api.stats().action_handoffs
			local tx, batch = world:guarded()
			local owner = batch.paced_owner
			helpers.assert_eq(owner.status, "queued")
			helpers.assert_eq(world.api.stats().pending_deferred, 1)
			local ordinals = {}
			world.before_post = function() ordinals[#ordinals + 1] = owner.ordinal end
			helpers.assert_eq(world:turns(tick, 1), "2")
			helpers.assert_eq(table.concat(ordinals, ","), "2,2", "a possible Down is behind before it is posted")
			helpers.assert_eq(owner.ordinal, 3)
			helpers.assert_eq(owner.release_due, false, "no release is owed after the key-up")
			helpers.assert_eq(batch.status, "queued", "the end waits for the next turn")
			helpers.assert_eq(batch.native_down_attempted, true)
			helpers.assert_eq(world:turns(tick, 2), "0,-")
			helpers.assert_eq(batch.status, "dispatched")
			helpers.assert_eq(world:posted(), "v:down v:up")
			helpers.assert_eq(world.api.stats().action_handoffs, handoffs + 1)
			helpers.assert_eq(world.targets[1], "global", "the clipboard pair is not process-targeted")
			world:settle()
			helpers.assert_eq(tx.completion_status, "complete")
			helpers.assert_eq(world.api.stats().records, 2)
			world:assert_quiet("a healthy pair")
		end)
	end)

	helpers.it("needs a publication authority and an active transaction", function()
		with_world(nil, function(world)
			local plain = world.api.begin("unit.plain", "action")
			assert_refused(function() world.api.emit_guarded_key_stroke({}, "v", plain) end,
				"guarded key pair requires publication authority", "no authority")
			assert_refused(function() world.api.emit_guarded_key_stroke({}, "v", {}) end,
				"platform.input.synthetic_input: invalid transaction", "a foreign transaction")
		end)
	end)
end)

helpers.describe("a guarded pair posts nothing without its authority", function()
	--- Queues a pair, scripts its authority, and settles it.
	--- @param arrange function Receives world, authority, tx, batch.
	--- @param check function Receives world, tx, batch.
	local function settle_with(arrange, check)
		with_world(nil, function(world)
			local authority = Publication.authority()
			local tx, batch = world:guarded(authority)
			arrange(world, authority, tx, batch)
			world:settle()
			helpers.assert_eq(world:posted(), "")
			helpers.assert_eq(batch.native_down_attempted, nil, "no Down was attempted")
			helpers.assert_eq(world.api.stats().records, 0, "the unposted provenance is discarded")
			check(tx, batch)
			world:assert_quiet("a refused pair")
		end)
	end

	helpers.it("asks the full authority, not the cached one", function()
		settle_with(function(_, authority) authority.full = false end, function(tx, batch)
			helpers.assert_eq(tx.completion_status, "failed")
			helpers.assert_contains(tx.failure, "publication is no longer current")
			helpers.assert_eq(#batch.events, 0, "the pair is gone")
		end)
	end)

	helpers.it("honours a cancellation accepted while queued", function()
		settle_with(function(world, _, tx) helpers.assert_eq(world.api.cancel(tx), false) end, function(tx)
			helpers.assert_eq(tx.completion_status, "cancelled")
		end)
	end)

	helpers.it("honours a cancellation made by the authority probe itself", function()
		settle_with(function(world, authority, tx)
			authority.on_full = function() world.api.cancel(tx) end
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 1), "0")
			helpers.assert_eq(tx.completed, false, "the end belongs to the next turn")
		end, function(tx) helpers.assert_eq(tx.completion_status, "cancelled") end)
	end)

	helpers.it("ends the pair when the probe tears the scheduler down", function()
		settle_with(function(world, authority)
			authority.on_full = function() world.scheduler.cancelAll() end
			authority.full = false
			world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 1)
		end, function(tx) helpers.assert_eq(tx.completion_status, "failed") end)
	end)

	helpers.it("does not end a queued pair because its timer alone was retired", function()
		with_world(nil, function(world)
			local _, batch = world:guarded()
			world.scheduler.cancelAll()
			helpers.assert_eq(batch.status, "queued", "no edge was posted and none was refused")
		end)
	end)
end)

--- Runs one pair under a fault and settles it.
--- @param arrange function Receives world, tx, batch.
--- @param check function Receives world, tx.
local function run(arrange, check)
	with_world(nil, function(world)
		local tx, batch = world:guarded()
		arrange(world, tx, batch)
		world:settle()
		helpers.assert_eq(tx.completion_status, "failed")
		check(world, tx)
		helpers.assert_eq(world.api.stats().active_transactions, 0)
	end)
end

helpers.describe("a guarded pair owes one key-up per attempted Down", function()
	helpers.it("reports a refused Down once and still releases it", function()
		run(function(world) world.refuse = function(event) return event.isDown end end, function(world, tx)
			helpers.assert_eq(world:posted(), "v:up")
			helpers.assert_eq(world.refusals, 1, "Down is never retried")
			helpers.assert_contains(tx.failure, "native refusal")
			helpers.assert_eq(world:logged("error", "native refusal"), 1)
		end)
	end)

	helpers.it("retries a refused key-up and reports the debt once", function()
		local left = 7
		run(function(world)
			world.refuse = function(event)
				if event.isDown or left == 0 then return false end
				left = left - 1
				return true
			end
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 2), "1,0")
			world:tick(0)
			helpers.assert_eq(world:logged("error", "native refusal"), 1, "the pending debt is reported")
		end, function(world, tx)
			helpers.assert_eq(world:posted(), "v:down v:up")
			helpers.assert_contains(tx.failure, "native refusal")
			helpers.assert_eq(world:logged("error", "native refusal"), 2, "one line for the debt, one for the end")
		end)
	end)

	helpers.it("keeps the first cause when several steps fail", function()
		run(function(world, tx)
			raise_on_write(tx, "action_epoch_published")
			world.refuse = function(event) return event.isDown end
		end, function(world, tx)
			helpers.assert_contains(tx.failure, "native refusal", "Down failed before the epoch")
			helpers.assert_eq(world:posted(), "v:up")
		end)
		local refused = false
		run(function(world, tx)
			raise_on_write(tx, "action_epoch_published")
			world.refuse = function(event)
				if event.isDown or refused then return false end
				refused = true
				return true
			end
		end, function(world, tx)
			helpers.assert_contains(tx.failure, "fault at action_epoch_published", "the epoch failed before the key-up")
			helpers.assert_eq(world:posted(), "v:down v:up")
		end)
	end)

	helpers.it("ends the pair when a fault precedes Down", function()
		run(function(world, _, batch)
			raise_on_write(batch.paced_owner, "release_due")
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 2), "0,-")
			helpers.assert_eq(batch.status, "failed", "the fault ends the pair on its own turn")
		end, function(world, tx)
			helpers.assert_eq(world:posted(), "")
			helpers.assert_contains(tx.failure, "fault at release_due")
			helpers.assert_eq(world.api.stats().records, 0)
		end)
	end)

	helpers.it("still releases when a fault follows the Down decision", function()
		run(function(_, _, batch) raise_on_write(batch, "native_down_attempted") end, function(world, tx)
			helpers.assert_eq(world:posted(), "v:up")
			helpers.assert_contains(tx.failure, "fault at native_down_attempted")
		end)
	end)
end)

helpers.describe("a guarded pair owes one key-up per attempted Down, part 2", function()
	helpers.it("posts nothing more once its end is decided", function()
		with_world({ timer_stop_failures = 1 }, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			local tx, batch = world:guarded()
			helpers.assert_eq(world:turns(tick, 2), "2,0")
			helpers.assert_eq(batch.status, "queued", "the refused stop holds the end back")
			batch.paced_owner.pump()
			helpers.assert_eq(batch.status, "queued", "a stray turn does not end it either")
			world:settle()
			helpers.assert_eq(world:posted(), "v:down v:up")
			helpers.assert_eq(tx.completion_status, "complete")
		end)
	end)
end)

helpers.describe("a guarded pair refused at admission leaves nothing behind", function()
	--- Runs a change while the native timer of the pair starts.
	--- @param world table World.
	--- @param change function Receives owner, batch, tx.
	local function change_at_start(world, change)
		local tx = world.api.begin("unit.guarded", "action", Publication.authority().guard)
		local every = world.scheduler.every
		world.scheduler.every = function(...)
			local handle, committed = every(...)
			local batch = tx.batches[1]
			local owner = batch.paced_owner
			helpers.assert_eq(owner.committed, false, "nothing is committed before the timer is owned")
			helpers.assert_eq(owner.status, "prepared")
			change(owner, batch, tx)
			return handle, committed
		end
		assert_refused(function() world.api.emit_guarded_key_stroke({}, "v", tx) end,
			"guarded key pair admission changed", "a changed admission")
		world.scheduler.every = every
	end

	for name, change in pairs({
		["cancelled transaction"] = function(_, _, tx) tx.cancelled = true end,
		["completed transaction"] = function(_, _, tx) tx.completed = true end,
		["failed transaction"] = function(_, _, tx) tx.failed = true end,
		["queued batch"] = function(_, batch) batch.status = "queued" end,
		["superseded owner"] = function(owner) owner.generation = 1 end,
		["retired owner"] = function(owner) owner.cleanup_requested = true end,
	}) do
		helpers.it("refuses a " .. name .. " and queues nothing", function()
			with_world(nil, function(world)
				change_at_start(world, change)
				helpers.assert_eq(world.api.stats().pending, 0)
				helpers.assert_eq(world.api.stats().records, 0)
				helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 1), "-", "no timer is left to post it")
			end)
		end)
	end

	helpers.it("refuses an owner whose timer already ended", function()
		with_world(nil, function(world)
			local every = world.scheduler.every
			world.scheduler.every = function(...)
				local handle = every(...)
				world.scheduler.cancel(handle)
				return handle, true
			end
			local tx = world.api.begin("unit.guarded", "action", Publication.authority().guard)
			assert_refused(function() world.api.emit_guarded_key_stroke({}, "v", tx) end,
				"guarded key pair admission changed", "a retired timer")
			helpers.assert_eq(world.api.stats().pending, 0)
		end)
	end)

	helpers.it("closes the batch so that its transaction can still end", function()
		with_world(nil, function(world)
			local tx = world.api.begin("unit.guarded", "action", Publication.authority().guard)
			world.native.fail_next_timer_new = true
			assert_refused(function() world.api.emit_guarded_key_stroke({}, "v", tx) end,
				"guarded key pair periodic owner refused", "no periodic owner")
			helpers.assert_eq(tx.batches[1].status, "cancelled")
			world.api.seal(tx)
			helpers.assert_eq(tx.completion_status, "complete")
			helpers.assert_eq(world.api.stats().records, 0)
			world.native.options.new_key_event_throw_at = 3
			local other = world.api.begin("unit.guarded", "action", Publication.authority().guard)
			local ok, failure = pcall(world.api.emit_guarded_key_stroke, {}, "v", other)
			helpers.assert_eq(ok, false, "a constructor that raises refuses the pair")
			helpers.assert_contains(failure, "newKeyEvent exploded")
			world.api.seal(other)
			helpers.assert_eq(other.completed, true)
		end)
	end)
end)
