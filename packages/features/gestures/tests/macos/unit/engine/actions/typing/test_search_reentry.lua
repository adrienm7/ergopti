--- tests/unit/gestures/engine/actions/typing/test_search_reentry.lua

--- ==============================================================================
--- MODULE: Web Search Met by Another One
--- DESCRIPTION:
--- A pause, a resume or another search that runs inside a question or a native
--- call of a search: the search that ended opens nothing and says why, and the
--- clipboard the next one saved is still given back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

local AFTER_READING = 2
-- The last reading of the clipboard generation before a search takes it over.
local BEFORE_TAKING = 3
-- The copy leaves the queue this long after the gesture, in nanoseconds.
local COPY_LATE_NS = 100000000

--- Runs a step inside the next question about the pause of a feature, which is
--- answered afterwards.
local function at_question(w, step)
	local ask = w.aux.is_paused
	w.aux.is_paused = function(parent)
		w.aux.is_paused = ask
		local answer = step()
		if answer ~= nil then return answer end
		return ask(parent)
	end
end

local function pause_and_resume(w)
	helpers.assert_true(w.pause())
	helpers.assert_true(w.resume())
end

--- Ends a search by a pause and a resume at its last look before the restore.
local function end_after_reading(w)
	w.copied()
	w.at_count(AFTER_READING, function() at_question(w, function() pause_and_resume(w) end) end)
	w.fire()
end

helpers.describe("a search ended inside its last question", function()
	it("opens no page and says that it is stale", function(w)
		end_after_reading(w)
		helpers.assert_eq(w.urls, {})
		w.expect_log("error", "restore refused; ownership retained: stale search generation")
		helpers.assert_eq(w.board, w.original)
	end)

	it("does not cost the next search the clipboard it saved", function(w)
		end_after_reading(w)
		w.copy("NEWER")
		w.original = w.board
		helpers.assert_eq(w.search(), true)
		helpers.assert_true(w.pause())
		w.expect_log("info", "ownership changed", 0)
		w.expect_restored()
	end)

	it("lets a second gesture during the next search be ignored", function(w)
		end_after_reading(w)
		w.expect_healthy()
	end)
end)

