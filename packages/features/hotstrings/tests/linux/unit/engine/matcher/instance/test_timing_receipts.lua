--- tests/unit/hotstrings/engine/matcher/instance/test_timing_receipts.lua

--- ==============================================================================
--- MODULE: Expansion Delay Timing (shared)
--- DESCRIPTION:
--- The time between the last input letter and the expander stays right through
--- every edit of the buffer, and is absent when it was never measured.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto = Drive.auto

local function press(engine, ch, at)
	return Drive.key(engine, ch, { typed_at_ms = at })
end

local function gap(engine, count)
	return engine:tail_timing_receipt(count or 2).expander_gap_ms
end

--- An engine whose buffer holds q, then « ab » turned into c.
local function expanded()
	local engine = Drive.engine({ auto("ab", "c") })
	press(engine, "q", 100)
	press(engine, "a", 200)
	engine:apply_expansion(press(engine, "b", 500))
	return engine
end

helpers.describe("shared.matcher: the gap of an expansion", function()
	helpers.it("is zero for a trigger that is its own expander", function()
		local engine = Drive.engine({ auto("★", "x") })
		press(engine, "a", 100)
		helpers.assert_eq(press(engine, "★", 500).expander_gap_ms, 0)
	end)

	helpers.it("is absent when either key is untimed or the clock went back", function()
		for _, times in ipairs({ { false, 500 }, { 100, false }, { 500, 100 } }) do
			local engine = Drive.engine({ auto("ab", "x") })
			press(engine, "a", times[1] or nil)
			local result = press(engine, "b", times[2] or nil)
			helpers.assert_eq(result.replacement, "x")
			helpers.assert_nil(result.expander_gap_ms)
		end
	end)

	helpers.it("stamps every character of a composed key", function()
		local engine = Drive.engine({ auto("zz", "x") })
		press(engine, "a", 100)
		press(engine, "bc", 500)
		helpers.assert_eq(gap(engine), 0)
		helpers.assert_eq(gap(engine, 3), 0)
		press(engine, "d", 800)
		helpers.assert_eq(gap(engine), 300)
	end)
end)

helpers.describe("shared.matcher: the times follow the buffer", function()
	helpers.it("stamps an expansion's text with the key that fired it", function()
		helpers.assert_eq(gap(expanded()), 400)
	end)

	helpers.it("drops the time of an erased character", function()
		local engine = Drive.engine({ auto("zz", "x") })
		press(engine, "a", 100)
		press(engine, "b", 200)
		press(engine, "x", 900)
		engine:backspace()
		helpers.assert_eq(gap(engine), 100)
	end)

	helpers.it("stamps a restored text with the time of the restore", function()
		local engine = expanded()
		engine:restore("abc", true, 700)
		helpers.assert_eq(gap(engine), 0)
		press(engine, "d", 1000)
		helpers.assert_eq(gap(engine), 300)
	end)
end)

helpers.describe("shared.matcher: the times after the rolling window moved", function()
	local function time_of(index)
		return index * index
	end

	--- Fills the window past its end with keys at growing intervals.
	local function overflow(engine, fill)
		for index = 1, 258 do press(engine, "m", time_of(index)) end
		if fill then fill(engine) end
		while engine:buffer_length() > 2 do engine:backspace() end
		return gap(engine)
	end

	helpers.it("keeps each time on its character after typing past it", function()
		-- The window holds the keys 3 to 258, so the two left are 3 and 4.
		helpers.assert_eq(overflow(Drive.engine({ auto("zz", "x") })), time_of(4) - time_of(3))
	end)

	helpers.it("keeps each time on its character after an expansion past it", function()
		local kept = overflow(Drive.engine({ auto("zz", "x") }), function(engine)
			engine:apply_expansion({ replacement = "nnn", backspace_count = 0 })
		end)
		helpers.assert_eq(kept, time_of(7) - time_of(6))
	end)

	helpers.it("keeps each time on its character after a restore past it", function()
		local engine = Drive.engine({ auto("zz", "x") })
		engine:restore(string.rep("m", 258), true, 50)
		press(engine, "n", 90)
		while engine:buffer_length() > 2 do engine:backspace() end
		helpers.assert_eq(gap(engine), 0)
	end)
end)

helpers.describe("shared.matcher: a cascade's delay after the buffer moved", function()
	--- The gap the gate receives for the step that follows « ab », when the keys
	--- come at growing intervals after `before` has filled the buffer.
	local function step_gap(before)
		local engine = Drive.engine({ auto("ab", "c"), auto("mc", "y") })
		before(engine)
		local seen
		local options = { cascade_max_arrows = 2, cascade_gate = function(step)
			seen = step.expander_gap_ms
			return true
		end }
		local index = 0
		for ch in (string.rep("m", 258) .. "ab"):gmatch(".") do
			index = index + 1
			options.typed_at_ms = index * index
			Drive.key(engine, ch, options)
		end
		return seen
	end

	-- « b » is the 260th key and the letter before « a » the 258th.
	local EXPECTED = 260 * 260 - 258 * 258

	for way, before in pairs({
		["typing past its end"] = function() end,
		["an expansion past its end"] = function(engine)
			engine:apply_expansion({ replacement = string.rep("m", 258), backspace_count = 0 })
		end,
		["a restore past its end"] = function(engine) engine:restore(string.rep("m", 258), true, 1) end,
		["a restore over earlier keys"] = function(engine)
			press(engine, "a", 1)
			press(engine, "a", 2)
			engine:restore("", true, false)
		end,
	}) do
		helpers.it("is measured on the right keys after " .. way, function()
			helpers.assert_eq(step_gap(before), EXPECTED)
		end)
	end
end)

helpers.describe("shared.matcher: the timing receipt of a tail", function()
	helpers.it("answers for a whole count inside the buffer only", function()
		local engine = expanded()
		helpers.assert_eq(engine:tail_timing_receipt(1).expander_gap_ms, 0)
		for _, count in ipairs({ 0, 1.5, 3, "1" }) do
			helpers.assert_nil(engine:tail_timing_receipt(count))
		end
	end)
end)
