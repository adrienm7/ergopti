--- tests/unit/platform/input/synthetic_input/publication/test_paced_turns.lua

--- ==============================================================================
--- MODULE: Paced Publication Turns
--- DESCRIPTION:
--- What each render turn of committed paced output posts, what a refused native
--- post retains, and what is dropped once the target or the authority is gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")
local Errors = require("diagnostics._generated.adapter_errors")
local Native = require("tests.support.core.synthetic_input_fixture")

local PACE = Publication.PACE_SEC
local with_world = Publication.with_world

--- Refuses the first posts of one key phase.
--- @param world table World.
--- @param down boolean Refused phase.
--- @param count integer Refusals before Quartz accepts again.
--- @param text string|nil Restricts the refusal to one key text.
local function refuse_phase(world, down, count, text)
	world.refuse = function(event)
		if event.isDown ~= down or count == 0 then return false end
		if text and (event.unicode or event.key) ~= text then return false end
		count = count - 1
		return true
	end
end

helpers.describe("paced output posts one bounded render turn at a time", function()
	local cases = {
		{ name = "a terminal paces its erases, then sends the text at once",
			spec = { deletes = 2, text = "XY" }, turns = "2,2,4,0,-" },
		{ name = "an application losing fast keys paces every pair after the settle",
			spec = { deletes = 1, text = "XY", delay_us = 10000, settle_us = 35000 }, turns = "2,0,0,0,2,2,0,-", sec = 0.01 },
		{ name = "a settle of one interval adds no turn",
			spec = { deletes = 1, text = "X", settle_us = 20000 }, turns = "2,2,0,-" },
		{ name = "text without erases starts at once",
			spec = { deletes = 0, text = "XY", settle_us = 90000 }, turns = "2,2,0,-" },
		{ name = "erases alone need no suffix turn",
			spec = { deletes = 2, text = "" }, turns = "2,2,0,-" },
	}
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_world(nil, function(world)
				local completion
				local owner, tx = world:paced(case.spec)
				world.api.on_complete(tx, function(_, status) completion = status end)
				helpers.assert_eq(world:turns(case.sec or PACE, #case.turns // 2 + 1), case.turns)
				helpers.assert_eq(completion, "complete", "the completion runs in the settlement turn")
				helpers.assert_eq(owner.token, nil, "a finished owner holds no retain")
				helpers.assert_eq(world.api.stats().records, #world.journal, "every posted edge keeps its provenance")
				world:assert_quiet(case.name)
			end)
		end)
	end

	helpers.it("publishes the action epoch before its first post, once, and never while waiting", function()
		with_world(nil, function(world)
			world:paced({ effect = "action", deletes = 2 })
			local before = world.api.stats().action_handoffs
			local seen = {}
			world.before_post = function() seen[#seen + 1] = world.api.stats().action_handoffs - before end
			helpers.assert_eq(world.api.stats().action_handoffs, before, "a commit alone hands nothing off")
			world:settle()
			helpers.assert_eq(table.concat(seen, ","), "1,1,1,1,1,1")
		end)
	end)

	helpers.it("reports itself running in a post and queued between turns", function()
		with_world(nil, function(world)
			local owner = world:paced()
			local during = {}
			world.before_post = function() during[#during + 1] = owner.status end
			helpers.assert_eq(owner.status, "queued")
			world:turns(PACE, 2)
			helpers.assert_eq(table.concat(during, ","), "running,running,running,running")
			helpers.assert_eq(owner.status, "queued", "the settlement turn is still owed")
			helpers.assert_eq(owner.irreversible, true, "posted output can no longer be withdrawn")
			world:settle()
			helpers.assert_eq(owner.status, "dispatched")
		end)
	end)
end)

helpers.describe("a refused paced post keeps its exact ordinal", function()
	helpers.it("posts only the owed key-up on the turn after an erase was refused", function()
		for _, case in ipairs({ { deletes = 2, turns = "1,1,2,2,0,-" }, { deletes = 1, turns = "1,1,2,0,-" } }) do
			with_world(nil, function(world)
				refuse_phase(world, false, 1)
				local owner = world:paced({ deletes = case.deletes })
				helpers.assert_eq(world:turns(PACE, 1), "1")
				helpers.assert_eq(owner.status, "queued", "a retained post waits in the queue")
				helpers.assert_eq("1," .. world:turns(PACE, #case.turns // 2), case.turns)
				helpers.assert_eq(world:logged("warn"), 1, "the first refusal is reported")
				world:assert_quiet("a recovered refusal")
			end)
		end
	end)

	helpers.it("gives every ordinal a full retry budget of its own", function()
		with_world(nil, function(world)
			local budget = world.api.SERIAL_POST_MAX_ATTEMPTS - 1
			local left = { ["delete:true"] = budget, ["delete:false"] = budget }
			world.refuse = function(event)
				local key = tostring(event.key) .. ":" .. tostring(event.isDown)
				if (left[key] or 0) == 0 then return false end
				left[key] = left[key] - 1
				return true
			end
			local _, tx = world:paced()
			world:settle()
			helpers.assert_eq(tx.completion_status, "complete")
			helpers.assert_eq(world.refusals, 2 * budget)
			helpers.assert_eq(world:logged("warn"), 2, "one warning per refused ordinal, not per attempt")
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up")
		end)
	end)

	helpers.it("knows a posted key-down again when only its key-up failed after a text that was taken back", function()
		with_world(nil, function(world)
			local api = world.api
			api.enter_callback()
			local tx = api.begin("unit.publication", "replacement")
			local _, batch = api.emit_key_stroke({}, "delete", 0, tx)
			helpers.assert_eq((api.keyStrokes(batch, "a\xff")), false, "a text that is no UTF-8")
			api.emit_key_stroke({}, "X", 0, tx)
			local owner = api.prepare_collected_paced(tx, 1, Publication.PACE_US, { id = "terminal" })
			api.seal(tx)
			api.authorize_collected_paced(owner)
			api.commit_collected_paced(owner)
			api.leave_callback(true)
			refuse_phase(world, false, math.huge, "X")
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down")
			for index, event in ipairs(world.posted_events) do
				local mark = api.lookup_tag(event:getProperty(Native.USER_DATA))
				helpers.assert_eq({ mark.owner, mark.enriched }, { "unit.publication", true }, "posted key " .. index)
			end
			helpers.assert_eq(api.stats().records, 3, "the key-up that was never posted is forgotten")
		end)
	end)

	helpers.it("fails after the whole budget and drops only the unposted suffix", function()
		with_world(nil, function(world)
			refuse_phase(world, true, math.huge, "X")
			local _, tx = world:paced()
			local sibling = world:deferred("s")
			world:settle()
			helpers.assert_eq(world.refusals, world.api.SERIAL_POST_MAX_ATTEMPTS)
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(tx.completion_status, "failed")
			helpers.assert_contains(tx.failure, "native refusal", "the failure keeps the native cause")
			helpers.assert_contains(tx.failure, "Paced terminal post", "the failure names the refused post")
			helpers.assert_eq(sibling.status, "dispatched", "the queue moves on")
			helpers.assert_eq(world.api.stats().records, 4, "two posted erases and the sibling pair")
			world:assert_quiet("an exhausted budget", 1)
		end)
	end)
end)

--- Runs paced output whose authority changes at one scripted moment.
--- @param arrange function Receives world, authority.
--- @param check function Receives world, tx, owner.
local function revoke(arrange, check)
	with_world(nil, function(world)
		local authority = Publication.authority()
		local owner, tx = world:paced({ authority = authority, deletes = 2, effect = "action" })
		arrange(world, authority, tx)
		world:settle()
		check(world, tx, owner)
		world:assert_quiet("revoked paced output")
		helpers.assert_eq(world.api.stats().records, #world.journal, "unposted provenance is discarded")
	end)
end

helpers.describe("paced output follows its publication authority", function()
	for _, case in ipairs({
		{ name = "a full check that says no", set = function(a) a.full = false end },
		{ name = "a full check that raises", set = function(a) a.on_full = function() error("gone") end end },
		{ name = "a full check that is not exactly true", set = function(a) a.full = "yes" end },
		{ name = "a cached check that says no", set = function(a) a.cached = false end },
	}) do
		helpers.it("posts nothing after " .. case.name, function()
			revoke(function(world, authority)
				case.set(authority)
				world.epoch = world.api.current_action_epoch()
			end, function(world, tx)
				helpers.assert_eq(world:posted(), "")
				helpers.assert_eq(tx.completion_status, "failed")
				helpers.assert_eq(tx.failure, Errors.PROGRAMMABLE_PUBLICATION_STALE)
			end)
		end)
	end

	helpers.it("releases a posted key before dropping the rest, on the same turn", function()
		revoke(function(world, authority)
			world.before_post = function() authority.cached = false end
			helpers.assert_eq(world:turns(PACE, 1), "2")
		end, function(world, tx)
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(world.targets[2].id, "terminal", "the release goes to the same target")
			helpers.assert_eq(tx.completion_status, "failed")
		end)
	end)

	helpers.it("releases the last key of the batch too", function()
		revoke(function(world, authority)
			world.before_post = function(event) if event.unicode then authority.cached = false end end
		end, function(world)
			helpers.assert_eq(world:posted(), "delete:down delete:up delete:down delete:up X:down X:up")
		end)
	end)

	helpers.it("owes no release between two complete pairs", function()
		revoke(function(world, authority)
			world:turns(PACE, 1)
			authority.full = false
		end, function(world)
			helpers.assert_eq(world:posted(), "delete:down delete:up")
		end)
	end)

	helpers.it("turns a cancellation into an exact release and a cancelled end", function()
		revoke(function(world, _, tx)
			world.before_post = function()
				world.before_post = nil
				helpers.assert_eq(world.api.cancel(tx), false, "a committed pair is not withdrawn")
			end
		end, function(world, tx)
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(tx.completion_status, "cancelled")
		end)
	end)

	helpers.it("posts nothing for a cancellation accepted before the first turn", function()
		revoke(function(world, _, tx) world.api.cancel(tx) end, function(world, tx)
			helpers.assert_eq(world:posted(), "")
			helpers.assert_eq(tx.completion_status, "cancelled")
		end)
	end)
end)

helpers.describe("the release owed after a revocation has its own budget", function()
	--- Revokes paced output whose first key-up Quartz refuses.
	--- @param refusals integer Key-up refusals.
	--- @param check function Receives world, tx.
	local function owe_release(refusals, check)
		with_world(nil, function(world)
			local authority = Publication.authority()
			local _, tx = world:paced({ authority = authority })
			refuse_phase(world, false, refusals)
			helpers.assert_eq(world:turns(PACE, 1), "1")
			authority.full = false
			world:settle()
			check(world, tx)
		end)
	end

	helpers.it("retries the release until Quartz accepts it", function()
		owe_release(2, function(world, tx)
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(world.refusals, 2)
			helpers.assert_eq(tx.failure, Errors.PROGRAMMABLE_PUBLICATION_STALE)
			helpers.assert_eq(world.api.stats().records, 2)
			world:assert_quiet("a released key")
		end)
	end)

	helpers.it("gives up after the budget with the native cause", function()
		owe_release(math.huge, function(world, tx)
			helpers.assert_eq(world.refusals, world.api.SERIAL_POST_MAX_ATTEMPTS)
			helpers.assert_eq(tx.completion_status, "failed")
			helpers.assert_contains(tx.failure, "key-up")
			helpers.assert_contains(tx.failure, "native refusal")
			world:assert_quiet("an exhausted release", 1)
		end)
	end)
end)

helpers.describe("paced output never reaches another process", function()
	--- Builds an application double.
	--- @param pid number|nil Process id.
	--- @param running boolean|nil Answer of isRunning; no method when nil.
	--- @return table app
	local function application(pid, running)
		local app = { id = "terminal" }
		if pid then app.pid = function() return pid end end
		if running ~= nil then app.isRunning = function() return running end end
		return app
	end

	local cases = {
		{ name = "a live process receives it", app = application(42), live = 42, done = true },
		{ name = "a dead process", app = application(42), live = 41, cause = "42" },
		{ name = "an application that stopped running", app = application(nil, false), cause = "unknown" },
		{ name = "a running application without a pid", app = application(nil, true), done = true },
	}
	for _, case in ipairs(cases) do
		helpers.it("checks the target on every turn: " .. case.name, function()
			with_world(nil, function(world)
				world.native.live_applications = { [case.live or 0] = application(case.live) }
				local _, tx = world:paced({ app = case.app })
				world:settle()
				helpers.assert_eq(world:posted(), case.done and "delete:down delete:up X:down X:up" or "")
				helpers.assert_eq(tx.completion_status, case.done and "complete" or "failed")
				if case.cause then helpers.assert_contains(tx.failure, case.cause, "names the lost process") end
				helpers.assert_eq(world.api.stats().records, #world.journal)
				world:assert_quiet(case.name, case.done and 0 or 1)
			end)
		end)
	end

	helpers.it("drops the rest when the process ends between two turns", function()
		with_world(nil, function(world)
			world.native.live_applications = { [42] = application(42) }
			local _, tx = world:paced({ app = application(42) })
			helpers.assert_eq(world:turns(PACE, 1), "2")
			world.native.live_applications = {}
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up")
			helpers.assert_eq(world.api.stats().records, 2)
			helpers.assert_eq(tx.completion_status, "failed")
		end)
	end)
end)
