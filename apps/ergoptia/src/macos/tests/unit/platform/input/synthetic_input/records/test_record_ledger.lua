--- tests/unit/platform/input/synthetic_input/records/test_record_ledger.lua

--- ==============================================================================
--- MODULE: Synthetic Input Record Ledger Tests
--- DESCRIPTION:
--- The provenance ledger is bounded: it drops its oldest record first, never a
--- loopback key still waiting for its consumer, and a discarded record leaves
--- the others in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Runs a body with one mouse event per ledger record.
--- @param limit integer Ledger bound.
--- @param body function function(synthetic, add, alive).
local function with_ledger(limit, body)
	local built
	World.run({ prepare = function(fixture) built = World.install_mouse(fixture) end },
		function(synthetic)
			synthetic.RECORD_LIMIT = limit
			local tags = {}
			local function add(name)
				local owner = assert(synthetic.prepare_mouse_event("unit." .. name,
					Fixture.LEFT_MOUSE_DOWN, { x = 1, y = 2 }, { phase = "down" }))
				tags[name] = World.tag_of(built[#built])
				return owner
			end
			local function alive()
				local names = {}
				for name, tag in pairs(tags) do
					if synthetic.lookup_tag(tag).enriched then names[#names + 1] = name end
				end
				table.sort(names)
				return table.concat(names)
			end
			body(synthetic, add, alive)
		end)
end

helpers.describe("synthetic input: bounded record ledger", function()
	helpers.it("drops the oldest record first once the bound is reached", function()
		with_ledger(3, function(synthetic, add, alive)
			for _, step in ipairs({
				{ "a", "a" }, { "b", "ab" }, { "c", "abc" }, { "d", "bcd" }, { "e", "cde" },
			}) do
				add(step[1])
				assert_eq(alive(), step[2], "ledger after " .. step[1])
				assert_eq(synthetic.stats().records, #step[2], "count after " .. step[1])
			end
		end)
	end)

	helpers.it("keeps the eviction order when any record is discarded", function()
		for _, case in ipairs({
			{ discard = "a", left = "bc", then_first = "bcd", then_second = "cde" },
			{ discard = "b", left = "ac", then_first = "acd", then_second = "cde" },
			{ discard = "c", left = "ab", then_first = "abd", then_second = "bde" },
		}) do
			with_ledger(3, function(synthetic, add, alive)
				local owners = {}
				for _, name in ipairs({ "a", "b", "c" }) do owners[name] = add(name) end
				assert_eq(synthetic.discard_mouse_event(owners[case.discard]), true, "discard " .. case.discard)
				assert_eq(alive(), case.left, "left after discarding " .. case.discard)
				assert_eq(synthetic.stats().records, 2, "count after discarding " .. case.discard)
				add("d")
				assert_eq(alive(), case.then_first, "one free place after discarding " .. case.discard)
				add("e")
				assert_eq(alive(), case.then_second, "oldest leaves after discarding " .. case.discard)
				add("f")
				add("g")
				assert_eq(alive(), "efg", "the whole order survives discarding " .. case.discard)
			end)
		end
	end)

	helpers.it("empties and starts again after its only record is discarded", function()
		with_ledger(2, function(synthetic, add, alive)
			synthetic.discard_mouse_event(add("a"))
			assert_eq(synthetic.stats().records, 0, "empty ledger")
			add("b")
			add("c")
			add("d")
			assert_eq(alive(), "cd", "the emptied ledger keeps its bound and its order")
		end)
	end)

	helpers.it("counts nothing twice when an evicted record is discarded later", function()
		with_ledger(1, function(synthetic, add, alive)
			local first = add("a")
			add("b")
			assert_eq(synthetic.discard_mouse_event(first), true, "its owner may still discard it")
			assert_eq(synthetic.stats().records, 1, "the evicted record left the count already")
			assert_eq(alive(), "b", "and the live record stays")
		end)
	end)
end)

--- Emits one loopback key pair.
--- @param synthetic table Adapter.
--- @return table batch
local function loopback_pair(synthetic)
	local batch = synthetic.begin_callback(synthetic.begin("unit.loopback", "action"))
	synthetic.loopbackKeyStroke(batch, {}, "f16")
	return batch
end

helpers.describe("synthetic input: loopback records are pinned", function()
	helpers.it("evicts the oldest record that no consumer still waits for", function()
		with_ledger(4, function(synthetic, add, alive)
			local batch = loopback_pair(synthetic)
			add("a")
			add("b")
			add("c")
			assert_eq(alive(), "bc", "the pinned pair is older but stays")
			for index, event in ipairs(batch.events) do
				assert_eq(synthetic.lookup_tag(World.tag_of(event)).enriched, true, "loopback edge " .. index)
			end
			assert_eq(synthetic.claim_tag(World.tag_of(batch.events[1]), "keymap").loopback, true,
				"the consumer receives the live loopback")
			add("d")
			assert_eq(alive(), "bcd", "a consumed loopback edge is the oldest again")
		end)
	end)

	helpers.it("fails the pair, and rolls it back, when only waiting loopbacks remain", function()
		with_ledger(3, function(synthetic)
			loopback_pair(synthetic)
			local batch = synthetic.begin_callback(synthetic.begin("unit.loopback", "action"))
			local ok, err = pcall(synthetic.loopbackKeyStroke, batch, {}, "f16")
			assert_eq(ok, false, "a loopback nobody can recognise must not be emitted")
			helpers.assert_true(tostring(err):find("cannot allocate key-pair tags", 1, true) ~= nil
				and tostring(err):find("exhausted by live loopback events", 1, true) ~= nil,
				"the refusal says why, got: " .. tostring(err):sub(1, 200))
			assert_eq(#batch.events, 0, "nothing was added to the batch")
			assert_eq(synthetic.stats().records, 2, "the first edge's record is taken back")
		end)
	end)

	helpers.it("rolls nothing back when the first edge already finds no place", function()
		with_ledger(2, function(synthetic)
			loopback_pair(synthetic)
			local batch = synthetic.begin_callback(synthetic.begin("unit.loopback", "action"))
			assert_eq(pcall(synthetic.loopbackKeyStroke, batch, {}, "f16"), false, "refused")
			assert_eq(synthetic.stats().records, 2, "the waiting pair is untouched")
		end)
	end)
end)

helpers.describe("synthetic input: what a record says", function()
	helpers.it("describes each edge of a key pair to its consumers", function()
		World.run({ settings_store = { [World.RESERVATION_KEY] = 700 } }, function(synthetic)
			local tx = synthetic.begin("unit.facts", "replacement")
			local batch = synthetic.begin_callback(tx)
			synthetic.keyStroke(batch, {}, "a")
			synthetic.keyStroke(batch, {}, "b")
			for index, expected in ipairs({ { 1, "down" }, { 1, "up" }, { 2, "down" }, { 2, "up" } }) do
				local tag = World.tag_of(batch.events[index])
				helpers.assert_eq(synthetic.lookup_tag(tag), {
					owned = true, magic = synthetic.MAGIC, tag = tag,
					session = synthetic.stats().session, generation = 1, owner = "unit.facts",
					effect = "replacement", batch = 1, ordinal = expected[1], phase = expected[2],
					control = false, loopback = false, physical_replay = false, selftest = false,
					source_pid = Fixture.CURRENT_PID, sequence = 699 + index,
					enriched = true, stale = false,
				}, "edge " .. index)
			end
		end)
	end)

	helpers.it("limits how many consumers may claim one event", function()
		World.run(nil, function(synthetic)
			synthetic.CONSUMER_LIMIT = 2
			local batch = synthetic.begin_callback(synthetic.begin("unit.claims", "action"))
			synthetic.keyStroke(batch, {}, "a")
			local tag = World.tag_of(batch.events[1])
			for _, consumer in ipairs({ "one", "two" }) do
				local _, duplicate = synthetic.claim_tag(tag, consumer)
				assert_eq(duplicate, false, consumer .. " sees it for the first time")
			end
			local _, again = synthetic.claim_tag(tag, "two")
			assert_eq(again, true, "a second delivery is a duplicate")
			assert_eq(pcall(synthetic.claim_tag, tag, "three"), false, "a third consumer is refused")
		end)
	end)
end)
