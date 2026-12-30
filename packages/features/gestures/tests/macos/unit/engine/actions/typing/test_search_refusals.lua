--- tests/unit/gestures/engine/actions/typing/test_search_refusals.lua

--- ==============================================================================
--- MODULE: Web Search Refusals
--- DESCRIPTION:
--- A search one of whose steps is refused opens no page, says which step and
--- why, and gives the user's clipboard back at once, or as soon as it can.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

--- Starts a search and lets its copy fail with the settling timer still armed.
local function fail_copy(w)
	helpers.assert_eq(w.search(), true)
	w.dispatched()
	w.complete("failed")
end

--- Each step before the copy: how it is refused, and what the log says of it.
--- `answer` is what the handler returns; `lines` the exact words logged.
local STARTS = {
	{ "the clipboard cannot be emptied", place = function(w) w.on.clear = function() error("CLEAR_RAISED") end end,
		lines = { "search_web clipboard clear failed: ", "CLEAR_RAISED" }, keys = 0 },
	{ "no timer is created", place = function(w) w.refuse_timer("nil") end, keys = 0,
		lines = { "copy transaction failed: hs.timer.doAfter returned no handle (restore=nil)",
			"capture timer was refused: nil (restore=capture superseded before timer commit)" } },
	{ "the timer is refused", place = function(w) w.refuse_timer("false") end, keys = 0,
		lines = { "copy transaction failed: hs.timer.doAfter returned no handle (restore=nil)" } },
	{ "creating the timer raises", place = function(w) w.refuse_timer("throw") end, keys = 0,
		lines = { "copy transaction failed: ", "TIMER_RAISED" } },
	{ "the timer fires while it is created", keys = 0,
		place = function(w) w.during_timer(function(timer) timer.callback() end) end,
		lines = { "copy transaction failed: timer fired during installation (restore=nil)" } },
	{ "the broker opens no transaction", place = function(w) w.on.begin = function() error("BEGIN_RAISED") end end,
		keys = 0, lines = { "copy transaction failed: ", "capture timer was refused: " }, raised = "BEGIN_RAISED" },
	{ "the copy is refused", place = function(w) w.emit_mode = "false" end, keys = 1,
		lines = { "copy transaction failed: ", "capture timer was refused: " },
		raised = "search copy shortcut admission refused: false" },
	{ "sending the copy raises", place = function(w) w.emit_mode = "throw" end, keys = 1,
		lines = { "copy transaction failed: ", "capture timer was refused: " }, raised = "EMIT_RAISED" },
	{ "the transaction cannot be closed", place = function(w) w.seal_refused = true end,
		keys = 1, lines = { "copy transaction failed: ", "capture timer was refused: " },
		raised = "search copy transaction seal refused" },
}

