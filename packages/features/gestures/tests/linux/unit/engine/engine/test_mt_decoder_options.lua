--- tests/unit/gestures/engine/engine/test_mt_decoder_options.lua

--- ==============================================================================
--- MODULE: Multitouch Decoder, Options and Kernel Registers
--- DESCRIPTION:
--- A decoder refuses settings it cannot judge a touch with, falls back on the
--- shared registry or fails closed when the registry is broken, and takes the
--- kernel's registers only when they are whole and no touch is in progress.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pad = require("tests.unit.gestures.engine.decoder_pad")

local Decoder = Pad.load()

--- The message of a refused construction.
--- @param module table
--- @param opts table|nil
--- @return string
local function refusal(module, opts)
	local ok, detail = pcall(module.new, opts)
	helpers.assert_eq(ok, false, "the decoder must be refused")
	return tostring(detail)
end

--- A registry answering the given millisecond counts over the shipped ones.
--- @param overrides table key -> value, false for a missing key.
--- @return table
local function timings(overrides)
	local Real = require("core.timing.engine.timings")
	local function answer(read, section, key)
		local value = overrides[key]
		if value == nil then return read(section, key) end
		return value or nil
	end
	return {
		sec = function(section, key) return answer(Real.sec, section, key) end,
		count = function(section, key) return answer(Real.count, section, key) end,
	}
end




-- =================================================================
-- =================================================================
-- ======= 1/ Options ==============================================
-- =================================================================
-- =================================================================

local DURATIONS = {
	{ "swipe_minimum_mm", { 0, -1 }, "[gestures].decoder_swipe_minimum_mm must be a positive number" },
	{ "pair_scroll_travel_mm", { 0, -1 }, "[gestures].pair_scroll_travel_mm must be a positive number" },
	{ "stable_frames", { 0, 0.5 }, "[gestures].finger_join_frames must be a positive frame count" },
	{ "landing_sec", { -1 }, "[gestures].multi_finger_landing_ms must be a duration" },
	{ "scroll_guard_sec", { -1 }, "[gestures].scroll_momentum_guard_ms must be a duration" },
}

