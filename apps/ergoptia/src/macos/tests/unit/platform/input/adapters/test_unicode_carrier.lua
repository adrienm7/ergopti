--- tests/unit/platform/input/adapters/test_unicode_carrier.lua

--- ==============================================================================
--- MODULE: Unicode Text Carrier Key
--- DESCRIPTION:
--- Which key code carries a synthetic text event while the user holds keys: never
--- a held one, never one an application acts on, and a mark whose key-up was lost
--- stops counting on its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local STUCK_MS = 3000

-- Keys of the main block (0 to 50) no text may ride: the ISO key, Return, Tab and
-- Space. Applications act on the last three whatever the event's text says.
local LAST_CODE = 50
local NEVER_CARRIERS = { [10] = true, [36] = true, [48] = true, [49] = true }

--- Runs a case over a hand-driven awake clock.
--- @param callback function Receives the carrier and the clock { now, reads }.
local function with_carrier(callback)
	local clock = { now = 1000, reads = 0 }
	World.with_adapter("platform.input.unicode_carrier", { modules = {
		["core.logger.engine.key_event_health"] = {
			STUCK_MS = STUCK_MS,
			now_ms = function() clock.reads = clock.reads + 1; return clock.now end,
		},
	} }, function(carrier) callback(carrier, clock) end)
end

--- Asserts the carrier of the next text event.
local function expect(carrier, keycode, moved, promise)
	local actual, actual_moved = carrier.keycode()
	helpers.assert_eq(actual, keycode, promise)
	helpers.assert_eq(actual_moved, moved, promise .. " (moved)")
end

helpers.describe("unicode carrier: the held keys", function()
	helpers.it("rides key code 0 while nothing is held, without reading the clock", function()
		with_carrier(function(carrier, clock)
			expect(carrier, 0, false, "the default carrier")
			helpers.assert_eq(clock.reads, 0, "a free keyboard costs no clock read")
		end)
	end)

	helpers.it("moves past each held carrier and comes back on its release", function()
		with_carrier(function(carrier)
			carrier.note_physical_key("down", 0)
			expect(carrier, 1, true, "the A is held")
			carrier.note_physical_key("down", 1)
			expect(carrier, 2, true, "the A and the S are held")
			carrier.note_physical_key("up", 0)
			expect(carrier, 0, false, "the A was released")
		end)
	end)

	helpers.it("keeps the default carrier while another key is held", function()
		with_carrier(function(carrier)
			carrier.note_physical_key("down", 49)
			expect(carrier, 0, false, "Space is held")
			carrier.note_physical_key("down", 1)
			expect(carrier, 0, false, "the S is held")
		end)
	end)

	helpers.it("forgets every held key on reset", function()
		with_carrier(function(carrier)
			carrier.note_physical_key("down", 0)
			carrier.reset()
			expect(carrier, 0, false, "after a reset")
		end)
	end)

	helpers.it("offers every plain key of the main block and no other, then refuses", function()
		with_carrier(function(carrier)
			local expected, offered = {}, {}
			for code = 0, LAST_CODE do
				if not NEVER_CARRIERS[code] then
					expected[#expected + 1] = code
					local keycode = carrier.keycode()
					offered[#offered + 1] = keycode
					carrier.note_physical_key("down", keycode)
				end
			end
			helpers.assert_eq(offered, expected, "the carriers in the order they are tried")
			local refusal = helpers.assert_throws(carrier.keycode, "no free carrier is left")
			helpers.assert_eq(refusal, "platform.input.unicode_carrier.keycode: every carrier key is held")
		end)
	end)
end)

helpers.describe("unicode carrier: a lost key-up", function()
	helpers.it("holds a silent key until the stuck delay, then drops its mark for good", function()
		with_carrier(function(carrier, clock)
			carrier.note_physical_key("down", 0)
			clock.now = clock.now + STUCK_MS - 1
			expect(carrier, 1, true, "still within the stuck delay")
			clock.now = clock.now + 1
			expect(carrier, 0, false, "silent for the whole stuck delay")
			local reads = clock.reads
			expect(carrier, 0, false, "the mark is gone")
			helpers.assert_eq(clock.reads, reads, "a dropped mark is not judged again")
		end)
	end)

	helpers.it("keeps a repeating key held past the stuck delay", function()
		with_carrier(function(carrier, clock)
			carrier.note_physical_key("down", 0)
			clock.now = clock.now + STUCK_MS - 1
			carrier.note_physical_key("down", 0)
			clock.now = clock.now + STUCK_MS - 1
			expect(carrier, 1, true, "the autorepeat proves the key is down")
		end)
	end)
end)

helpers.describe("unicode carrier: the edges it accepts", function()
	for _, case in ipairs({
		{ "repeat", 0, "phase", "an unknown phase" },
		{ nil, 0, "phase", "no phase" },
		{ "down", "a", "keycode", "a key name" },
		{ "up", nil, "keycode", "no key" },
	}) do
		helpers.it("refuses " .. case[4] .. " and records nothing", function()
			with_carrier(function(carrier)
				local refusal = helpers.assert_throws(function()
					carrier.note_physical_key(case[1], case[2])
				end)
				helpers.assert_contains(tostring(refusal), case[3], "the refusal names the argument")
				expect(carrier, 0, false, "after a refused edge")
			end)
		end)
	end
end)
