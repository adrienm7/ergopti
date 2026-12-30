--- tests/unit/platform/input/synthetic_input/publication/test_tag_ledger.lua

--- ==============================================================================
--- MODULE: Provenance Tag Ledger
--- DESCRIPTION:
--- What a Quartz tag proves alone, what its live record adds, how one consumer
--- claims it, and what the bounded-state diagnostics count.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

local with_world = Publication.with_world
local assert_refused = Publication.assert_refused

local NAMESPACE = 0x455047 << 40
local ACTION = 1 << 39
local REENTRANT = 1 << 38

--- Compares a metadata table field by field, both ways.
--- @param actual table Metadata.
--- @param expected table Every expected field.
--- @param message string Scenario.
local function assert_fields(actual, expected, message)
	for name, value in pairs(expected) do
		helpers.assert_eq(actual[name], value, message .. ": " .. name)
	end
	for name in pairs(actual) do
		helpers.assert_true(expected[name] ~= nil, message .. ": unexpected field " .. name)
	end
end

--- Emits one global pair and returns the tags Quartz received.
--- @param world table World.
--- @return number down
--- @return number up
local function loopback_tags(world)
	helpers.assert_eq(world.api.emit_loopback_key_stroke({}, "f16"), true)
	world:settle()
	local count = #world.posted_events
	return world.posted_events[count - 1]:getProperty(Native.USER_DATA),
		world.posted_events[count]:getProperty(Native.USER_DATA)
end

--- Fills the ledger with evictable records.
--- @param world table World.
--- @param pairs_count integer Key pairs to record.
local function fill(world, pairs_count)
	for _ = 1, pairs_count do world:deferred("z") end
	world:settle()
end

helpers.describe("a tag alone proves its owner, its effect and its route", function()
	helpers.it("decodes every flag combination without a record", function()
		with_world(nil, function(world)
			for _, case in ipairs({
				{ flags = 0, effect = "replacement", loopback = false, physical_replay = false },
				{ flags = ACTION, effect = "action", loopback = false, physical_replay = false },
				{ flags = REENTRANT, effect = "replacement", loopback = false, physical_replay = true },
				{ flags = ACTION | REENTRANT, effect = "action", loopback = true, physical_replay = false },
			}) do
				local tag = NAMESPACE | case.flags | 12345
				assert_fields(world.api.decode_tag(tag), {
					owned = true, magic = world.api.MAGIC, tag = tag, effect = case.effect, loopback = case.loopback,
					physical_replay = case.physical_replay, selftest = false, sequence = 12345,
					enriched = false, stale = true, control = false,
				}, case.effect)
			end
			helpers.assert_eq(world.api.decode_tag(NAMESPACE | (REENTRANT - 1)).sequence, REENTRANT - 1)
		end)
	end)

	helpers.it("claims nothing for a value it never made", function()
		with_world(nil, function(world)
			local foreign = { 0, 1, -1, 1.5, NAMESPACE | math.mininteger, NAMESPACE + (1 << 40), (1 << 62) | 7, false }
			for _, value in ipairs(foreign) do
				helpers.assert_nil(world.api.lookup_tag(value), tostring(value))
				local metadata, duplicate = world.api.claim_tag(value, "unit")
				helpers.assert_nil(metadata, tostring(value))
				helpers.assert_eq(duplicate, false)
			end
			helpers.assert_eq(world.api.stats().action_handoffs, 0)
		end)
	end)
end)

