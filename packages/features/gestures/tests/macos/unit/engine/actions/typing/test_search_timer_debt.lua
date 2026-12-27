--- tests/unit/gestures/engine/actions/typing/test_search_timer_debt.lua

--- ==============================================================================
--- MODULE: Web Search Timers Left Behind
--- DESCRIPTION:
--- A timer macOS would not stop is never forgotten by the search of the other
--- feature, odd timers and queues are not trusted, a pause concerns its own
--- feature only, and a settled search holds no transaction any more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

--- Leaves a capture timer of the gestures that macOS would not stop.
local function leave_timer(w)
	w.during_timer(function(timer)
		helpers.assert_true(w.pause())
		w.stop_mode = "false"
		timer.name = "left"
	end)
	w.search()
	helpers.assert_eq(w.timers[1].name, "left")
end

helpers.describe("a search timer macOS would not stop", function()
	it("is still owed after the other feature got no timer", function(w)
		leave_timer(w)
		w.refuse_timer("nil")
		w.search(World.SHORTCUT)
		w.log = {}
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "search_web capture timer stop refused")
		w.stop_mode = nil
		helpers.assert_true(w.pause())
	end)

	it("is asked once, under its own name, when it was to give the clipboard back", function(w)
		w.copied()
		w.refuse_writes("false")
		w.fire()
		w.refuse_writes(nil)
		w.stop_mode = "false"
		helpers.assert_eq(w.pause(), false)
		helpers.assert_eq(w.timers[2].stops, 1)
		w.expect_log("error", "search_web restore timer stop refused")
		w.expect_log("error", "search_web capture timer stop refused", 0)
		w.stop_mode = nil
		helpers.assert_true(w.pause())
		w.expect_restored()
	end)

	it("is owed even when it is no timer at all", function(w)
		w.timer_plans[1] = function() return true end
		w.copied()
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "search_web capture timer has no readable stop method")
	end)
end)

