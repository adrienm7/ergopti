--- tests/unit/metrics/adapters/kc_bridge/test_event_driven_drain.lua

--- ==============================================================================
--- MODULE: KC Bridge Event-Driven Drain Tests
--- DESCRIPTION:
--- Proves that the physical-key ledger is drained only by its path watcher and
--- by the one-shot continuation of a capped drain, never by a periodic timer.
---
--- ROOT CAUSE ENCODED:
--- The bridge armed a 500 ms repeating poll beside its FSEvents watcher. Each
--- tick opened the ledger in the configuration folder, which may sit on a
--- network share, on the thread that serves the event taps: 7,200 opens an
--- hour with no key pressed. The poll's one real duty was to finish a burst
--- longer than MAX_DRAIN_LINES, whose remainder otherwise waited for the next
--- append, and release timestamps are taken at drain time.
--- ==============================================================================

local helpers = require("tests.helpers")
local KcFixture = require("tests.support.kc_bridge_fixture")

-- Larger than two MAX_DRAIN_LINES windows, so the burst needs two continuations.
local BURST_LINES = 450

--- Builds a TimerScheduler double that records every repeating and one-shot
--- acquisition and lets the test deliver one-shot callbacks by hand.
--- @return table scheduler Double installed as core.events.timer_scheduler.
local function make_scheduler()
	local scheduler = { every_calls = 0, pending = {}, cancelled = 0 }
	function scheduler.every()
		scheduler.every_calls = scheduler.every_calls + 1
		return { timer = {} }, true
	end
	function scheduler.after(_delay, callback)
		local handle = { fired = false }
		scheduler.pending[#scheduler.pending + 1] = { handle = handle, callback = callback }
		return handle, true
	end
	function scheduler.cancel(handle)
		handle.fired = true
		scheduler.cancelled = scheduler.cancelled + 1
		return true
	end
	--- Delivers every queued one-shot until none remains.
	--- @return number delivered Count of continuations delivered.
	function scheduler.drain_pending()
		local delivered = 0
		while #scheduler.pending > 0 do
			local entry = table.remove(scheduler.pending, 1)
			if entry.handle.fired ~= true then
				entry.handle.fired = true
				delivered = delivered + 1
				entry.callback()
			end
		end
		return delivered
	end
	return scheduler
end

helpers.describe("KC bridge drains without a periodic poll", function()
	helpers.it("arms no repeating timer at init or restart", function()
		KcFixture.with_context(function(ctx)
			local scheduler = make_scheduler()
			package.loaded["core.events.timer_scheduler"] = scheduler
			local bridge = ctx.load()
			helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), true)
			helpers.assert_eq(bridge.stop(), true)
			helpers.assert_eq(bridge.start(), true)
			helpers.assert_eq(scheduler.every_calls, 0,
				"the ledger must not be reread on a fixed cadence: FSEvents already reports each append")
			helpers.assert_eq(#scheduler.pending, 0, "an idle bridge must own no timer at all")
		end)
	end)

	helpers.it("finishes a burst longer than one drain window after one watcher event", function()
		KcFixture.with_context(function(ctx)
			local scheduler = make_scheduler()
			package.loaded["core.events.timer_scheduler"] = scheduler
			local bridge = ctx.load()
			helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), true)
			for index = 1, BURST_LINES do
				ctx.append(index % 2 == 1 and "a" or "U:a")
			end

			ctx.watcher_callback()
			local continuations = scheduler.drain_pending()

			helpers.assert_eq(bridge.get_stats().drained_total, BURST_LINES,
				"one append event must drain the whole burst, not wait for a later key press")
			helpers.assert_eq(continuations, 2,
				"each capped window must schedule exactly one continuation")
			helpers.assert_eq(scheduler.every_calls, 0, "the continuation must be one-shot")
		end)
	end)

	helpers.it("cancels a pending continuation on stop and ignores its stale delivery", function()
		KcFixture.with_context(function(ctx)
			local scheduler = make_scheduler()
			package.loaded["core.events.timer_scheduler"] = scheduler
			local bridge = ctx.load()
			helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), true)
			for _ = 1, BURST_LINES do ctx.append("a") end

			ctx.watcher_callback()
			helpers.assert_eq(#scheduler.pending, 1, "a capped drain must queue its continuation")
			local drained_before_stop = bridge.get_stats().drained_total
			helpers.assert_eq(bridge.stop(), true)
			helpers.assert_eq(scheduler.cancelled, 1, "stop must release the exact continuation")
			local stale = scheduler.pending[1]
			stale.callback()

			helpers.assert_eq(bridge.get_stats().drained_total, drained_before_stop,
				"a continuation delivered after stop must not read the ledger")
		end)
	end)
end)
