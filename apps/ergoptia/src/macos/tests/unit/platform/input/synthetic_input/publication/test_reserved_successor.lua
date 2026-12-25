--- tests/unit/platform/input/synthetic_input/publication/test_reserved_successor.lua

--- ==============================================================================
--- MODULE: Reserved Successor
--- DESCRIPTION:
--- A pre-built terminator holds its queue position, posts only once its gate is
--- open and its target alive, and can be withdrawn until its first native post.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local assert_refused = Publication.assert_refused
local AUTHORIZE = "adapters.synthetic_input.authorize_reserved_successor: "

--- Tells whether an owner may still be opened, posted or withdrawn.
--- @param world table World.
--- @param foreign any Candidate owner.
local function assert_foreign(world, foreign)
	helpers.assert_eq(world.api.activate_reserved_successor(foreign), false)
	helpers.assert_eq(world.api.cancel_reserved_successor(foreign), false)
	assert_refused(function() world.api.on_reserved_complete(foreign, function() end) end,
		"adapters.synthetic_input.on_reserved_complete: invalid owner", "a foreign owner")
	assert_refused(function() world.api.authorize_reserved_successor(foreign) end,
		AUTHORIZE .. "invalid owner", "a foreign owner")
end

helpers.describe("a reserved successor posts once its gate opens", function()
	helpers.it("posts to its live target, settles one turn later and completes", function()
		with_world(nil, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			local app = { pid = function() return 42 end }
			world.native.live_applications = { [42] = app }
			local owner = world:reserved(app)
			local status
			world.api.on_reserved_complete(owner, function(_, ended) status = ended end)
			local during
			world.before_post = function() during = owner.status end
			helpers.assert_eq(world:turns(tick, 2), "0,0", "the closed gate posts nothing")
			helpers.assert_eq(world.api.activate_reserved_successor(owner), true)
			helpers.assert_eq(#world.journal, 0, "opening the gate posts nothing on the caller's stack")
			helpers.assert_eq(world:turns(tick, 1), "2")
			helpers.assert_eq(during, "running")
			helpers.assert_eq(owner.status, "queued")
			helpers.assert_eq(status, nil, "completion waits for the settlement turn")
			helpers.assert_eq(world:turns(tick, 2), "0,-")
			helpers.assert_eq(status, "complete")
			helpers.assert_eq(world.targets[1], app)
			local metadata = world.api.lookup_tag(owner.batch.tags[1])
			helpers.assert_eq(metadata.owner .. "/" .. metadata.effect, "terminator_replay/replacement")
			helpers.assert_eq(world.api.activate_reserved_successor(owner), false, "a finished gate stays shut")
		end)
	end)

	helpers.it("posts globally, naming no target, without one", function()
		with_world(nil, function(world)
			local owner = world:reserved()
			local arguments = {}
			for _, event in ipairs(owner.events) do
				local post = event.post
				event.post = function(...)
					arguments[#arguments + 1] = select("#", ...)
					return post(...)
				end
			end
			world.api.activate_reserved_successor(owner)
			world:settle()
			helpers.assert_eq(table.concat(world.targets, ","), "global,global")
			helpers.assert_eq(table.concat(arguments, ","), "1,1", "a nil target is not passed to Quartz")
		end)
	end)

	helpers.it("retries the exact refused edge, one full budget each", function()
		with_world(nil, function(world)
			local budget = world.api.SERIAL_POST_MAX_ATTEMPTS - 1
			local left = { [true] = budget, [false] = budget }
			world.refuse = function(event)
				if left[event.isDown] == 0 then return false end
				left[event.isDown] = left[event.isDown] - 1
				return true
			end
			local owner = world:reserved()
			world.api.activate_reserved_successor(owner)
			world:settle()
			helpers.assert_eq(world:posted(), "return:down return:up")
			helpers.assert_eq(owner.batch.status, "dispatched")
		end)
	end)
end)

helpers.describe("a reserved successor posts once its gate opens, part 2", function()
	helpers.it("fails with the native cause after the whole budget", function()
		with_world(nil, function(world)
			world.refuse = function(event) return not event.isDown end
			local owner, predecessor, token = world:reserved()
			world.api.activate_reserved_successor(owner)
			world:settle()
			helpers.assert_eq(world:posted(), "return:down")
			helpers.assert_eq(world.refusals, world.api.SERIAL_POST_MAX_ATTEMPTS)
			helpers.assert_eq(owner.tx.completion_status, "failed")
			helpers.assert_contains(owner.tx.failure, "Reserved terminator post")
			helpers.assert_contains(owner.tx.failure, "native refusal")
			helpers.assert_eq(world.api.stats().records, 1)
			world.api.release(predecessor, token)
			world:assert_quiet("an exhausted terminator", 1)
		end)
	end)

	helpers.it("never reroutes a terminator whose target is gone", function()
		for _, case in ipairs({
			{ app = { pid = function() return 42 end }, cause = "42" },
			{ app = { isRunning = function() return false end }, cause = "unknown" },
		}) do
			with_world(nil, function(world)
				local owner, predecessor, token = world:reserved(case.app)
				world.api.activate_reserved_successor(owner)
				world:settle()
				helpers.assert_eq(world:posted(), "")
				helpers.assert_eq(owner.tx.completion_status, "failed")
				helpers.assert_contains(owner.tx.failure, case.cause)
				helpers.assert_eq(world.api.stats().records, 0)
				world.api.release(predecessor, token)
				world:assert_quiet("a lost target", 1)
			end)
		end
	end)

	helpers.it("stops at a gate closed again between two attempts", function()
		with_world(nil, function(world)
			local refused = false
			world.refuse = function()
				local first = not refused
				refused = true
				return first
			end
			local owner = world:reserved()
			world.api.activate_reserved_successor(owner)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			helpers.assert_eq(world:turns(tick, 1), "0")
			owner.ready = false
			helpers.assert_eq(world:turns(tick, 2), "0,0")
			owner.ready = true
			helpers.assert_eq(world:turns(tick, 1), "2")
		end)
	end)
end)

--- Builds a successor and expects its refusal.
--- @param cause string Logged cause.
--- @param build function Receives the world.
local function refuse_build(cause, build)
	with_world(nil, function(world)
		local predecessor = world.api.begin("unit.predecessor", "replacement")
		local owner = world.api.prepare_reserved_successor(predecessor, function() return build(world) end)
		helpers.assert_nil(owner)
		helpers.assert_eq(world.api.is_collecting_callback(), false, "its private collector is closed")
		world:settle()
		helpers.assert_eq(world:logged("error", cause), 1, "the refusal names its cause: " .. cause)
		helpers.assert_eq(world.api.stats().active_transactions, 1 + (world.foreign or 0), "only the predecessor stays open")
		helpers.assert_eq(world:live(world.api.PERIODIC_OWNER_TICK_SEC), 0, "its timer is stopped")
		helpers.assert_eq(world:posted(), "")
	end)
end

helpers.describe("a reservation is built whole or not at all", function()
	helpers.it("refuses a construction that failed or made anything but one batch", function()
		refuse_build("reserved successor construction refused", function(world)
			world.api.emit_key_stroke({}, "return", 0)
			return false
		end)
		refuse_build("build exploded", function() error("build exploded") end)
		refuse_build("must build exactly one batch", function() end)
		refuse_build("must build exactly one batch", function(world)
			world.foreign = 1
			world.api.emit_key_stroke({}, "a", 0, world.api.begin("unit.other", "replacement"))
		end)
		refuse_build("must build exactly one batch", function(world)
			world.foreign = 1
			world.api.emit_key_stroke({}, "return", 0)
			world.api.emit_key_stroke({}, "a", 0, world.api.begin("unit.other", "replacement"))
		end)
		refuse_build("constructed no events", function(world)
			local _, batch = world.api.emit_key_stroke({}, "return", 0)
			batch.events = {}
		end)
		refuse_build("could not be sealed", function(world)
			world.api.emit_key_stroke({}, "return", 0)
			world.api.seal(world.api.current_transaction())
		end)
	end)

	helpers.it("refuses a builder it cannot call and a builder that leaves a collector open", function()
		with_world(nil, function(world)
			local predecessor = world.api.begin("unit.predecessor", "replacement")
			assert_refused(function() world.api.prepare_reserved_successor(predecessor, "build") end,
				"adapters.synthetic_input.prepare_reserved_successor: build must be a function", "no builder")
			assert_refused(function() world.api.prepare_reserved_successor({}, function() end) end,
				"platform.input.synthetic_input: invalid transaction", "a foreign predecessor")
			assert_refused(function()
				world.api.prepare_reserved_successor(predecessor, function() world.api.enter_callback() end)
			end, "platform.input.synthetic_input: reserved collector ownership changed", "a leaked collector")
		end)
	end)

	helpers.it("builds nothing without a periodic owner", function()
		with_world(nil, function(world)
			local predecessor = world.api.begin("unit.predecessor", "replacement")
			world.native.fail_next_timer_new = true
			local built = false
			helpers.assert_nil(world.api.prepare_reserved_successor(predecessor, function() built = true end))
			helpers.assert_eq(built, false)
		end)
	end)

	helpers.it("refuses to authorize a reservation that changed", function()
		for _, case in ipairs({
			{ "owner is not prepared", function(owner) owner.status = "queued" end },
			{ "owner is not prepared", function(owner) owner.committed = true end },
			{ "predecessor was cancelled", function(owner) owner.predecessor.cancelled = true end },
			{ "transaction is inactive", function(owner) owner.tx.sealed = false end },
			{ "transaction is inactive", function(owner) owner.tx.cancelled = true end },
			{ "transaction is inactive", function(owner) owner.tx.completed = true end },
			{ "ownership changed", function(_, world) world.scheduler.cancelAll() end },
			{ "ownership changed", function(owner) owner.batch.status = "queued" end },
			{ "ownership changed", function(owner) owner.batch.mode = "deferred" end },
			{ "ownership changed", function(owner) owner.events = { owner.events[1] } end },
		}) do
			with_world(nil, function(world)
				local owner = world:prepare_reserved(world.api.begin("unit.predecessor", "replacement"))
				case[2](owner, world)
				assert_refused(function() world.api.authorize_reserved_successor(owner) end,
					AUTHORIZE .. case[1], case[1])
				helpers.assert_eq(world.api.activate_reserved_successor(owner), false, "it holds no position to open")
			end)
		end
	end)
end)

helpers.describe("a reservation is built whole or not at all, part 2", function()
	helpers.it("authorizes once, then holds one queue position", function()
		with_world(nil, function(world)
			local owner = world:prepare_reserved(world.api.begin("unit.predecessor", "replacement"))
			helpers.assert_eq(world.api.activate_reserved_successor(owner), false, "an uncommitted gate stays shut")
			helpers.assert_eq(world.api.authorize_reserved_successor(owner), true)
			assert_refused(function() world.api.authorize_reserved_successor(owner) end,
				AUTHORIZE .. "owner is not prepared", "twice")
			helpers.assert_eq(world.api.stats().pending, 0)
			helpers.assert_eq(world.api.commit_reserved_successor(owner), true)
			helpers.assert_eq(world.api.stats().pending, 1)
			helpers.assert_eq(owner.status, "queued")
			helpers.assert_eq(owner.batch.collector, nil, "no callback returns it")
		end)
	end)
end)

helpers.describe("a reservation can be withdrawn until its first post", function()
	helpers.it("ignores what is not a reservation", function()
		with_world(nil, function(world)
			assert_foreign(world, nil)
			assert_foreign(world, 7)
			assert_foreign(world, { committed = true, ordinal = 1, batch = { status = "queued" } })
		end)
	end)

	helpers.it("withdraws a prepared one once", function()
		with_world(nil, function(world)
			local predecessor = world.api.begin("unit.predecessor", "replacement")
			local owner = world:prepare_reserved(predecessor)
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), true)
			helpers.assert_eq(owner.status, "cancelled")
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), false)
			owner.tx = nil
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), false, "a lost transaction is no success")
			world.api.seal(predecessor)
			world:settle()
			helpers.assert_eq(world.api.stats().records, 0)
			world:assert_quiet("a withdrawn preparation")
		end)
	end)

	helpers.it("withdraws a queued one at once and lets the queue move on", function()
		with_world(nil, function(world)
			local owner, predecessor, token = world:reserved()
			local status
			world.api.on_reserved_complete(owner, function(_, ended) status = ended end)
			local sibling = world:deferred("s")
			helpers.assert_eq(world.api.stats().pending, 2)
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), true)
			helpers.assert_eq(status, "cancelled", "its observer is told before the call returns")
			helpers.assert_eq(owner.status, "cancelled")
			helpers.assert_eq(world.api.stats().pending, 1)
			helpers.assert_eq(world.native.trigger_posts, 0, "the sibling waits for its own turn")
			local late
			world.api.on_complete(owner.tx, function() late = true end)
			helpers.assert_eq(late, nil, "later observers run on a later turn")
			world.api.release(predecessor, token)
			world:settle()
			helpers.assert_eq(late, true)
			helpers.assert_eq(sibling.status, "dispatched")
			helpers.assert_eq(world.api.stats().records, 2, "only the sibling's provenance remains")
			world:assert_quiet("a withdrawn reservation")
		end)
	end)

	helpers.it("withdraws one whose first post Quartz refused", function()
		with_world(nil, function(world)
			local refuse = true
			world.refuse = function() return refuse end
			local owner = world:reserved()
			world.api.activate_reserved_successor(owner)
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 1), "0")
			refuse = false
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), true)
			local sibling = world:deferred("s")
			world:settle()
			helpers.assert_eq(world:posted(), "", "the withdrawn terminator never posts")
			helpers.assert_eq(sibling.status, "dispatched", "the head of the queue is free again")
		end)
	end)

	helpers.it("keeps a terminator whose key-down is out", function()
		with_world(nil, function(world)
			world.refuse = function(event) return not event.isDown end
			local owner = world:reserved()
			world.api.activate_reserved_successor(owner)
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 1), "1")
			helpers.assert_eq(world.api.cancel_reserved_successor(owner), false)
			world.refuse = nil
			world:settle()
			helpers.assert_eq(world:posted(), "return:down return:up")
			helpers.assert_eq(owner.tx.completion_status, "complete")
		end)
	end)
end)
