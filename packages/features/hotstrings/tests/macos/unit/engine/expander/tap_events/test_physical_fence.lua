--- tests/unit/hotstrings/engine/expander/tap_events/test_physical_fence.lua

--- ==============================================================================
--- MODULE: Keymap Physical Fence Delivery
--- DESCRIPTION:
--- Output still queued when a physical key arrives is returned to Quartz ahead
--- of that key, and a key the fence replays is consumed. The same holds when
--- reading the event's provenance fails: the key then stays unread, the fence
--- is claimed directly and each failure is logged. Events the callback builds
--- itself follow the fenced ones in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapWorld = require("tests.support.hotstrings.worlds.tap_world")

local CLASSIFY_FAILURE = "Synthetic event provenance classification failed"
local FENCE_FAILURE = "Synthetic physical-input fence failed"

--- A world whose provenance read answers a foreign key with this fence.
local function fenced(fence)
	local w = TapWorld.new()
	w.classify(function() return nil, "foreign", fence end)
	return w
end

--- A world whose provenance read raises, with the direct claim answering `claim`.
local function unclassified(claim)
	local w = TapWorld.new()
	w.classify(function() error("classification refused") end)
	w.module("platform.input.synthetic_input").claim_physical_fence = claim
	return w
end

helpers.describe("keymap physical fence", function()
	helpers.it("consumes a key the fence replays and returns the older events first", function()
		local older = { "older" }
		local w = fenced({ events = older, consume_original = true })
		local slow = w.spy("metrics.engine.perf.hotpath_profiler", "log_if_slow")
		local consumed, events = w.send({ chars = "a" })
		helpers.assert_eq(consumed, true)
		helpers.assert_eq(events, older)
		helpers.assert_eq(slow[1][1], "keydown", "a fenced key is timed like any other")
		w.classify(nil)
		helpers.assert_eq(w.buffer(), " ", "the replay, not this delivery, types the key")
		w.restore()
	end)

	helpers.it("types a key whose fence only carries older events", function()
		local older = { "older" }
		local w = fenced({ events = older, consume_original = false })
		local consumed, events = w.send({ chars = "a" })
		helpers.assert_eq(consumed, false)
		helpers.assert_eq(events, older)
		helpers.assert_eq(w.buffer(), " a")
		w.restore()
	end)

	for _, case in ipairs({
		{ label = "consumes the replayed key", consume = true },
		{ label = "lets the key through", consume = false },
	}) do
		helpers.it(case.label .. " when the provenance read fails", function()
			local older = { "older" }
			local w = unclassified(function() return { events = older, consume_original = case.consume } end)
			local consumed, events = w.send({ chars = "a" })
			helpers.assert_eq(consumed, case.consume)
			helpers.assert_eq(events, older)
			helpers.assert_true(w.logged(CLASSIFY_FAILURE))
			helpers.assert_eq(w.logged(FENCE_FAILURE), false)
			w.restore()
		end)
	end

	helpers.it("reports no fence failure when nothing was queued", function()
		local w = unclassified(function() return nil end)
		helpers.assert_eq((w.send({ chars = "a" })), false)
		helpers.assert_eq(w.logged(FENCE_FAILURE), false)
		w.restore()
	end)

	helpers.it("reports a fence claim that raises and still lets the key through", function()
		local w = unclassified(function() error("claim refused") end)
		helpers.assert_eq((w.send({ chars = "a" })), false)
		helpers.assert_true(w.logged(FENCE_FAILURE))
		w.restore()
	end)
end)

helpers.describe("keymap returned events", function()
	local older, built = { "f1", "f2" }, { "c1", "c2" }
	for _, case in ipairs({
		{ label = "the fenced events then the built ones", fence = older, own = built,
			expected = { "f1", "f2", "c1", "c2" } },
		{ label = "the fenced events alone", fence = older, expected = older },
		{ label = "the built events alone", own = built, expected = built },
	}) do
		helpers.it("returns " .. case.label, function()
			local w = fenced({ events = case.fence })
			local Synthetic = w.module("platform.input.synthetic_input")
			local leave = Synthetic.leave_callback
			Synthetic.leave_callback = function(consume)
				local answer = leave(consume)
				return answer, case.own
			end
			local _, events = w.send({ chars = "a" })
			helpers.assert_eq(table.concat(events, " "), table.concat(case.expected, " "))
			w.restore()
		end)
	end

	helpers.it("answers Quartz what the closed collector decided", function()
		local w = fenced(nil)
		local Synthetic = w.module("platform.input.synthetic_input")
		local leave = Synthetic.leave_callback
		Synthetic.leave_callback = function(consume)
			leave(consume)
			return true, built
		end
		helpers.assert_eq((w.send({ chars = "a" })), true)
		w.restore()
	end)
end)
