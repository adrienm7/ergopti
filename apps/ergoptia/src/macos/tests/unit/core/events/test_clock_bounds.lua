--- tests/unit/core/events/test_clock_bounds.lua

--- ==============================================================================
--- MODULE: Quartz Event Clock Bounds
--- DESCRIPTION:
--- Pins the event clock on both sides of each of its limits: the plausible ages,
--- the window its floor is measured over, the staleness bound every physical-input
--- tap shares, and what it answers when a stamp or the host clock is unreadable.
---
--- FEATURES & RATIONALE:
--- 1. An age judged plausible too widely reads the wrong clock scale; too
---    narrowly, it loses the freezes the staleness bound exists for.
--- 2. The clock runs inside event-tap callbacks: a malformed event must answer
---    "unproven", never raise there.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.events.clock"
local NS_PER_MS = 1000000
-- Far enough from zero that only the nanosecond scale can be plausible.
local STAMP = 10000000000000

--- Runs a case against a fresh clock over a host time the case owns.
--- @param callback function Receives (clock, host); host.now is absoluteTime's result.
local function with_clock(callback)
	helpers.with_stub_scope({ MODULE }, function()
		local host = { now = 0 }
		_G.hs = { timer = { absoluteTime = function()
			if host.failure ~= nil then error(host.failure, 0) end
			return host.now
		end } }
		callback(require(MODULE), host)
	end)
end

--- Builds an event whose raw stamp is `value`.
local function event(value)
	return { timestamp = function() return value end }
end

--- Observes one event stamped `stamp` that reaches the tap `age_ms` later.
local function observe(clock, host, stamp, age_ms)
	host.now = stamp + age_ms * NS_PER_MS
	return clock.lateness_ms(event(stamp))
end

helpers.describe("event clock: plausible ages", function()
	for _, case in ipairs({
		{ name = "the oldest plausible age", offset = 60000 * NS_PER_MS, lateness = 0 },
		{ name = "one nanosecond-scale step past it", offset = 60000 * NS_PER_MS + 1000, lateness = nil },
		{ name = "the largest clock skew", offset = -50 * NS_PER_MS, lateness = 0 },
		{ name = "a skew just past it", offset = -50 * NS_PER_MS - 1000, lateness = nil },
	}) do
		helpers.it("judges " .. case.name, function()
			with_clock(function(clock, host)
				host.now = STAMP + case.offset
				local results = table.pack(clock.lateness_ms(event(STAMP)))
				helpers.assert_eq(results.n, 2)
				helpers.assert_eq(results[1], case.lateness)
				helpers.assert_eq(results[2], STAMP, "the raw stamp is returned even without a proven age")
			end)
		end)
	end

	helpers.it("keeps the scale of the smallest plausible age for durations", function()
		with_clock(function(clock, host)
			helpers.assert_nil(clock.duration_ms(0, 3000000), "no scale is known before a plausible age")
			-- 1e6 raw units are 1 ms or 41.7 ms old stamps: both ages are plausible at
			-- 50 ms, and the raw-tick reading is the younger one.
			host.now = 50 * NS_PER_MS
			helpers.assert_eq(clock.lateness_ms(event(1000000)), 0)
			helpers.assert_eq(clock.duration_ms(0, 3000000), 125)
			helpers.assert_eq(clock.duration_ms(3000000, 0), -125)
			observe(clock, host, STAMP, 5)
			helpers.assert_eq(clock.duration_ms(1000000, 4000000), 3)
		end)
	end)

	helpers.it("measures a duration between two integer stamps only", function()
		with_clock(function(clock, host)
			observe(clock, host, STAMP, 0)
			helpers.assert_eq(clock.duration_ms(1000000, 2000000), 1)
			helpers.assert_nil(clock.duration_ms(1.5, 2000000))
			helpers.assert_nil(clock.duration_ms(1000000, 2.5))
			helpers.assert_nil(clock.duration_ms(nil, 2000000))
			helpers.assert_nil(clock.duration_ms(1000000, nil))
		end)
	end)
end)

