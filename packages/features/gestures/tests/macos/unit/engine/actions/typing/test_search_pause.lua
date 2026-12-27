--- tests/unit/gestures/engine/actions/typing/test_search_pause.lua

--- ==============================================================================
--- MODULE: Web Search Pause
--- DESCRIPTION:
--- A pause at any step of a search opens no page and gives the user's clipboard
--- back: at once, when the step in progress returns, or when the queued copy has
--- been given up. The pause of the other feature changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

local GESTURES, SHORTCUTS = World.GESTURES, World.SHORTCUTS

--- Requires that the search never read the selection nor opened a page.
local function expect_unread(w)
	helpers.assert_eq({ w.reads, #w.urls }, { 0, 0 })
end

helpers.describe("a pause while the copy waits in the queue", function()
	for _, case in ipairs({
		{ World.BINDING, GESTURES, SHORTCUTS }, { World.SHORTCUT, SHORTCUTS, GESTURES },
	}) do
		it("gives the copy up and the clipboard back, for " .. case[2], function(w)
			w.search(case[1])
			local timer = w.armed()[1]
			helpers.assert_true(w.pause(case[3]))
			helpers.assert_eq({ w.writes, timer.stops, w.tx.cancels }, { 0, 0, 0 }, "not its pause")
			helpers.assert_true(w.pause(case[2]))
			helpers.assert_eq({ w.writes, timer.stops, w.tx.cancels }, { 1, 1, 1 })
			w.expect_silent()
			w.expect_restored()
			helpers.assert_true(w.pause(case[2]))
			helpers.assert_eq({ w.writes, timer.stops }, { 1, 1 }, "a settled search is left alone")
			timer.callback()
			expect_unread(w)
			for _, parent in ipairs({ case[2], case[3] }) do helpers.assert_true(w.resume(parent)) end
			w.expect_healthy()
		end)
	end

	it("waits until the queue has let it go", function(w)
		w.cancel_settles = false
		w.search()
		helpers.assert_eq(w.pause(), false)
		helpers.assert_eq({ w.writes, w.tx.cancels }, { 0, 1 }, "the copy could still land")
		w.expect_log("error", "cleanup refused; clipboard owner retained: search transaction retirement pending")
		w.complete("cancelled")
		w.expect_restored()
		w.expect_log("error", "copy transaction failed", 0)
		helpers.assert_true(w.pause())
		expect_unread(w)
	end)

	it("plans to give the clipboard back when the queue lets go and it is refused", function(w)
		w.cancel_settles = false
		w.search()
		w.refuse_timer("nil")
		w.pause()
		w.refuse_writes("false")
		w.complete("cancelled")
		helpers.assert_eq(#w.timers, 3)
		w.refuse_writes(nil)
		w.fire(w.timers[3])
		w.expect_restored()
	end)
end)

helpers.describe("a pause while a step of the search runs", function()
	for _, case in ipairs({
		{ step = "clear", context = "superseded after clipboard clear", keys = 0 },
		{ step = "emit", context = "superseded after capture timer acquisition", keys = 1 },
	}) do
		it("is settled when the " .. case.step .. " returns", function(w)
			local paused
			w.on[case.step] = function() paused = w.pause() end
			helpers.assert_eq(w.search(), false)
			helpers.assert_eq(paused, false, "the clipboard is in use")
			w.expect_log("error", "", 1)
			w.expect_log("error", "cleanup deferred until the active clipboard boundary returns")
			helpers.assert_eq({ #w.calls.keys, w.writes }, { case.keys, 1 })
			expect_unread(w)
			w.expect_restored()
			helpers.assert_true(w.resume())
			w.expect_healthy()
		end)

		it("stops the search during the " .. case.step .. " even before its cleanup", function(w)
			w.on[case.step] = function() w.close_admission() end
			helpers.assert_eq(w.search(), false)
			helpers.assert_eq({ #w.calls.keys, w.writes }, { case.keys, 1 })
			w.expect_silent()
			w.expect_restored()
			w.close_admission(false)
			w.expect_healthy()
		end)

		for _, then_ in ipairs({ "retry", "next search" }) do
			it("keeps the clipboard for the " .. then_ .. " when the " .. case.step .. " leaves it unwritable", function(w)
				w.on[case.step] = function() w.close_admission() end
				w.refuse_writes("false")
				helpers.assert_eq(w.search(), false)
				w.expect_log("error", case.context .. "; clipboard owner retained: clipboard restore returned false")
				helpers.assert_eq(#w.armed(), 1, "only the new attempt is planned")
				w.refuse_writes(nil)
				w.close_admission(false)
				if then_ == "retry" then w.fire(); w.expect_restored() end
				w.expect_healthy()
			end)
		end
	end
end)

helpers.describe("a pause between two steps of the search", function()
	it("sends no copy when it comes with the settling timer", function(w)
		w.during_timer(function() helpers.assert_true(w.pause()) end)
		helpers.assert_nil(w.search())
		helpers.assert_eq({ #w.calls.keys, w.writes, w.timers[1].stops }, { 0, 1, 1 })
		w.expect_log("error", "copy transaction failed", 0)
		w.expect_log("error", "capture timer was refused: nil (restore=capture superseded before timer commit)")
		w.expect_restored()
	end)

	it("sends no copy when the feature closes with the settling timer", function(w)
		w.during_timer(function() w.close_admission() end)
		helpers.assert_nil(w.search())
		helpers.assert_eq(#w.calls.keys, 0)
		w.expect_log("error", "failed: search capture superseded during timer acquisition (restore=nil)")
		w.expect_restored()
	end)

	it("is refused while the clipboard is given back", function(w)
		for _ = 1, 2 do
			w.copied()
			local paused
			w.on.write = function() paused = w.pause() end
			local opened = #w.urls
			w.fire()
			helpers.assert_eq({ paused, #w.urls }, { false, opened })
			w.expect_restored()
			helpers.assert_true(w.resume())
		end
		w.expect_log("error", "cleanup deferred", 2)
	end)
end)

helpers.describe("a pause while the search saves the clipboard", function()
	it("leaves it untouched and says nothing", function(w)
		w.on.snapshot = function()
			w.close_admission()
			w.at_count(2, function() w.copy("NEWER") end)
		end
		helpers.assert_eq(w.search(), false)
		w.expect_silent()
		helpers.assert_eq({ w.clears, #w.calls.keys }, { 0, 0 })
	end)

	it("leaves it untouched at the last check too", function(w)
		w.at_count(3, function() w.close_admission() end)
		helpers.assert_eq(w.search(), false)
		helpers.assert_eq({ w.clears, w.writes }, { 0, 0 })
		w.expect_silent()
	end)
end)

helpers.describe("a pause after the copy", function()
	it("gives the clipboard back without reading the selection", function(w)
		w.copied()
		local timer = w.armed()[1]
		helpers.assert_true(w.pause())
		w.expect_restored()
		timer.callback()
		expect_unread(w)
		w.expect_silent()
	end)

	it("closes the reading before its cleanup", function(w)
		w.copied()
		w.close_admission()
		w.fire()
		expect_unread(w)
		w.expect_silent()
		helpers.assert_eq(w.pause(), true)
		w.expect_restored()
	end)

	it("closes the reading up to its last moment", function(w)
		w.copied()
		w.on.clock = function() w.close_admission() end
		w.fire()
		expect_unread(w)
		w.pause()
		w.expect_restored()
	end)

	it("closes the wait for a copy that leaves late", function(w)
		w.search()
		w.fire()
		w.close_admission()
		w.deliver()
		helpers.assert_eq({ #w.armed(), w.writes }, { 0, 0 })
		w.expect_silent()
		w.pause()
		w.expect_restored()
		expect_unread(w)
	end)

	for _, step in ipairs({ "read", "write" }) do
		it("opens no page when it comes during the " .. step, function(w)
			w.copied()
			w.on[step] = function() w.close_admission() end
			w.fire()
			helpers.assert_eq(w.urls, {})
			w.pause()
			w.expect_restored()
			helpers.assert_eq(w.writes, 1)
		end)
	end
end)

helpers.describe("a pause that meets a refused clipboard", function()
	it("opens no page when it comes with the plan of a new attempt", function(w)
		w.copied()
		w.refuse_writes("false")
		w.during_timer(function()
			w.refuse_writes(nil)
			helpers.assert_true(w.pause())
			helpers.assert_true(w.resume())
		end)
		w.fire()
		helpers.assert_eq(w.urls, {}, "the page of a paused search is not opened after the resume")
		helpers.assert_eq(w.board, w.original)
	end)

	it("plans to give the clipboard back when that is refused", function(w)
		w.copied()
		w.refuse_writes("throw")
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "cleanup refused; clipboard owner retained: ")
		w.expect_log("error", "WRITE_RAISED")
		helpers.assert_eq(#w.timers, 2)
		w.refuse_writes(nil)
		w.fire(w.timers[2])
		w.expect_restored()
		helpers.assert_true(w.pause())
	end)

	it("says why an empty clipboard could not be emptied again", function(w)
		w.board, w.original = {}, {}
		w.copied()
		w.on.clear = function() error("CLEAR_RAISED") end
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "CLEAR_RAISED")
		helpers.assert_eq(w.writes, 0)
		helpers.assert_true(w.pause())
		w.expect_restored()
	end)
end)