helpers.describe("the timers of two searches", function()
	--- Leaves a retry of the gestures armed for a clipboard already given back.
	local function leave_retry(w)
		w.copied()
		w.refuse_writes("false")
		w.during_timer(function()
			w.refuse_writes(nil)
			helpers.assert_true(w.pause())
		end)
		w.fire()
		helpers.assert_eq(#w.armed(), 1)
		return w.armed()[1]
	end

	it("do not replace each other when the first is still owed", function(w)
		leave_timer(w)
		w.copied(World.SHORTCUT)
		w.fire(w.timers[2])
		helpers.assert_eq(#w.urls, 1)
		helpers.assert_eq(w.pause(), false)
		helpers.assert_eq(w.board, w.original)
		w.stop_mode = nil
		helpers.assert_true(w.pause())
		w.expect_restored()
	end)

	it("each give their own clipboard back", function(w)
		local left = leave_retry(w)
		w.copied(World.SHORTCUT)
		w.refuse_writes("false")
		w.fire(w.timers[3])
		w.refuse_writes(nil)
		helpers.assert_eq(#w.armed(), 2, "the retry of the shortcuts is planned too")
		helpers.assert_true(w.pause())
		helpers.assert_eq({ left.stops, #w.armed() }, { 1, 1 })
		w.fire()
		w.expect_restored()
	end)

	for _, binding in ipairs({ World.BINDING, World.SHORTCUT }) do
		it("both live when one starts as the other gets its timer, for " .. binding, function(w)
			w.during_timer(function()
				helpers.assert_true(w.pause())
				helpers.assert_true(w.resume())
				helpers.assert_eq(w.search(binding), true)
			end)
			w.search()
			helpers.assert_eq(#w.armed(), 1, "only the timer of the search that ended is stopped")
			w.deliver()
			w.fire()
			helpers.assert_eq(#w.urls, 1)
			w.expect_restored()
			w.expect_healthy()
		end)

		it("both live when one starts as the other gets no timer, for " .. binding, function(w)
			w.timer_plans[1] = function(timer)
				timer.armed = false
				helpers.assert_true(w.pause())
				helpers.assert_true(w.resume())
				helpers.assert_eq(w.search(binding), true)
				return nil
			end
			w.search()
			w.deliver()
			w.fire()
			helpers.assert_eq(#w.urls, 1)
			w.expect_restored()
		end)
	end
end)

helpers.describe("a search ended while its timer stops", function()
	--- The pause comes inside the stop of the timer of a failed copy.
	local function end_inside_stop(w)
		w.search()
		w.dispatched()
		w.timers[1].on_stop = function()
			w.timers[1].on_stop = nil
			helpers.assert_true(w.pause())
		end
		w.complete("failed")
	end

	it("says that it was already over", function(w)
		end_inside_stop(w)
		w.expect_log("error", "copy transaction failed: failed (restore=stale search generation)")
		helpers.assert_eq(w.board, w.original)
	end)

	it("leaves no timer behind", function(w)
		end_inside_stop(w)
		helpers.assert_eq(#w.armed(), 0)
		helpers.assert_true(w.pause())
		helpers.assert_eq(w.writes, 1)
	end)

	it("lets a second gesture during the next search be ignored", function(w)
		end_inside_stop(w)
		helpers.assert_true(w.resume())
		w.expect_healthy()
	end)

	it("lets a second gesture during a search begun in that stop be ignored", function(w)
		w.search()
		w.dispatched()
		w.timers[1].on_stop = function()
			w.timers[1].on_stop = nil
			helpers.assert_true(w.pause())
			helpers.assert_true(w.resume())
			helpers.assert_eq(w.search(), true)
		end
		w.complete("failed", w.tx)
		helpers.assert_nil(w.search())
		w.expect_log("debug", "ignored while another capture owns the clipboard")
		w.deliver()
		w.fire()
		helpers.assert_eq(#w.urls, 1)
		w.expect_restored()
	end)
end)

helpers.describe("odd steps around a search", function()
	it("do not take a queue that is no function", function(w)
		w.copied()
		local asked = 0
		w.input.defer_after_callback = setmetatable({}, { __call = function() asked = asked + 1; return true end })
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		helpers.assert_eq(asked, 0)
		w.expect_log("error", "restore retry could not be armed")
	end)

	it("wait once for a copy sent as soon as it is followed", function(w)
		w.input.on_dispatched = function(tx, callback) callback(tx, {}, "dispatched") end
		helpers.assert_eq(w.search(), true)
		helpers.assert_eq(#w.timers, 1)
	end)

	it("pause only the feature that is named", function(w)
		helpers.assert_eq(w.search(), true)
		w.pause("mutated")
		helpers.assert_eq({ w.writes, #w.armed() }, { 0, 1 })
		w.deliver()
		w.fire()
		helpers.assert_eq(#w.urls, 1)
	end)
end)

helpers.describe("a settled search is forgotten", function()
	--- Requires that the module holds a value no more.
	local function assert_forgotten(w, held)
		w.tx, w.timers, w.calls.keys = nil, {}, {}
		collectgarbage()
		collectgarbage()
		helpers.assert_nil(held.value)
	end

	it("with its transaction, after a pause", function(w)
		local held = setmetatable({}, { __mode = "v" })
		w.search()
		held.value = w.tx
		helpers.assert_true(w.pause())
		assert_forgotten(w, held)
	end)

	it("with the receipt of its result", function(w)
		local held = setmetatable({}, { __mode = "v" })
		local clipboard = package.loaded["clipboard.adapters.clipboard"]
		local restore = clipboard.restore
		clipboard.restore = function(data, receipt)
			held.value = receipt
			return restore(data, receipt)
		end
		w.copied()
		w.fire()
		helpers.assert_eq(#w.urls, 1)
		clipboard.restore = restore
		assert_forgotten(w, held)
	end)
end)

helpers.describe("a search started from the report of a failed one", function()
	it("keeps its timer when the failure came as the copy was sealed", function(w)
		w.on.seal = function() w.complete("failed") end
		w.when_logged("copy transaction failed", function() helpers.assert_eq(w.search(), true) end)
		helpers.assert_eq(w.search(), false)
		helpers.assert_eq(#w.armed(), 1)
		w.deliver()
		w.fire()
		helpers.assert_eq(#w.urls, 1)
		w.expect_restored()
	end)
end)