helpers.describe("a search that cannot start", function()
	for _, case in ipairs(STARTS) do
		it("gives the clipboard back at once when " .. case[1], function(w)
			case.place(w)
			helpers.assert_nil(w.search())
			for _, line in ipairs(case.lines) do w.expect_log("error", line) end
			if case.raised then w.expect_log("error", case.raised, 2) end
			helpers.assert_eq({ #w.calls.keys, w.reads, #w.urls, w.writes }, { case.keys, 0, 0, 1 })
			w.expect_restored()
			w.emit_mode, w.seal_refused = nil, nil
			w.expect_healthy()
		end)

		it("keeps the clipboard to give back when " .. case[1] .. " and it cannot be written", function(w)
			case.place(w)
			w.refuse_writes("false")
			helpers.assert_nil(w.search())
			helpers.assert_eq(#w.armed(), 1, "one new attempt is planned")
			helpers.assert_eq(w.armed()[1].delay, World.SETTLE)
			w.refuse_writes(nil)
			w.fire()
			w.expect_restored()
			w.emit_mode, w.seal_refused = nil, nil
			w.expect_healthy()
		end)

		it("gives it back first at the next search when " .. case[1], function(w)
			case.place(w)
			w.refuse_writes("false")
			w.search()
			w.refuse_writes(nil)
			w.emit_mode, w.seal_refused = nil, nil
			w.expect_healthy()
		end)
	end

	it("waits for a refused copy that is still in the queue", function(w)
		w.emit_mode, w.cancel_settles = "false", false
		w.search()
		helpers.assert_true(w.tx.cancels > 0)
		helpers.assert_eq(w.writes, 0, "the copy may still come")
		w.expect_log("error", "(restore=search transaction retirement pending)", 2)
		w.complete("cancelled")
		w.expect_restored()
	end)

	it("tries again before it returns, whichever attempt is accepted", function(w)
		w.refuse_timer("nil")
		w.refuse_writes("false")
		local attempts = 0
		local function accept_third()
			attempts = attempts + 1
			if attempts == 3 then w.refuse_writes(nil) else w.on.write = accept_third end
		end
		w.on.write = accept_third
		w.search()
		helpers.assert_eq(w.writes, 3)
		w.expect_restored()
	end)

	it("plans the attempt again when the first plans were refused", function(w)
		for _ = 1, 3 do w.refuse_timer("nil") end
		w.refuse_writes("false")
		w.search()
		helpers.assert_eq(#w.armed(), 1)
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
	end)
end)

helpers.describe("a search whose clipboard cannot be saved", function()
	it("does not touch it", function(w)
		w.hs.pasteboard.allContentTypes = function() return { { "a" }, { "b" } } end
		helpers.assert_eq(w.search(), false)
		w.expect_log("error", "search_web clipboard snapshot failed")
		helpers.assert_eq({ w.clears, #w.calls.keys }, { 0, 0 })
		helpers.assert_eq(w.board, w.original)
	end)

	it("does not touch it when saving raises", function(w)
		require("clipboard.adapters.clipboard").save = function() error("SAVE_RAISED") end
		helpers.assert_eq(w.search(), false)
		w.expect_log("error", "search_web clipboard snapshot failed")
		helpers.assert_eq(w.clears, 0)
	end)

	it("says that the user copied meanwhile", function(w)
		w.at_count(3, function() w.copy("NEWER") end)
		helpers.assert_eq(w.search(), false)
		w.expect_log("error", "search_web clipboard changed before capture")
		helpers.assert_eq({ w.text(), w.clears }, { "NEWER", 0 })
	end)
end)

helpers.describe("a copy that fails after the search started", function()
	it("gives the clipboard back and names the state", function(w)
		fail_copy(w)
		w.expect_log("error", "copy transaction failed: failed (restore=nil)")
		helpers.assert_eq({ w.reads, #w.urls }, { 0, 0 })
		w.expect_restored()
		w.expect_healthy()
	end)

	it("leaves only the attempt to give it back when that is refused", function(w)
		w.refuse_writes("false")
		fail_copy(w)
		w.expect_log("error", "copy transaction failed: failed (restore=clipboard restore returned false)")
		helpers.assert_eq(#w.armed(), 1)
		helpers.assert_true(w.armed()[1] ~= w.timers[1], "the settling timer is stopped")
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
		w.expect_healthy()
	end)

	it("lets the next search give it back first", function(w)
		w.refuse_writes("false")
		fail_copy(w)
		w.refuse_writes(nil)
		w.expect_healthy()
	end)

	it("gives it back when the settling time cannot be waited again", function(w)
		w.search()
		w.fire()
		w.refuse_timer("nil")
		w.dispatched()
		w.expect_log("error", "copy transaction failed: hs.timer.doAfter returned no handle")
		w.expect_restored()
		w.expect_healthy()
	end)

	it("during its own sending is settled once the sending returns", function(w)
		w.on.emit = function() w.complete("failed") end
		helpers.assert_eq(w.search(), false)
		w.expect_log("error", "copy transaction failed: failed (restore=search clipboard boundary is active)")
		w.expect_restored()
		w.expect_healthy()
	end)

	it("at the end of its sending is settled once", function(w)
		w.on.seal = function() w.complete("failed") end
		helpers.assert_eq(w.search(), false)
		w.expect_log("error", "", 1)
		helpers.assert_eq(w.writes, 1)
		w.expect_restored()
	end)
end)

helpers.describe("a selection that cannot be read", function()
	for name, case in pairs({
		["is empty"] = { read = function() return "" end, reason = "produced no text: ." },
		["is no text"] = { read = function() return 12 end, reason = "produced no text: 12" },
		["raises"] = { read = function() error("READ_RAISED") end, reason = "READ_RAISED" },
	}) do
		it("opens no page and gives the clipboard back when it " .. name, function(w)
			w.copied()
			w.on.read = case.read
			w.fire()
			helpers.assert_eq(w.urls, {})
			w.expect_log("error", "search_web selection copy produced no text: ")
			w.expect_log("error", case.reason)
			w.expect_restored()
			w.expect_healthy()
		end)
	end

	it("opens no page when nothing was selected", function(w)
		w.copied()
		w.hs.pasteboard.getContents = function() return nil end
		w.fire()
		helpers.assert_eq(w.urls, {})
		w.expect_log("error", "produced no text: nil")
		w.expect_restored()
	end)

	it("lets a second gesture during the next search be ignored when the report raised", function(w)
		w.copied()
		w.on.read = function() return "" end
		w.when_logged("produced no text", function() error("LOG_RAISED") end)
		w.fire()
		w.expect_log("error", "search_web capture callback failed: ")
		w.expect_restored()
		w.expect_healthy()
	end)

	it("says that the clock failed, and recovers at the next search", function(w)
		w.copied()
		w.on.clock = function() error("CLOCK_RAISED") end
		w.fire()
		w.expect_log("error", "search_web capture callback failed: ")
		w.expect_log("error", "CLOCK_RAISED")
		helpers.assert_eq(w.urls, {})
		w.expect_healthy()
	end)
end)
