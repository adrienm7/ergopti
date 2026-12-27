--- tests/unit/gestures/engine/actions/typing/test_search_retry.lua

--- ==============================================================================
--- MODULE: Web Search Clipboard Retry
--- DESCRIPTION:
--- When macOS refuses to take the user's clipboard back after a search, exactly
--- one further attempt is always planned, until it succeeds; a late or refused
--- attempt never touches the clipboard of a later search.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

--- Completes a search whose clipboard cannot be given back.
local function refused_restore(w, mode)
	w.copied()
	w.refuse_writes(mode or "false")
	w.fire()
end

helpers.describe("a clipboard refused after the search", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		it("is retried until it is accepted (" .. mode .. ")", function(w)
			refused_restore(w, mode)
			helpers.assert_eq(#w.urls, 1, "the page still opens")
			w.expect_log("error", "restore refused; ownership retained: search clipboard restoration refused")
			for attempt = 1, 2 do
				helpers.assert_eq(w.armed()[1].delay, World.SETTLE)
				w.fire()
				w.expect_log("error", "clipboard restore retry refused: search clipboard restoration refused", attempt)
			end
			w.refuse_writes(nil)
			w.fire()
			w.expect_restored()
			w.expect_healthy()
		end)
	end

	it("refuses another search until it is given back", function(w)
		refused_restore(w)
		local planned = w.armed()[1]
		helpers.assert_nil(w.search())
		w.expect_log("error", "refused while clipboard recovery is pending: search clipboard restoration refused")
		helpers.assert_eq({ #w.calls.keys, #w.timers, planned.stops }, { 1, 2, 0 }, "the same attempt stays planned")
		w.refuse_writes(nil)
		w.expect_healthy()
	end)

	it("lets the next search give it back after a refused attempt", function(w)
		refused_restore(w)
		w.fire()
		w.refuse_writes(nil)
		w.expect_healthy()
	end)

	it("does not ask the input queue when a timer is planned", function(w)
		w.defer_mode = "accept"
		refused_restore(w)
		helpers.assert_eq({ #w.deferrals, #w.armed() }, { 0, 1 })
	end)

	it("logs an attempt whose own report raises", function(w)
		refused_restore(w)
		w.when_logged("restore retry refused", function() error("LOG_RAISED") end)
		w.fire()
		w.expect_log("error", "search_web restore retry callback failed: ")
		w.expect_log("error", "LOG_RAISED")
	end)
end)

helpers.describe("a retry macOS gives no timer for", function()
	it("goes through the input queue, once at a time", function(w)
		w.copied()
		w.defer_mode = "accept"
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		helpers.assert_eq({ #w.deferrals, #w.armed() }, { 1, 0 })
		helpers.assert_eq(w.deferrals[1].label, "search_web clipboard restore recovery")
		w.search()
		helpers.assert_eq({ #w.deferrals, #w.armed() }, { 1, 0 }, "one attempt is enough")
		w.refuse_timer("nil")
		w.deferrals[1].run()
		helpers.assert_eq({ #w.deferrals, #w.armed() }, { 2, 0 }, "a refused attempt plans the next")
		w.expect_log("error", "could not be armed", 0)
		w.refuse_writes(nil)
		w.deferrals[2].run()
		w.expect_restored()
		w.expect_healthy()
	end)

	for _, mode in ipairs({ "false", "nil", "throw" }) do
		it("nor a place in the queue (" .. mode .. ") is said, and planned at the next gesture", function(w)
			w.copied()
			w.defer_mode = mode
			w.refuse_writes("false")
			w.refuse_timer("nil")
			w.fire()
			w.expect_log("error", "restore retry could not be armed: hs.timer.doAfter returned no handle")
			helpers.assert_eq(#w.armed(), 0)
			w.search()
			w.refuse_writes(nil)
			w.fire()
			w.expect_restored()
		end)
	end
end)

helpers.describe("a retry that comes at the wrong moment", function()
	it("does not count an attempt the queue ran on the spot", function(w)
		w.copied()
		w.input.defer_after_callback = function(_, run) run(); return true end
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		helpers.assert_eq(w.writes, 1)
		w.expect_log("error", "could not be armed")
		w.search()
		helpers.assert_eq(#w.armed(), 1)
	end)

	it("does not count a timer that fired while it was created", function(w)
		w.copied()
		w.defer_mode = "accept"
		w.refuse_writes("false")
		w.during_timer(function(timer) timer.callback() end)
		w.fire()
		helpers.assert_eq({ w.writes, w.timers[2].stops, #w.deferrals }, { 1, 1, 1 })
		w.deferrals[1].run()
		helpers.assert_eq(#w.armed(), 1)
	end)

	it("names its timer when that one fired at once and cannot be stopped", function(w)
		w.copied()
		w.refuse_writes("false")
		w.during_timer(function(timer) timer.callback(); w.stop_mode = "false" end)
		w.fire()
		w.expect_log("error", "search_web restore timer stop refused")
	end)

	it("is put off when it meets the attempt in progress", function(w)
		w.copied()
		w.defer_mode = "accept"
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		w.refuse_writes(nil)
		w.on.write = function() w.deferrals[1].run() end
		helpers.assert_true(w.pause())
		w.expect_log("error", "restore retry refused: search clipboard boundary is active")
		helpers.assert_eq(w.writes, 2)
		w.expect_restored()
	end)

	it("ignores the timer that macOS refused and fires all the same", function(w)
		w.copied()
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		w.refuse_writes(nil)
		w.timers[2].callback()
		helpers.assert_eq(w.writes, 1)
	end)

	it("logs a queued attempt whose own report raises", function(w)
		w.copied()
		w.defer_mode = "accept"
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		w.when_logged("restore retry refused", function() error("LOG_RAISED") end)
		w.deferrals[1].run()
		w.expect_log("error", "search_web deferred restore callback failed: ")
		w.expect_log("error", "LOG_RAISED")
	end)
end)

helpers.describe("an attempt left in the queue", function()
	--- Leaves one queued attempt behind a clipboard given back by a pause.
	local function leave_attempt(w)
		w.copied()
		w.defer_mode = "accept"
		w.refuse_writes("false")
		w.refuse_timer("nil")
		w.fire()
		w.refuse_writes(nil)
		helpers.assert_true(w.resume())
		w.expect_restored()
		w.log = {}
	end

	it("does nothing once the clipboard is given back", function(w)
		leave_attempt(w)
		w.copy("NEWER")
		w.deferrals[1].run()
		helpers.assert_eq({ w.text(), w.writes, w.clears, #w.armed() }, { "NEWER", 2, 1, 0 })
		w.expect_silent()
	end)

	it("does not disturb the search that follows", function(w)
		leave_attempt(w)
		w.copied()
		w.deferrals[1].run()
		helpers.assert_eq({ w.text(), w.writes }, { w.selection, 2 })
		helpers.assert_nil(w.search())
		w.expect_log("debug", "ignored while another capture owns the clipboard")
		w.fire()
		helpers.assert_eq(#w.urls, 2)
		w.expect_restored()
	end)

	it("does not stand for the attempt a later search needs", function(w)
		leave_attempt(w)
		refused_restore(w)
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
	end)
end)

helpers.describe("a search timer that cannot be stopped", function()
	for mode, reason in pairs({ ["false"] = "retained: false", ["nil"] = "retained: nil", throw = "STOP_RAISED" }) do
		it("keeps the pause pending until it can (" .. mode .. ")", function(w)
			w.copied()
			w.stop_mode = mode
			helpers.assert_eq(w.pause(), false)
			w.expect_log("error", "search_web capture timer stop refused; exact handle retained: ")
			w.expect_log("error", "exact handle " .. (mode == "throw" and "retained: " or reason))
			if mode == "throw" then w.expect_log("error", reason) end
			w.expect_log("error", "clipboard owner retained: search timer cleanup pending")
			helpers.assert_eq(w.board, w.original)
			w.stop_mode = nil
			helpers.assert_true(w.pause())
			w.expect_restored()
		end)
	end

	for name, handle in pairs({
		["has no stop"] = {},
		["cannot be asked"] = setmetatable({}, { __index = function() error("INDEX_RAISED") end }),
	}) do
		it("is named when it " .. name, function(w)
			w.timer_plans[1] = function() return handle end
			w.copied()
			helpers.assert_eq(w.pause(), false)
			w.expect_log("error", "search_web capture timer has no readable stop method")
			w.expect_log("error", "stop refused", 0)
		end)
	end

	it("is named when it is the one of the new attempt", function(w)
		refused_restore(w)
		w.refuse_writes(nil)
		w.stop_mode = "false"
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "search_web restore timer stop refused")
		w.stop_mode = nil
		helpers.assert_true(w.pause())
		w.expect_restored()
	end)

	it("is not stopped again after it has fired", function(w)
		w.copied()
		w.stop_mode = "false"
		w.fire()
		helpers.assert_eq(w.timers[1].stops, 0)
		w.expect_silent()
		w.expect_restored()
	end)
end)

helpers.describe("a search timer left over by a pause", function()
	for slot, prepare in pairs({
		capture = function() end,
		restore = function(w) w.copied(); w.refuse_writes("false") end,
	}) do
		it("keeps a later pause pending when it was created during one, for the " .. slot, function(w)
			prepare(w)
			w.during_timer(function()
				w.refuse_writes(nil)
				helpers.assert_true(w.pause())
				w.stop_mode = "false"
			end)
			if slot == "capture" then w.search() else w.fire() end
			w.log = {}
			helpers.assert_eq(w.pause(), false)
			w.expect_log("error", "search_web " .. slot .. " timer stop refused")
			w.stop_mode = nil
			helpers.assert_true(w.pause())
			w.expect_restored()
		end)
	end

	it("refuses the next search, which gives the clipboard back", function(w)
		w.during_timer(function()
			helpers.assert_true(w.pause())
			helpers.assert_true(w.resume())
			w.stop_mode = "false"
		end)
		w.search()
		w.log = {}
		helpers.assert_nil(w.search())
		w.expect_log("error", "copy transaction failed: predecessor timer cleanup pending")
		helpers.assert_eq(#w.calls.keys, 0)
		helpers.assert_eq(w.board, w.original)
		w.stop_mode = nil
		w.expect_healthy()
	end)

	it("is settled when the pause comes while it stops", function(w)
		w.search()
		w.dispatched()
		w.timers[1].on_stop = function()
			w.timers[1].on_stop = nil
			helpers.assert_true(w.pause())
		end
		w.complete("failed")
		helpers.assert_eq(w.board, w.original)
		w.expect_log("error", "no readable stop method", 0)
		w.copy("NEWER")
		for _, timer in ipairs(w.armed()) do w.fire(timer) end
		helpers.assert_eq({ w.text(), w.writes }, { "NEWER", 1 })
	end)

	it("leaves the timer of the search started while it stopped", function(w)
		w.search()
		w.dispatched()
		w.armed()[1].on_stop = function()
			w.timers[1].on_stop = nil
			helpers.assert_true(w.pause())
			helpers.assert_true(w.resume())
			helpers.assert_eq(w.search(), true)
		end
		w.complete("failed")
		w.deliver()
		w.fire(w.timers[2])
		helpers.assert_eq(#w.urls, 1)
		w.expect_restored()
	end)
end)