helpers.describe("mt decoder: options it refuses", function()
	helpers.it("names the setting that cannot be used", function()
		for _, case in ipairs(DURATIONS) do
			for _, value in ipairs(case[2]) do
				helpers.assert_contains(refusal(Decoder, { [case[1]] = value }), case[3])
			end
		end
	end)

	helpers.it("accepts the smallest usable settings", function()
		for _, opts in ipairs({ { swipe_minimum_mm = 0.5 }, { pair_scroll_travel_mm = 0.5 }, { stable_frames = 1 },
			{ landing_sec = 0 }, { scroll_guard_sec = 0 }, { units_per_mm = { x = 0.5, y = 0.5 } } }) do
			helpers.assert_true(Decoder.new(opts) ~= nil)
		end
	end)

	helpers.it("refuses a register query that is not a function", function()
		helpers.assert_contains(refusal(Decoder, { query_registers = 1 }),
			"query_registers must be a function answering the kernel's multitouch registers")
	end)

	helpers.it("refuses a scale that is not positive on both axes", function()
		for _, units in ipairs({ 10, { y = 10 }, { x = 10 }, { x = "wide", y = 10 }, { x = 10, y = "tall" },
			{ x = 0, y = 10 }, { x = 10, y = 0 }, { x = -1, y = 10 }, { x = 10, y = -1 } }) do
			helpers.assert_contains(refusal(Decoder, { units_per_mm = units }),
				"units_per_mm must give positive x and y device units per milli")
		end
	end)

	helpers.it("refuses a registry without a usable fallback resolution", function()
		for _, fallback in ipairs({ 0, false }) do
			local module = Pad.load(timings({ touchpad_fallback_units_per_mm = fallback }))
			helpers.assert_contains(refusal(module),
				"[gestures].touchpad_fallback_units_per_mm must be a positive resolution")
		end
		local module = Pad.load(timings({ touchpad_fallback_units_per_mm = 0.5 }))
		helpers.assert_true(module.new() ~= nil)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ A broken registry and the clock ======================
-- =================================================================
-- =================================================================

--- A three-finger touch lifted `held` seconds after it landed.
--- @param module table
--- @param opts table|nil
--- @param start number|nil Stamp of the landing, in microseconds; nil for none.
--- @param held number|nil Microseconds.
--- @return table|nil gesture
local function held_touch(module, opts, start, held)
	local decoder = module.new(opts)
	local function feed(etype, code, value, stamp)
		return decoder:feed({ type = etype, code = code, value = value, timestamp_us = stamp })
	end
	feed(Pad.EV_ABS, module.ABS_MT_TRACKING_ID, 1)
	feed(Pad.EV_ABS, module.ABS_MT_POSITION_X, 100)
	feed(Pad.EV_ABS, module.ABS_MT_POSITION_Y, 100)
	feed(Pad.EV_KEY, Pad.BTN_TOUCH, 1)
	feed(Pad.EV_KEY, Pad.TOOL[3], 1)
	feed(Pad.EV_SYN, 0, 0, start)
	feed(Pad.EV_SYN, 0, 0, start)
	feed(Pad.EV_KEY, Pad.BTN_TOUCH, 0)
	return feed(Pad.EV_SYN, 0, 0, start and start + held)
end

helpers.describe("mt decoder: the registry and the clock", function()
	helpers.it("says nothing when the registry is whole", function()
		local module, lines = Pad.load()
		helpers.assert_eq(lines, {})
		helpers.assert_eq(held_touch(module, nil, 1000000, 100000).tap, true)
	end)

	helpers.it("says the tap ceiling is unreadable and then reports no tap", function()
		local module, lines = Pad.load(timings({ tap_max_ms = false }))
		helpers.assert_eq(lines, { { level = "error", tag = "gestures.mt_decoder",
			text = "[gestures].tap_max_ms is unreadable — taps cannot be time-bounded." } })
		helpers.assert_nil(held_touch(module, nil, 1000000, 100000))
	end)

	helpers.it("times a touch by the kernel's stamps to the microsecond", function()
		helpers.assert_eq(held_touch(Decoder, { tap_max_sec = 1000 }, 1000000, 1000000000).tap, true)
		helpers.assert_nil(held_touch(Decoder, { tap_max_sec = 1000 }, 1000000, 1000000500))
	end)

	helpers.it("takes a stamp of one microsecond and none of zero", function()
		local now = 0
		local function clock()
			now = now + 10
			return now
		end
		helpers.assert_eq(held_touch(Decoder, { now_sec = clock }, 1, 100000).tap, true)
		helpers.assert_nil(held_touch(Decoder, { now_sec = clock }, 0, 0))
	end)

	helpers.it("times unstamped events on the monotonic clock", function()
		local name = "core.logger.engine.monotonic"
		local previous, now = package.loaded[name], 0
		package.loaded[name] = { now_sec = function()
			now = now + 10
			return now
		end }
		local ok, gesture = pcall(held_touch, Decoder, nil, nil, nil)
		package.loaded[name] = previous
		helpers.assert_true(ok, tostring(gesture))
		helpers.assert_nil(gesture, "ten seconds between frames is a rest")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ The kernel's registers ===============================
-- =================================================================
-- =================================================================

local WHOLE = { id = 1, x = 1, y = 1 }

local REFUSED = {
	{ 5, "the snapshot is not a table" },
	{ { current_slot = "0", slots = {} }, "the selected slot is not a slot index" },
	{ { current_slot = -1, slots = {} }, "the selected slot is not a slot index" },
	{ { current_slot = 0.5, slots = {} }, "the selected slot is not a slot index" },
	{ { current_slot = 0 }, "the snapshot names no slots" },
	{ { current_slot = 0, slots = { a = WHOLE } }, "a slot index is not a non-negative integer" },
	{ { current_slot = 0, slots = { [-1] = WHOLE } }, "a slot index is not a non-negative integer" },
	{ { current_slot = 0, slots = { [0.5] = WHOLE } }, "a slot index is not a non-negative integer" },
	{ { current_slot = 0, slots = { [0] = 4 } }, "slot 0 is not a table" },
	{ { current_slot = 0, slots = { [0] = { x = 1, y = 1 } } }, "slot 0 has no id register" },
	{ { current_slot = 0, slots = { [0] = { id = 1, y = 1 } } }, "slot 0 has no x register" },
	{ { current_slot = 0, slots = { [0] = { id = 1, x = 1 } } }, "slot 0 has no y register" },
	{ { current_slot = 0, slots = { [0] = { id = 1, x = 1, y = 1, major = "big" } } },
		"slot 0 has a non-numeric major axis" },
}

helpers.describe("mt decoder: the kernel's registers", function()
	helpers.it("says why a snapshot is refused", function()
		for _, case in ipairs(REFUSED) do
			local seeded, reason = Decoder.new():resync(case[1])
			helpers.assert_eq(seeded, false)
			helpers.assert_eq(reason, case[2])
		end
	end)

	helpers.it("takes slot one, selected, with or without a major axis", function()
		local seeded, reason = Decoder.new():resync({ current_slot = 1,
			slots = { [0] = WHOLE, [1] = { id = -1, x = 2, y = 2, major = 4 } } })
		helpers.assert_eq(seeded, true)
		helpers.assert_nil(reason)
	end)

	helpers.it("refuses while a touch is in progress", function()
		local pad = Pad.new()
		pad.key(Pad.BTN_TOUCH, 1)
		local seeded, reason = pad.decoder:resync({ current_slot = 0, slots = {} })
		helpers.assert_eq(seeded, false)
		helpers.assert_eq(reason, "a touch is in progress")
		pad.frame(1)
		pad.key(Pad.BTN_TOUCH, 0)
		seeded, reason = pad.decoder:resync({ current_slot = 0, slots = {} })
		helpers.assert_eq(seeded, false)
		helpers.assert_eq(reason, "a touch is in progress")
	end)

	helpers.it("refuses inside a lost packet", function()
		local pad = Pad.new()
		pad.feed(Pad.EV_SYN, 3, 0)
		local seeded, reason = pad.decoder:resync({ current_slot = 0, slots = {} })
		helpers.assert_eq(seeded, false)
		helpers.assert_eq(reason, "the dropped packet has not ended")
	end)

	helpers.it("keeps a held contact whose tracking id is zero", function()
		local pad = Pad.new()
		helpers.assert_true(pad.decoder:resync({ current_slot = 0, slots = { [0] = { id = 0, x = 1000, y = 1000 } } }))
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(1)
		pad.frame(1)
		pad.contact(nil, 1200, nil)
		pad.frame(1.1)
		helpers.assert_eq(pad.lift(1.2).direction, "right")
	end)

	helpers.it("forgets what it held before the snapshot", function()
		local pad = Pad.new()
		pad.contact(1, 5000, 5000, 3)
		helpers.assert_true(pad.decoder:resync({ current_slot = 0, slots = {} }))
		pad.land(1, 1)
		pad.move(1, 1.1, 150, 0)
		helpers.assert_eq(pad.lift(1.2).direction, "right")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 4/ After a lost packet ==================================
-- =================================================================
-- =================================================================

--- Loses a packet and reads what was logged when it ended.
--- @param query function|nil The register query.
--- @return table lines
local function after_loss(query)
	local pad = Pad.new({ query_registers = query })
	pad.feed(Pad.EV_SYN, 3, 0)
	pad.frame(1)
	return pad.lines
end

local UNREADABLE = "Touchpad registers unreadable after SYN_DROPPED (%s): "
	.. "a contact on a retained coordinate is missed until it moves."

helpers.describe("mt decoder: after a lost packet", function()
	helpers.it("queries the registers once, when the packet has ended", function()
		local asked = 0
		local pad = Pad.new({ query_registers = function()
			asked = asked + 1
			return { current_slot = 2, slots = {} }
		end })
		pad.feed(Pad.EV_SYN, 3, 0)
		pad.count(2)
		pad.feed(Pad.EV_SYN, 2, 0)
		pad.contact(0, 1, 1, 4)
		helpers.assert_eq(asked, 0)
		helpers.assert_eq(pad.decoder:fingers_down(), 0)
		pad.frame(1)
		helpers.assert_eq(asked, 1)
		helpers.assert_eq(Pad.texts(pad.lines, "debug"),
			{ "Touchpad registers re-read after SYN_DROPPED: slot 2 selected." })
		helpers.assert_eq(pad.lines[1].tag, "gestures.mt_decoder")
	end)

	helpers.it("says nothing when no query was given", function()
		helpers.assert_eq(after_loss(nil), {})
	end)

	helpers.it("warns with what the query answered", function()
		for _, case in ipairs({
			{ function() return nil, "ioctl refused" end, "ioctl refused" },
			{ function() return nil end, "no answer" },
			{ function() error("gone", 0) end, "gone" },
		}) do
			helpers.assert_eq(Pad.texts(after_loss(case[1]), "warn"), { string.format(UNREADABLE, case[2]) })
		end
	end)

	helpers.it("warns why registers were refused", function()
		helpers.assert_eq(Pad.texts(after_loss(function() return 7 end), "warn"), {
			"Touchpad registers refused after SYN_DROPPED (the snapshot is not a table): "
				.. "a contact on a retained coordinate is missed until it moves." })
	end)
end)

return true
