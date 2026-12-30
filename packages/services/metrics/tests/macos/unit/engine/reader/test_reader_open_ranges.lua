--- tests/unit/metrics/engine/reader/test_reader_open_ranges.lua

--- ==============================================================================
--- MODULE: A Range Of The Typing Page Without A Last Day
--- DESCRIPTION:
--- A range is read in up to three parts: before today, today, and the days to
--- come a wrong clock or another computer may have written. A part added twice
--- doubles the counts, and a part that failed must not pass for a whole answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

--- Reads a range through the three parts.
--- @param first number Days between today and the first day of the range.
--- @param refused string|nil A text whose statements the cache refuses, "ahead" for the
---   part of the days to come.
--- @return boolean complete, boolean ahead Whether days to come were asked for.
local function read_from(first, last, refused)
	local complete, ahead = nil, false
	with_reader({ refuse = refused }, function(_, sql)
		-- Only the part of the days to come starts at a day without naming a last one
		if sql:find("date >=", 1, true) and not sql:find("date <=", 1, true) then
			ahead = true
			if refused == "ahead" then error("refused") end
		end
		return {}
	end, function(reader)
		local _
		_, complete = reader.read_range_split_today("/db", os.date("%Y-%m-%d", os.time() + first * 86400), last)
	end)
	return complete, ahead
end

helpers.describe("a range without a last day", function()
	helpers.it("holds the days to come only when it starts after today", function()
		for _, last in ipairs({ false, "" }) do
			helpers.assert_eq({ read_from(2, last or nil) }, { true, true })
			helpers.assert_eq({ read_from(0, last or nil) }, { true, false })
		end
	end)

	helpers.it("is not complete when only one of its parts could be read", function()
		helpers.assert_eq((read_from(0, nil, "<ngram.tokens:")), false, "the history was refused")
		helpers.assert_eq((read_from(0, nil, "<ngram.tokens_by_app:")), false, "today was refused")
		helpers.assert_eq((read_from(2, nil, "ahead")), false, "the days to come were refused")
	end)
end)

helpers.describe("the check that a kept history is still current", function()
	helpers.it("lets go of the cache", function()
		local world = {}
		with_reader(world, function() return {} end, function(reader) reader.fingerprint("/db", "2026-11-03") end)
		helpers.assert_eq(world.closed, 1)
	end)
end)
