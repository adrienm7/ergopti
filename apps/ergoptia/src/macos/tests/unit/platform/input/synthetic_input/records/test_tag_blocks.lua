--- tests/unit/platform/input/synthetic_input/records/test_tag_blocks.lua

--- ==============================================================================
--- MODULE: Synthetic Input Tag Block Tests
--- DESCRIPTION:
--- Every Quartz tag is unique across reloads: blocks are reserved in persisted
--- storage before use, a reload or another reservation never reuses one, and a
--- tag of a block this session owned is never taken for an older session's.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local RING = 1 << 38
local BLOCK = 1 << 20
local ACTION_BIT = 1 << 39
local LOOPBACK_BIT = 1 << 38
local NAMESPACE = 0x455047 << 40

--- Builds one key pair and returns its two tags.
--- @param synthetic table Adapter.
--- @param effect string Transaction effect.
--- @param method string|nil Emitter name.
--- @return integer down, integer up
local function pair_tags(synthetic, effect, method)
	local batch = synthetic.begin_callback(synthetic.begin("unit.tags", effect))
	synthetic[method or "keyStroke"](batch, {}, "a")
	return World.tag_of(batch.events[1]), World.tag_of(batch.events[2])
end

helpers.describe("synthetic input: tag layout and seeding", function()
	helpers.it("encodes the namespace, effect, loopback and sequence in the tag", function()
		World.run({ settings_store = { [World.RESERVATION_KEY] = 5000 } }, function(synthetic)
			local down, up = pair_tags(synthetic, "action")
			helpers.assert_eq(down, NAMESPACE | ACTION_BIT | 5000, "action key-down")
			helpers.assert_eq(up, NAMESPACE | ACTION_BIT | 5001, "action key-up")
			helpers.assert_eq(pair_tags(synthetic, "replacement"), NAMESPACE | 5002, "replacement")
			helpers.assert_eq(pair_tags(synthetic, "action", "loopbackKeyStroke"),
				NAMESPACE | ACTION_BIT | LOOPBACK_BIT | 5004, "loopback action")
		end)
	end)

	helpers.it("seeds the first ever block from the clock, inside the ring", function()
		local epoch = 1900000000.125
		World.run({ epoch = epoch }, function(synthetic, fixture)
			local seed = math.floor(epoch * 1000000) % (RING - BLOCK)
			local down = pair_tags(synthetic, "replacement")
			helpers.assert_eq(synthetic.decode_tag(down).sequence, seed, "microsecond seed")
			helpers.assert_eq(fixture.settings_store[World.RESERVATION_KEY], seed + BLOCK,
				"the reserved block is persisted before any tag is used")
			helpers.assert_eq(synthetic.stats().session,
				string.format("7001:%d:%d", seed, 987654321000),
				"the session names its process, its first sequence and its start tick")
		end)
	end)

	helpers.it("continues from the persisted position and wraps it inside the ring", function()
		for _, case in ipairs({
			{ stored = 0, first = 0, next_block = BLOCK },
			{ stored = 7 * BLOCK, first = 7 * BLOCK, next_block = 8 * BLOCK },
			{ stored = RING - 10, first = RING - 10, next_block = BLOCK - 10 },
			{ stored = RING + 12, first = 12, next_block = BLOCK + 12 },
		}) do
			local store = { [World.RESERVATION_KEY] = case.stored }
			World.run({ settings_store = store }, function(synthetic)
				local down = pair_tags(synthetic, "replacement")
				helpers.assert_eq(synthetic.decode_tag(down).sequence, case.first,
					"first sequence after " .. case.stored)
				helpers.assert_eq(store[World.RESERVATION_KEY], case.next_block,
					"next block after " .. case.stored)
			end)
		end
	end)

	helpers.it("refuses to load when the block cannot be persisted", function()
		local ok, err = pcall(World.run, {
			prepare = function(fixture)
				fixture.settings.set = function() error("defaults are read-only") end
			end,
		}, function() end)
		helpers.assert_eq(ok, false, "an unreserved tag could collide with an older session")
		helpers.assert_true(tostring(err):find("cannot reserve Quartz tag block", 1, true) ~= nil,
			"the refusal names the reservation, got: " .. tostring(err):sub(1, 160))
	end)
end)

--- Uses up tags cheaply: one inert native event stands for every key.
--- @param synthetic table Adapter.
--- @param count integer Even number of tags.
local function burn(synthetic, count)
	local tx = synthetic.begin("unit.burn", "replacement")
	while count > 0 do
		local batch = synthetic.begin_batch(tx)
		for _ = 1, math.min(count, 65536) // 2 do synthetic.keyStroke(batch, {}, "a") end
		synthetic.discard_batch(batch)
		count = count - 65536
	end
	synthetic.seal(tx)
end

--- Replaces the key constructor by one shared event that keeps its last tag.
--- @param fixture table Native fixture.
--- @return table event
local function install_inert_key(fixture)
	local event = { properties = {} }
	function event:setProperty(property, value)
		self.properties[property] = value
		return self
	end
	fixture.eventtap.event.newKeyEvent = function() return event end
	return event
end

helpers.describe("synthetic input: tag block history", function()
	helpers.it("reserves a new block when one is used up and forgets the oldest", function()
		local store = { [World.RESERVATION_KEY] = 0 }
		local event
		World.run({
			settings_store = store,
			prepare = function(fixture) event = install_inert_key(fixture) end,
		}, function(synthetic)
			synthetic.SESSION_BLOCK_HISTORY_LIMIT = 2
			synthetic.RECORD_LIMIT = 2
			local function sequence()
				return synthetic.decode_tag(World.tag_of(event)).sequence
			end
			burn(synthetic, BLOCK)
			helpers.assert_eq(sequence(), BLOCK - 1, "the whole first block is used")
			helpers.assert_eq(store[World.RESERVATION_KEY], BLOCK, "and only then a second one is asked")
			-- Another instance reserved up to here in the meantime.
			store[World.RESERVATION_KEY] = 50 * BLOCK
			burn(synthetic, 2)
			helpers.assert_eq(sequence(), 50 * BLOCK + 1, "the next block starts after every reservation")
			helpers.assert_eq(store[World.RESERVATION_KEY], 51 * BLOCK, "the new block is persisted")

			local function counts_as_older_session(at)
				local before = synthetic.stats().stale_context_tags
				synthetic.claim_tag(NAMESPACE | at, "unit")
				return synthetic.stats().stale_context_tags > before
			end
			helpers.assert_eq(counts_as_older_session(7), false, "evicted tag of the first block")
			helpers.assert_eq(counts_as_older_session(BLOCK - 1), false, "last tag of the first block")
			helpers.assert_eq(counts_as_older_session(BLOCK), true, "tag just after the first block")
			helpers.assert_eq(counts_as_older_session(50 * BLOCK), false, "first tag of the second block")
			helpers.assert_eq(counts_as_older_session(50 * BLOCK - 1), true, "tag just before it")

			burn(synthetic, BLOCK - 2)
			store[World.RESERVATION_KEY] = 90 * BLOCK
			burn(synthetic, 2)
			helpers.assert_eq(sequence(), 90 * BLOCK + 1, "the third block")
			helpers.assert_eq(counts_as_older_session(90 * BLOCK + 5), false, "tag of the third block")
			helpers.assert_eq(counts_as_older_session(50 * BLOCK + 5), false, "tag of the second block")
			helpers.assert_eq(counts_as_older_session(8), true,
				"the history is bounded: a tag of a forgotten block is treated as an older session's")
		end)
	end)
end)