helpers.describe("a live record names the event exactly", function()
	helpers.it("describes a loopback and a plain pair", function()
		with_world(nil, function(world)
			local down, up = loopback_tags(world)
			local stats = world.api.stats()
			for phase, tag in pairs({ down = down, up = up }) do
				assert_fields(world.api.lookup_tag(tag), {
					owned = true, magic = world.api.MAGIC, tag = tag, session = stats.session, generation = 1,
					owner = "ambient.deferred", effect = "action", batch = 1, ordinal = 1, phase = phase,
					control = false, loopback = true, physical_replay = false, selftest = false,
					source_pid = Native.CURRENT_PID, sequence = tag & (REENTRANT - 1), enriched = true, stale = false,
				}, phase)
			end
			local batch = world:deferred("a")
			helpers.assert_eq(world.api.lookup_tag(batch.tags[1]).loopback, false)
			helpers.assert_eq(world.api.lookup_tag(batch.tags[2]).effect, "replacement")
			world.api.emit_selftest_key_stroke({}, "s")
			world:settle()
			local selftest = world.posted_events[#world.posted_events]:getProperty(Native.USER_DATA)
			helpers.assert_eq(world.api.lookup_tag(selftest).selftest, true)
			helpers.assert_eq(world.api.lookup_tag(selftest).loopback, false)
		end)
	end)

	helpers.it("trusts neither a missing record nor one of another format", function()
		with_world(nil, function(world)
			local down = loopback_tags(world)
			local plain = world:deferred("a").tags[1]
			world.api.MAGIC = "ANOTHER_FORMAT"
			for _, tag in ipairs({ down, NAMESPACE | ACTION | REENTRANT | 5 }) do
				local metadata = world.api.lookup_tag(tag)
				helpers.assert_eq(metadata.enriched, false)
				helpers.assert_eq(metadata.loopback, false, "a dead loopback must not be processed")
				helpers.assert_eq(metadata.encoded_loopback, true)
				helpers.assert_eq(metadata.stale_loopback, true)
			end
			local metadata = world.api.lookup_tag(plain)
			helpers.assert_eq(metadata.stale, true)
			helpers.assert_eq(metadata.encoded_loopback, nil)
			helpers.assert_eq(metadata.stale_loopback, nil)
		end)
	end)
end)

helpers.describe("each consumer claims an event once", function()
	helpers.it("tells a consumer its own second delivery only", function()
		with_world(nil, function(world)
			local tag = world:deferred("a").tags[1]
			for _, case in ipairs({ { nil, false }, { "keymap", false }, { nil, false }, { "keymap", true },
				{ "keystats", false }, { "keymap", true } }) do
				local metadata, duplicate = world.api.claim_tag(tag, case[1])
				helpers.assert_eq(metadata.enriched, true)
				helpers.assert_eq(duplicate, case[2], tostring(case[1]))
			end
		end)
	end)

	helpers.it("refuses an unusable consumer name", function()
		with_world(nil, function(world)
			local tag = world:deferred("a").tags[1]
			for _, name in ipairs({ "", 7, false }) do
				assert_refused(function() world.api.claim_tag(tag, name) end,
					"adapters.synthetic_input.claim_tag: consumer_id", tostring(name))
			end
		end)
	end)

	helpers.it("bounds the consumers of one event", function()
		with_world(nil, function(world)
			local tag = world:deferred("a").tags[1]
			for index = 1, world.api.CONSUMER_LIMIT do
				local _, duplicate = world.api.claim_tag(tag, "consumer." .. index)
				helpers.assert_eq(duplicate, false)
			end
			assert_refused(function() world.api.claim_tag(tag, "one.too.many") end,
				"platform.input.synthetic_input: per-record consumer limit exhausted", "one consumer too many")
			local _, duplicate = world.api.claim_tag(tag, "consumer.1")
			helpers.assert_eq(duplicate, true, "a known consumer is still answered")
		end)
	end)

	helpers.it("invalidates the context once for output of an earlier session", function()
		with_world(nil, function(world)
			local own = world:deferred("a").tags[1]
			local earlier = (own & ~(REENTRANT - 1)) | ((own + (1 << 30)) & (REENTRANT - 1))
			local reentrant = earlier | ACTION | REENTRANT
			local handoffs = world.api.stats().action_handoffs
			world.api.claim_tag(earlier)
			helpers.assert_eq(world.api.stats().action_handoffs, handoffs, "reading without a name changes nothing")
			local metadata, duplicate = world.api.claim_tag(reentrant, "keymap")
			helpers.assert_eq(duplicate, false)
			helpers.assert_eq(metadata.loopback, false)
			helpers.assert_eq(metadata.encoded_loopback, true)
			helpers.assert_eq(metadata.stale_loopback, true)
			helpers.assert_eq(world.api.stats().action_handoffs, handoffs, "a dead signal moved no text")
			metadata, duplicate = world.api.claim_tag(earlier, "keymap")
			helpers.assert_eq(duplicate, false)
			helpers.assert_eq(metadata.stale, true)
			helpers.assert_eq(metadata.stale_loopback, nil)
			helpers.assert_eq(metadata.encoded_loopback, nil)
			world.api.claim_tag(earlier, "keystats")
			helpers.assert_eq(world.api.stats().action_handoffs, handoffs + 1)
			helpers.assert_eq(world.api.stats().stale_context_tags, 1)
		end)
	end)
end)

helpers.describe("each consumer claims an event once, part 2", function()
	helpers.it("keeps a loopback record until its own consumer saw that edge", function()
		with_world(nil, function(world)
			world.api.RECORD_LIMIT = 6
			local down, up = loopback_tags(world)
			world.api.claim_tag(down, "keystats")
			world.api.claim_tag(down, "keymap.loopback_keyup")
			world.api.claim_tag(up, "keymap")
			local plain = world:deferred("p")
			world.api.claim_tag(plain.tags[1], "keymap")
			fill(world, 6)
			helpers.assert_eq(world.api.lookup_tag(down).enriched, true)
			helpers.assert_eq(world.api.lookup_tag(up).enriched, true)
			helpers.assert_eq(world.api.lookup_tag(plain.tags[1]).enriched, false, "ordinary records are evicted")
			world.api.claim_tag(down, "keymap")
			fill(world, 6)
			helpers.assert_eq(world.api.lookup_tag(down).enriched, false)
			helpers.assert_eq(world.api.lookup_tag(up).enriched, true)
			world.api.claim_tag(up, "keymap.loopback_keyup")
			fill(world, 6)
			helpers.assert_eq(world.api.lookup_tag(up).enriched, false)
			helpers.assert_eq(world.api.stats().records <= 6, true)
		end)
	end)
end)

helpers.describe("the diagnostics count every owned resource", function()
	--- Asserts the counters that changed and that every other one is zero.
	--- @param world table World.
	--- @param expected table Counters that are not zero.
	--- @param message string Scenario.
	local function assert_stats(world, expected, message)
		local stats = world.api.stats()
		for _, name in ipairs({ "generation", "action_handoffs", "active_transactions", "records", "pending",
			"pending_deferred", "pending_loopbacks", "pending_lifecycle_callbacks", "pending_post_callback_actions",
			"pending_ordered_input_actions", "pending_ordered_physical_replays", "pending_periodic_cleanup",
			"prepared_mouse_events", "stale_context_tags" }) do
			helpers.assert_eq(stats[name], expected[name] or 0, message .. ": " .. name)
		end
		helpers.assert_eq(stats.record_limit, world.api.RECORD_LIMIT)
		helpers.assert_eq(stats.pump_started, expected.pump_started == true, message .. ": pump")
	end

	helpers.it("starts at zero and follows queued work", function()
		with_world(nil, function(world)
			assert_stats(world, {}, "a new adapter")
			helpers.assert_contains(world.api.stats().session, tostring(Native.CURRENT_PID))
			world:deferred("a")
			assert_stats(world, { generation = 1, active_transactions = 1, records = 2, pending = 1,
				pending_deferred = 1 }, "one queued pair")
			world.api.emit_loopback_key_stroke({}, "f16")
			assert_stats(world, { generation = 2, active_transactions = 2, records = 4, pending = 2,
				pending_deferred = 1, pending_loopbacks = 1 }, "and one loopback")
			world:settle()
			assert_stats(world, { generation = 2, records = 4, pump_started = true }, "after delivery")
			world.api.defer_after_callback("unit", function() end)
			world.api.defer_consumed_input_action("unit", function() end)
			assert_stats(world, { generation = 2, records = 4, pump_started = true, pending_lifecycle_callbacks = 2,
				pending_post_callback_actions = 2, pending_ordered_input_actions = 1 }, "two accepted actions")
		end)
	end)

	helpers.it("does not call a rejected pump started", function()
		with_world({ tap_start_modes_by_call = { "false" }, tap_stop_throws_by_call = { 9 } }, function(world)
			world:deferred("a")
			world:tick(0)
			helpers.assert_eq(#world.native.taps, 1)
			helpers.assert_eq(world.api.stats().pump_started, false)
		end)
	end)
end)
