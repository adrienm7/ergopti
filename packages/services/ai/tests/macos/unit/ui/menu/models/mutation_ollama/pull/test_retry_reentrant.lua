--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_retry_reentrant.lua

--- ==============================================================================
--- MODULE: Ollama Manager Re-entrant Retry Tests
--- DESCRIPTION:
--- Pins the retry of a failed download when its timer is delivered, settled or
--- asked for again from inside the step that arms or cancels it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local DAMAGED = "OLLAMA_PULL_ERROR digest_mismatch"
local DOWNLOAD = "task 'Ollama model pull'"

local with_failed = Runs.failed

--- Counts the recorded lines starting with `prefix`.
local function count(w, prefix)
	local n = 0
	for _, line in ipairs(w.log) do
		if line:find(prefix, 1, true) == 1 then n = n + 1 end
	end
	return n
end





-- ===============================
-- ===============================
-- ======= 1/ Nested Press =======
-- ===============================
-- ===============================

local function keeps_the_last_of_two_nested_timers()
	with_failed(nil, function(w)
		w.modes["timer.after"] = function(outer)
			w.modes["timer.after"] = nil
			helpers.assert_eq(w.retry(), true, "the nested press")
			return outer, true
		end
		helpers.assert_eq(w.retry(), true)
		w.settle_timer(w.timers[2])
		helpers.assert_eq(w.retry(), false, "the outer timer is still armed")
		helpers.assert_eq(#w.timers, 2)
		w.skip()
		helpers.assert_eq(w.fire(w.timers[1]), true)
		helpers.assert_eq(count(w, DOWNLOAD), 1)
	end)
end

local function keeps_a_timer_armed_while_the_refused_one_is_canceled()
	with_failed(nil, function(w)
		w.modes["timer.after"] = function(handle) return handle, false end
		w.modes["timer.cancel"] = function(handle)
			w.modes["timer.after"], w.modes["timer.cancel"] = nil, nil
			w.settle_timer(handle)
			helpers.assert_eq(w.retry(), true, "the press made during the cancellation")
			return true
		end
		helpers.assert_eq(w.retry(), false, "the refused timer")
		helpers.assert_eq(w.retry(), false, "the second timer is still armed")
		helpers.assert_eq(#w.timers, 2)
	end)
end

--- Presses Retry; a second press made while the first is being armed is delivered
--- at once, and its download is refused because Ollama is missing at that moment.
--- @param w table World.
local function deliver_nested_press(w)
	w.modes["timer.after"] = function(outer)
		w.modes["timer.after"] = nil
		local binary = w.binary
		w.binary = { err = "gone" }
		w.retry()
		w.fire(w.timers[2])
		w.binary = binary
		w.late = outer
		return outer, true
	end
end

local function downloads_once_for_two_nested_presses()
	with_failed(nil, function(w)
		deliver_nested_press(w)
		w.retry()
		helpers.assert_eq(count(w, "error: Cannot pull a model"), 1, "the nested press was served")
		w.skip()
		helpers.assert_eq(w.fire(w.timers[1]), false)
		helpers.assert_eq(count(w, DOWNLOAD), 0)
	end)
end

local function reports_no_retry_when_a_nested_press_took_it()
	local world
	local opts = { is_current = function()
		local late = world and world.late
		if late then
			world.late = nil
			world.fire(late)
		end
		return true
	end }
	with_failed({ opts = opts }, function(w)
		world = w
		deliver_nested_press(w)
		helpers.assert_eq(w.retry(), false)
		helpers.assert_eq(count(w, DOWNLOAD), 0)
	end)
end

helpers.describe("Ollama manager: nested retry presses", function()
	helpers.it("arms no third timer while the outer of two nested presses waits", keeps_the_last_of_two_nested_timers)
	helpers.it("keeps the timer armed while a refused one was being canceled",
		keeps_a_timer_armed_while_the_refused_one_is_canceled)
	helpers.it("downloads once when a nested press was already served", downloads_once_for_two_nested_presses)
	helpers.it("answers no retry when a nested press already took it", reports_no_retry_when_a_nested_press_took_it)
end)





-- ===================================
-- ===================================
-- ======= 2/ Early Settlement =======
-- ===================================
-- ===================================

local function starts_at_once_when_the_timer_fires_during_the_last_check()
	local world
	local opts = { is_current = function()
		if world and world.timer and world.timer.timer then world.fire(world.timer) end
		return true
	end }
	with_failed({ opts = opts }, function(w)
		world = w
		helpers.assert_eq(w.retry(), true)
		helpers.assert_eq(count(w, DOWNLOAD), 1)
	end)
end

local function starts_nothing_from_a_second_timer_still_being_armed()
	with_failed(nil, function(w)
		w.retry()
		w.settle_timer(w.timer)
		w.modes["timer.after"] = function(handle)
			helpers.assert_eq(handle.fn(), false, "the early delivery")
			return handle, true
		end
		w.skip()
		helpers.assert_eq(w.retry(), true)
		helpers.assert_eq(count(w, DOWNLOAD), 0)
	end)
end

local function arms_nothing_for_a_canceled_download_whose_caller_left()
	local current = true
	with_failed({ keep_running = true, opts = { is_current = function() return current end } }, function(w)
		w.window.options.on_cancel()
		w.pull_task.done(15, "", "")
		current = false
		helpers.assert_eq(w.retry(), false)
		helpers.assert_eq(#w.timers, 0)
	end)
end

--- Runs a damaged download whose automatic retry lost its timer undelivered.
--- @param callback function Receives the world with the record cleared.
local function with_lost_retry(callback)
	with_failed({ keep_running = true }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.settle_timer(w.timer)
		helpers.assert_eq(count(w, "settle pull owner"), 0, "the download still waits for its retry")
		w.skip()
		callback(w)
	end)
end

local function ends_a_download_whose_second_timer_was_refused()
	with_lost_retry(function(w)
		w.modes["timer.after"] = World.RAISE
		helpers.assert_eq(w.retry(), false)
		helpers.assert_eq(count(w, "settle pull owner: true"), 1)
	end)
end

local function joins_the_pause_of_a_lost_retry()
	with_lost_retry(function(w)
		helpers.assert_eq(w.pause(), true)
		helpers.assert_eq(count(w, "settle pull owner: true"), 1)
	end)
end

local function observes_again_a_timer_that_settled_inside_its_refused_cancellation()
	with_failed(nil, function(w)
		w.retry()
		w.modes["timer.cancel"] = function(handle)
			w.settle_timer(handle)
			return false
		end
		w.skip()
		helpers.assert_eq(w.pause(), true)
		helpers.assert_eq(count(w, "timer observed"), 1)
		helpers.assert_eq(w.timer.fn(), false)
		helpers.assert_eq(count(w, DOWNLOAD), 0)
	end)
end

helpers.describe("Ollama manager: retry timer settled early", function()
	helpers.it("downloads at once when the timer fires during the last caller check",
		starts_at_once_when_the_timer_fires_during_the_last_check)
	helpers.it("starts nothing from a second timer that is still being armed",
		starts_nothing_from_a_second_timer_still_being_armed)
	helpers.it("arms nothing for a canceled download whose caller left",
		arms_nothing_for_a_canceled_download_whose_caller_left)
	helpers.it("ends the download when the retry that replaces a lost one is refused",
		ends_a_download_whose_second_timer_was_refused)
	helpers.it("joins the pause of a download whose retry timer was lost", joins_the_pause_of_a_lost_retry)
	helpers.it("observes again a timer that settled inside its refused cancellation",
		observes_again_a_timer_that_settled_inside_its_refused_cancellation)
end)