helpers.describe("event clock: unreadable inputs", function()
	helpers.it("answers nil and nil for an event without a positive integer stamp", function()
		with_clock(function(clock, host)
			host.now = 10
			for name, candidate in pairs({
				no_method = {},
				zero = event(0),
				negative = event(-1),
				float = event(5.5),
				text = event("5"),
				-- A raised integer must not pass for the stamp it was not returned as.
				raising = { timestamp = function() error(5, 0) end },
			}) do
				local results = table.pack(clock.lateness_ms(candidate))
				helpers.assert_eq(results.n, 2, name)
				helpers.assert_nil(results[1], name)
				helpers.assert_nil(results[2], name)
			end
			local missing = table.pack(clock.lateness_ms(nil))
			helpers.assert_eq(missing.n, 2)
			helpers.assert_nil(missing[2])
		end)
	end)

	helpers.it("accepts the smallest positive stamp", function()
		with_clock(function(clock, host)
			host.now = NS_PER_MS
			local lateness, stamp = clock.lateness_ms(event(1))
			helpers.assert_eq(lateness, 0)
			helpers.assert_eq(stamp, 1)
		end)
	end)

	helpers.it("keeps the stamp and proves no age when the host clock is unreadable", function()
		local breakages = {
			no_hammerspoon = function() _G.hs = nil end,
			no_timer = function() _G.hs = {} end,
			no_clock = function() _G.hs = { timer = {} } end,
			-- The raised number is close to the stamp: read as the time it would
			-- prove an age that was never measured.
			raising = function(host) host.failure = STAMP + 1 end,
			text = function(host) host.now = "late" end,
		}
		for name, break_clock in pairs(breakages) do
			with_clock(function(clock, host)
				break_clock(host)
				local lateness, stamp = clock.lateness_ms(event(STAMP))
				helpers.assert_nil(lateness, name)
				helpers.assert_eq(stamp, STAMP, name)
				local stale, measured, read = clock.is_stale(event(STAMP))
				helpers.assert_eq(stale, false, name)
				helpers.assert_nil(measured, name)
				helpers.assert_eq(read, STAMP, name)
			end)
		end
	end)
end)

helpers.describe("event clock: the lateness floor", function()
	helpers.it("measures from the freshest of the last 32 events, and no further back", function()
		with_clock(function(clock, host)
			helpers.assert_eq(observe(clock, host, STAMP, 0), 0)
			for index = 1, 31 do
				helpers.assert_eq(observe(clock, host, STAMP + index, 100), 100,
					"the fresh event is still in the window at " .. index)
			end
			helpers.assert_eq(observe(clock, host, STAMP + 32, 100), 0,
				"the 32nd later event evicts the fresh one")
		end)
	end)

	helpers.it("reports an event stale from 500 ms late on", function()
		for _, case in ipairs({ { 499, false }, { 500, true }, { 501, true } }) do
			with_clock(function(clock, host)
				observe(clock, host, STAMP, 0)
				host.now = STAMP + 1 + case[1] * NS_PER_MS
				local stale, lateness, stamp = clock.is_stale(event(STAMP + 1))
				helpers.assert_eq(stale, case[2])
				helpers.assert_eq(lateness, case[1])
				helpers.assert_eq(stamp, STAMP + 1)
			end)
		end
	end)

	helpers.it("forgets every earlier event on reset", function()
		with_clock(function(clock, host)
			-- The fresh event is the later one: a reset that only rewound the window
			-- would overwrite the first sample and still measure from this one.
			helpers.assert_eq(observe(clock, host, STAMP, 100), 0)
			helpers.assert_eq(observe(clock, host, STAMP + 1, 0), 0)
			clock.reset()
			helpers.assert_nil(clock.duration_ms(0, 1), "the learned scale is forgotten")
			helpers.assert_eq(observe(clock, host, STAMP + 1, 100), 0, "the old floor is forgotten")
			-- Only a forgotten stamp contributes its sample again.
			helpers.assert_eq(observe(clock, host, STAMP + 2, 300), 200)
		end)
	end)
end)

helpers.describe("event clock: one event seen by several taps", function()
	helpers.it("counts once in the window, however often it is read", function()
		with_clock(function(clock, host)
			observe(clock, host, STAMP, 0)
			for _ = 1, 40 do
				helpers.assert_eq(observe(clock, host, STAMP + 1, 100), 100,
					"a repeated reading must not evict the fresh event")
			end
		end)
	end)
end)

return true
