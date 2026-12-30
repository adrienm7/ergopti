--- tests/unit/platform/input/synthetic_input/publication/test_physical_fence.lua

--- ==============================================================================
--- MODULE: Physical Input Fence
--- DESCRIPTION:
--- A physical event behind output that cannot be returned at once is replayed from
--- a tagged copy; when that copy cannot be owned the original passes untouched.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world

--- Claims a fence and tells whether the original must be consumed.
--- @param world table World.
--- @param event table Physical event.
--- @return boolean consumed
local function consumed(world, event)
	local fence = world.api.claim_physical_fence(event)
	return fence ~= nil and fence.consume_original == true
end

helpers.describe("a fenced key is replayed once from its own tagged copy", function()
	helpers.it("tags the replay as a physical event of the fence transaction", function()
		with_world(nil, function(world)
			world:paced()
			helpers.assert_eq(consumed(world, world:key("k", true, 40)), true)
			helpers.assert_eq(world.integrity.summary(), "replay_queued=1")
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up k:down")
			helpers.assert_eq(world.integrity.summary(), "replay_posted=1, replay_queued=1")
			local replay = world.posted_events[5]
			local tag = replay:getProperty(Native.USER_DATA)
			local metadata = world.api.lookup_tag(tag)
			local shape = {}
			for _, field in ipairs({ "owner", "effect", "batch", "ordinal", "phase", "control", "loopback",
				"physical_replay", "selftest", "generation" }) do shape[#shape + 1] = tostring(metadata[field]) end
			helpers.assert_eq(table.concat(shape, " "),
				"physical_input_fence replacement 1 1 physical false false true false " .. world.api.stats().generation)
			local evicted = world.api.decode_tag(tag)
			helpers.assert_eq(evicted.physical_replay, true, "the tag alone still names a replay")
			helpers.assert_eq(evicted.loopback, false)
			world:assert_quiet("one replayed key")
		end)
	end)

	helpers.it("posts a refused replay again on its next turn, with one full budget", function()
		with_world(nil, function(world)
			local left = world.api.SERIAL_POST_MAX_ATTEMPTS - 1
			world.refuse = function(event)
				if event.key ~= "k" or left == 0 then return false end
				left = left - 1
				return true
			end
			world:paced()
			consumed(world, world:key("k", true, 40))
			world:settle()
			helpers.assert_eq(world.journal[5], "k:down")
			helpers.assert_eq(world.integrity.drop_count(), 0)
			world:assert_quiet("a retried replay")
		end)
	end)

	helpers.it("reports a replay Quartz refuses for good", function()
		with_world(nil, function(world)
			world.refuse = function(event) return event.key == "k" end
			world:paced()
			consumed(world, world:key("k", true, 40))
			local sibling = world:deferred("s")
			world:settle()
			helpers.assert_eq(world.refusals, world.api.SERIAL_POST_MAX_ATTEMPTS)
			helpers.assert_eq(world.integrity.drop_count(), 1)
			helpers.assert_eq(world:logged("warn", "Physical replay post"), 2, "the refusal, then the lost key")
			helpers.assert_eq(sibling.status, "dispatched")
		end)
	end)

	helpers.it("shows its replay running, then queued until its settlement turn", function()
		with_world(nil, function(world)
			world:reserved()
			consumed(world, world:key("k", true, 40))
			local during = {}
			world.before_post = function(event)
				during[#during + 1] = event.key .. "=" .. world.api.stats().pending_deferred
			end
			helpers.assert_eq(world:turns(world.api.PERIODIC_OWNER_TICK_SEC, 4), "0,0,0,0", "the closed gate holds it")
			helpers.assert_eq(#during, 0)
		end)
	end)
end)

helpers.describe("a key-up waits only behind its own unposted key-down", function()
	helpers.it("follows a key-down still queued, still refused, and passes after it", function()
		with_world(nil, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			world:paced()
			helpers.assert_eq(consumed(world, world:key("k", true, 40)), true)
			helpers.assert_eq(consumed(world, world:key("j", false, 41)), false, "another key's release passes")
			helpers.assert_eq(consumed(world, world:key("k", false, 40)), true, "its press is still queued")
			world:turns(Publication.PACE_SEC, 3)
			local refuse = true
			world.refuse = function() return refuse end
			helpers.assert_eq(world:turns(tick, 1), "0")
			helpers.assert_eq(consumed(world, world:key("k", false, 40)), true, "its press was refused, not posted")
			helpers.assert_eq(consumed(world, world:key("j", false, 41)), false)
			refuse = false
			for _ = 1, 20 do
				if world.journal[5] then break end
				world:tick(tick)
			end
			world:settle()
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up k:down k:up k:up")
		end)
	end)

	helpers.it("passes when the press is posted but its settlement is still owed", function()
		with_world(nil, function(world)
			local tick = world.api.PERIODIC_OWNER_TICK_SEC
			world:paced()
			consumed(world, world:key("k", true, 40))
			world:turns(Publication.PACE_SEC, 3)
			helpers.assert_eq(world:turns(tick, 1), "1")
			helpers.assert_eq(world.api.stats().pending_deferred, 1, "the replay still settles")
			helpers.assert_eq(consumed(world, world:key("k", false, 40)), false)
		end)
	end)

	helpers.it("fences an event whose edge or key cannot be read", function()
		local function raising() error("unreadable") end
		for name, change in pairs({
			["type raises"] = function(event) event.getType = raising end,
			["no known type"] = function(event) event.type = Native.FLAGS_CHANGED end,
			["key code raises"] = function(event) event.getKeyCode = raising end,
			["no key code"] = function(event) event.keycode = nil end,
		}) do
			with_world(nil, function(world)
				world:paced()
				local event = world:key("k", false, 40)
				change(event)
				helpers.assert_eq(consumed(world, event), true, name)
			end)
		end
	end)

	helpers.it("does not pair a release with a press whose code could not be read", function()
		with_world(nil, function(world)
			world:paced()
			local press = world:key("k", true, 40)
			press.getKeyCode = function() error("unreadable") end
			helpers.assert_eq(consumed(world, press), true)
			helpers.assert_eq(consumed(world, world:key("k", false, 40)), false)
		end)
	end)
end)

helpers.describe("a key typed behind an accepted action follows that action", function()
	helpers.it("replays the keys in order after the action's own output", function()
		with_world(nil, function(world)
			local api = world.api
			helpers.assert_eq(api.defer_consumed_input_action("unit action", function()
				local tx = api.begin("unit.action", "action")
				world:deferred("a", { tx = tx })
				api.seal(tx)
			end), true)
			helpers.assert_eq(consumed(world, world:key("k", true, 40)), true)
			helpers.assert_eq(consumed(world, world:key("j", false, 41)), false, "its press is already out")
			helpers.assert_eq(consumed(world, world:key("k", false, 40)), true)
			local stats = api.stats()
			helpers.assert_eq(stats.pending_ordered_input_actions, 1)
			helpers.assert_eq(stats.pending_ordered_physical_replays, 2)
			helpers.assert_eq(stats.pending, 0, "no replay is queued before the action ran")
			local delivered
			world.before_post = function(event)
				if event.key == "k" and event.isDown then delivered = #world.native.pump_deliveries end
			end
			world:settle()
			helpers.assert_eq(world:posted(), "k:down k:up")
			helpers.assert_eq(delivered, 1, "the action's output reached Quartz first")
			world:assert_quiet("an ordered action")
		end)
	end)

	helpers.it("replays after two actions, not between them", function()
		with_world(nil, function(world)
			local api = world.api
			local pending
			api.defer_consumed_input_action("first", function() end)
			api.defer_consumed_input_action("second", function() pending = api.stats().pending end)
			helpers.assert_eq(consumed(world, world:key("k", true, 40)), true)
			world:settle()
			helpers.assert_eq(pending, 0)
			helpers.assert_eq(world:posted(), "k:down")
		end)
	end)
end)

helpers.describe("a key whose replay cannot be owned passes untouched", function()
	--- Claims a fence that must fail behind paced output.
	--- @param cause string Logged cause.
	--- @param arrange function Receives world, event; returns the event to claim.
	--- @param timers integer|nil Replay timers allocated on the way.
	local function pass(cause, arrange, timers)
		with_world(nil, function(world)
			world:paced()
			local before = world.api.stats()
			local allocated = world.native.timer_new_calls
			local event = arrange(world, world:key("k", true, 40))
			helpers.assert_nil(world.api.claim_physical_fence(event), cause)
			helpers.assert_eq(world.native.timer_new_calls - allocated, timers or 1)
			helpers.assert_eq(world:logged("error"), 0, "the tap writes no log line itself")
			local after = world.api.stats()
			for _, name in ipairs({ "pending", "active_transactions", "records", "pending_periodic_cleanup" }) do
				helpers.assert_eq(after[name], before[name], cause .. ": " .. name)
			end
			helpers.assert_eq(world:live(world.api.PERIODIC_OWNER_TICK_SEC), 0, "no replay timer is left")
			world:settle()
			helpers.assert_eq(world:logged("error", cause), 1, "the cause is reported: " .. cause)
			helpers.assert_eq(world:posted(), "delete:down delete:up X:down X:up")
			helpers.assert_eq(world.integrity.summary(), "none", "no replay is recorded")
			helpers.assert_eq(world.integrity.drop_count(), 0, "the user still sees the key")
		end)
	end

	--- Replaces the copy an event makes of itself.
	--- @param field string Method missing from the copy.
	--- @return function arrange
	local function incomplete(field)
		return function(_, event)
			local copy = event.copy
			event.copy = function(self)
				local replay = copy(self)
				replay[field] = nil
				return replay
			end
			return event
		end
	end

	helpers.it("needs an event it can copy, tag and post", function()
		pass("physical event.copy is unavailable", function(_, event)
			event.copy = nil
			return event
		end, 0)
		pass("physical event.copy returned nil", function(_, event)
			event.copy = function() return nil end
			return event
		end)
		pass("copied physical event contract is incomplete", incomplete("setProperty"))
		pass("copied physical event contract is incomplete", incomplete("post"))
	end)

	helpers.it("needs a copy that takes its provenance", function()
		pass("setProperty refused", function(_, event)
			local copy = event.copy
			event.copy = function(self)
				local replay = copy(self)
				replay.setProperty = function() error("setProperty refused") end
				return replay
			end
			return event
		end)
	end)

	helpers.it("needs a transaction it can seal", function()
		pass("physical replay transaction could not be sealed", function(world, event)
			world.api.seal = function() return false end
			return event
		end)
	end)
end)

helpers.describe("real input cancels a loopback that has not been posted", function()
	helpers.it("cancels every waiting loopback and keeps the original event", function()
		with_world(nil, function(world)
			local first = world.api.begin("unit.loopback", "action")
			helpers.assert_eq(world.api.emit_loopback_key_stroke({}, "f16", 0, first), true)
			helpers.assert_eq(world.api.emit_loopback_key_stroke({}, "f16", 0, first), true)
			world.api.seal(first)
			helpers.assert_eq(world.api.emit_loopback_key_stroke({}, "f17"), true)
			helpers.assert_eq(world.api.stats().pending_loopbacks, 3)
			local fence = world.api.claim_physical_fence(world:key("k", true, 40))
			helpers.assert_eq(fence.cancelled_loopbacks, 3)
			helpers.assert_eq(#fence.batches, 0)
			helpers.assert_eq(fence.events, nil)
			helpers.assert_eq(fence.consume_original, nil, "nothing holds the original back")
			helpers.assert_eq(world.api.stats().pending, 0)
			world:settle()
			helpers.assert_eq(world:posted(), "")
			helpers.assert_eq(first.completion_status, "cancelled")
			world:assert_quiet("three cancelled loopbacks")
		end)
	end)

	helpers.it("passes the event through and reports a loopback it could not cancel", function()
		with_world(nil, function(world)
			world.api.emit_loopback_key_stroke({}, "f16")
			local cancel = world.api.cancel
			world.api.cancel = function() return false end
			helpers.assert_nil(world.api.claim_physical_fence(world:key("k", true, 40)))
			world.api.cancel = cancel
			world:settle()
			helpers.assert_eq(world:logged("error", "physical fence left a loopback pending"), 1)
		end)
	end)

	helpers.it("ignores input when nothing is pending", function()
		with_world(nil, function(world)
			helpers.assert_nil(world.api.claim_physical_fence(world:key("k", true, 40)))
			helpers.assert_eq(world.native.timer_new_calls, 0)
		end)
	end)
end)