helpers.describe("a search ended just after it emptied the clipboard", function()
	it("says nothing when the pause gave the clipboard back", function(w)
		w.on.clear = function() at_question(w, function() helpers.assert_true(w.pause()) end) end
		helpers.assert_eq(w.search(), false)
		w.expect_silent()
		w.expect_restored()
	end)

	it("leaves the search that replaced it", function(w)
		w.on.clear = function()
			at_question(w, function()
				pause_and_resume(w)
				helpers.assert_eq(w.search(), true)
				return true
			end)
		end
		helpers.assert_eq(w.search(), false)
		w.expect_silent()
		w.deliver()
		w.fire()
		helpers.assert_eq(#w.urls, 1)
		w.expect_restored()
	end)
end)

helpers.describe("a search started inside the pause of the previous one", function()
	--- Pauses while the click cleanup resumes the feature and starts a search
	--- whose clipboard cannot be given back. The timer owner then refuses to be
	--- paused, so the feature is still open.
	local function pause_over_new_search(w)
		local click = package.loaded["gestures.engine.actions_click"]
		local release = click.force_cleanup
		click.force_cleanup = function(...)
			click.force_cleanup = release
			helpers.assert_true(w.resume())
			w.aux.pause = function() return false end
			w.copied()
			w.refuse_writes("false")
			return release(...)
		end
		helpers.assert_eq(w.pause(), false)
	end

	it("opens no page although the feature is open", function(w)
		pause_over_new_search(w)
		w.fire(w.timers[1])
		helpers.assert_eq({ w.reads, #w.urls }, { 0, 0 })
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
	end)

	it("lets the next gesture give the clipboard back", function(w)
		pause_over_new_search(w)
		helpers.assert_nil(w.search())
		w.expect_log("error", "refused while clipboard recovery is pending")
		w.expect_log("debug", "ignored while another capture", 0)
		w.refuse_writes(nil)
		w.expect_healthy()
	end)
end)

helpers.describe("a gesture that meets a clipboard being given back", function()
	it("inside the end of the copy waits for the clipboard", function(w)
		w.refuse_timer("nil")
		w.refuse_writes("false")
		local refused, ignored
		w.input.cancel = function(tx)
			w.complete("cancelled", tx)
			w.fire()
			w.search()
			refused = w.logged("error", "refused while clipboard recovery is pending")
			ignored = w.logged("debug", "ignored while another capture")
		end
		helpers.assert_nil(w.search())
		helpers.assert_eq({ refused, ignored }, { 1, 0 })
		w.refuse_writes(nil)
		w.expect_healthy()
	end)

	it("after a refused start that had read nothing gives it back", function(w)
		w.on.seal = function()
			w.deliver()
			w.on.clock = function() w.close_admission() end
			w.seal_refused = true
			w.fire()
			w.refuse_writes("false")
		end
		helpers.assert_nil(w.search())
		w.expect_log("error", "capture timer was refused")
		w.close_admission(false)
		w.seal_refused = nil
		w.search()
		w.expect_log("error", "refused while clipboard recovery is pending")
		w.refuse_writes(nil)
		w.expect_healthy()
	end)

	it("is not stopped by the entry of its own family", function(w)
		package.loaded["clipboard.borrowers"].register("search", function() return true end)
		helpers.assert_eq(w.search(), true)
	end)
end)

helpers.describe("a copy whose end is told twice", function()
	it("writes the clipboard no more once its result was read", function(w)
		-- A report that raises while the search waits once more leaves it in
		-- recovery, with its timer armed and its copy not ended yet.
		helpers.assert_eq(w.search(), true)
		w.now = COPY_LATE_NS
		w.dispatched()
		w.during_timer(function()
			at_question(w, function() error("QUESTION_RAISED") end)
			w.when_logged("Auxiliary admission query failed", function() error("LOG_RAISED") end)
		end)
		w.fire()
		w.expect_log("error", "search_web capture callback failed: ")
		w.cancel_settles = false
		local capture = w.armed()[1]
		w.refuse_writes("false")
		w.search()
		w.complete("cancelled")
		w.fire(capture)
		local writes = w.writes
		w.complete("cancelled")
		helpers.assert_eq(w.writes, writes)
		w.refuse_writes(nil)
		helpers.assert_true(w.pause())
	end)
end)

helpers.describe("a search of the other feature begun over one that is still held", function()
	--- Starts a shortcut search; the step runs inside its last question.
	local function search_over(w, step)
		w.at_count(BEFORE_TAKING, function() at_question(w, step) end)
		return w.search(World.SHORTCUT)
	end

	it("is not ended by the late attempt of the older one", function(w)
		local started = search_over(w, function()
			w.copied()
			w.defer_mode = "accept"
			w.refuse_writes("false")
			w.refuse_timer("nil")
			w.fire()
			w.refuse_writes(nil)
			return false
		end)
		helpers.assert_eq({ started, #w.deferrals, #w.urls }, { true, 1, 1 })
		w.deliver()
		w.deferrals[1].run()
		w.fire()
		helpers.assert_eq(#w.urls, 2)
		w.expect_restored()
	end)

	it("is not ended by the pause the older one met", function(w)
		local started = search_over(w, function()
			w.on.clear = function() w.pause() end
			w.refuse_writes("false")
			w.search()
			w.refuse_writes(nil)
			return false
		end)
		helpers.assert_eq(started, true)
		w.deliver()
		w.fire(w.timers[#w.timers])
		helpers.assert_eq(#w.urls, 1)
		helpers.assert_eq(w.board, w.original)
	end)
end)
