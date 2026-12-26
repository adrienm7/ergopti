--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_cleanup_launch.lua

--- ==============================================================================
--- MODULE: Ollama Manager Cleanup Launch Tests
--- DESCRIPTION:
--- Pins the launch of the helper that cleans up a pending download: a request it
--- did not take, a refused or early start, and the pause that stops it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local CLEANUP = "Ollama pending pull cleanup"
local OWNER = "Ollama requirement pull"

local pending = Runs.pending





-- ================================
-- ================================
-- ======= 1/ Input Binding =======
-- ================================
-- ================================

--- Asks for a cleanup and records what is left of it.
--- @param modes table Boundary answers.
--- @param expected table Ordered lines.
local function asked(modes, expected)
	pending(modes, function(w)
		w.returned(w.clean())
		w.slots()
		w.idle()
		w.expect(expected)
	end)
end

local function rolls_back_a_request_that_was_not_taken()
	asked({ ["cleanup.bind_input"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	asked({ ["cleanup.bind_input"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.rollback()",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function keeps_an_unbound_cleanup_until_it_can_roll_back()
	for _, refusal in ipairs({ false, World.RAISE }) do
		pending({ ["cleanup.bind_input"] = false, ["cleanup.rollback"] = refusal }, function(w)
			w.returned(w.clean())
			w.slots()
			w.returned(w.clean())
			w.expect({
				"receipt.prepare_cleanup(<Ollama model pull>)",
				"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
				"cleanup.bind_input(<Ollama pending pull cleanup>)",
				"cleanup.rollback()",
				"=> false",
				"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
				"cleanup.rollback()",
				"=> false",
			})
			w.modes["cleanup.rollback"] = nil
			w.returned(w.clean())
			w.slots()
			w.modes["cleanup.bind_input"] = nil
			w.returned(w.clean())
			w.tasks[CLEANUP].done(0)
			w.idle()
			w.expect({
				"cleanup.rollback()",
				"=> false",
				"slots: {ollama_pull=<Ollama model pull>}",
				"receipt.prepare_cleanup(<Ollama model pull>)",
				"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
				"cleanup.bind_input(<Ollama pending pull cleanup>)",
				"cleanup.mark_start_attempted()",
				"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
				"=> true",
				"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
				"receipt.retire(<Ollama model pull>, 78)",
				"settle pull owner: true",
				"idle: true",
			})
		end)
	end
end

local function keeps_an_unbound_cleanup_whose_state_is_unknown()
	pending({ ["cleanup.bind_input"] = false, [CLEANUP .. ".isRunning"] = World.RAISE }, function(w)
		w.returned(w.clean())
		w.returned(w.clean())
		w.slots()
		w.expect({
			"receipt.prepare_cleanup(<Ollama model pull>)",
			"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
			"cleanup.bind_input(<Ollama pending pull cleanup>)",
			"error: Unbound Ollama cleanup running-state probe raised: scripted failure [traceback].",
			"=> false",
			"error: Undispatched Ollama cleanup running-state probe raised: scripted failure [traceback].",
			"=> false",
			"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		})
	end)
end

helpers.describe("Ollama manager: unbound download cleanup", function()
	helpers.it("rolls back a request the helper did not take", rolls_back_a_request_that_was_not_taken)
	helpers.it("keeps an unbound helper until it can be rolled back", keeps_an_unbound_cleanup_until_it_can_roll_back)
	helpers.it("keeps an unbound helper whose state is unknown", keeps_an_unbound_cleanup_whose_state_is_unknown)
end)





-- ===============================
-- ===============================
-- ======= 2/ Helper Start =======
-- ===============================
-- ===============================

local function does_not_start_a_helper_that_was_not_admitted()
	asked({ ["cleanup.mark"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"signal 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		"idle: false",
	})
	asked({ ["cleanup.mark"] = World.RAISE, [CLEANUP .. ".signal"] = false }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"signal 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		"idle: false",
	})
end

local function stops_a_helper_whose_start_was_refused()
	pending({ [CLEANUP .. ".start"] = false }, function(w)
		w.returned(w.clean())
		w.slots()
		w.expect({
			"receipt.prepare_cleanup(<Ollama model pull>)",
			"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
			"cleanup.bind_input(<Ollama pending pull cleanup>)",
			"cleanup.mark_start_attempted()",
			"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
			"signal 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
			"=> false",
			"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		})
		w.returned(w.clean())
		w.returned(w.tasks[CLEANUP].done(15))
		w.slots()
		w.expect({
			"=> false",
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 15)",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
			"slots: {}",
		})
	end)
	asked({ [CLEANUP .. ".start"] = World.RAISE, [CLEANUP .. ".signal"] = World.RAISE }, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"signal 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		"idle: false",
	})
end

local function reads_the_first_end_inside_a_start()
	local modes = { [CLEANUP .. ".start"] = function(task)
		task.early = task.done(0)
		task.done(1)
		return not task.early
	end }
	asked(modes, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
		"receipt.retire(<Ollama model pull>, 78)",
		"settle pull owner: true",
		"=> true",
		"slots: {}",
		"idle: true",
	})
end

local function sends_no_signal_to_a_helper_that_ended_inside_its_refused_start()
	local modes = { ["receipt.finish_closed"] = false, [CLEANUP .. ".start"] = function(task)
		task.done(3)
		return false
	end }
	asked(modes, {
		"receipt.prepare_cleanup(<Ollama model pull>)",
		"task 'Ollama pending pull cleanup': /native/cleanup {-IB, cleanup} (five arguments)",
		"cleanup.bind_input(<Ollama pending pull cleanup>)",
		"cleanup.mark_start_attempted()",
		"start 'Ollama pending pull cleanup' as 'Ollama pending pull cleanup'",
		"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 3)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>, ollama_pull_cleanup=<Ollama pending pull cleanup>}",
		"idle: false",
	})
end

local function ignores_an_end_reported_while_the_helper_is_built()
	pending(nil, function(w)
		w.modes["receipt.finish_closed"] = function()
			w.returned(w.tasks[CLEANUP].done(0))
			w.returned(w.clean())
			return true
		end
		w.clean()
		w.skip()
		w.returned(w.tasks[CLEANUP].done(0))
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"=> false",
			"=> false",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
		})
	end)
end

helpers.describe("Ollama manager: download cleanup start", function()
	helpers.it("does not start a helper that was not admitted", does_not_start_a_helper_that_was_not_admitted)
	helpers.it("stops a helper whose start was refused, and still reads its end", stops_a_helper_whose_start_was_refused)
	helpers.it("reads the first end delivered inside an accepted start", reads_the_first_end_inside_a_start)
	helpers.it("sends no signal to a helper that ended inside its refused start",
		sends_no_signal_to_a_helper_that_ended_inside_its_refused_start)
	helpers.it("ignores an end repeated while the first one is judged", ignores_an_end_reported_while_the_helper_is_built)
end)





-- ================================
-- ================================
-- ======= 3/ Paused Helper =======
-- ================================
-- ================================

--- Pauses the download twice while its cleanup helper runs.
--- @param modes table|nil Boundary answers.
--- @param expected table Ordered lines.
local function paused(modes, expected)
	pending(modes, function(w)
		w.clean()
		w.skip()
		w.returned(w.pauses[OWNER]())
		w.returned(w.pauses[OWNER]())
		w.expect(expected)
	end)
end

local function stops_the_helper_of_a_paused_download()
	paused(nil, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
		"=> false",
	})
	paused({ [CLEANUP .. ".terminate"] = false }, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
		"terminate 'Ollama pending pull cleanup'",
		"=> false",
	})
	paused({ [CLEANUP .. ".terminate"] = World.NIL }, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
		"terminate 'Ollama pending pull cleanup'",
		"=> false",
	})
	paused({ [CLEANUP .. ".terminate"] = World.RAISE }, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
		"terminate 'Ollama pending pull cleanup'",
		"=> false",
	})
end

local function joins_the_pause_once_the_helper_retired_the_download()
	pending(nil, function(w)
		w.clean()
		w.pauses[OWNER]()
		w.skip()
		w.returned(w.tasks[CLEANUP].done(0))
		w.returned(w.pauses[OWNER]())
		w.idle()
		w.expect({
			"receipt.finish_cleanup(<Ollama model pull>, <Ollama pending pull cleanup>, 0)",
			"receipt.retire(<Ollama model pull>, 78)",
			"settle pull owner: true",
			"=> true",
			"=> true",
			"idle: true",
		})
	end)
end

--- Pauses a download whose helper was signalled after its refused start.
--- @param signal any Answer of that signal; nil accepts it.
--- @param expected table Ordered lines.
local function paused_after_refusal(signal, expected)
	pending({ [CLEANUP .. ".start"] = false, [CLEANUP .. ".signal"] = signal }, function(w)
		w.clean()
		w.skip()
		w.returned(w.pauses[OWNER]())
		w.expect(expected)
	end)
end

local function signals_a_refused_helper_once()
	paused_after_refusal(nil, {
		"terminate 'Ollama model pull'",
		"=> false",
	})
	paused_after_refusal(false, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
	})
	paused_after_refusal(World.RAISE, {
		"terminate 'Ollama pending pull cleanup'",
		"terminate 'Ollama model pull'",
		"=> false",
	})
end

helpers.describe("Ollama manager: paused download cleanup", function()
	helpers.it("stops the helper of a paused download once", stops_the_helper_of_a_paused_download)
	helpers.it("joins the pause once the helper retired the download", joins_the_pause_once_the_helper_retired_the_download)
	helpers.it("signals a helper once, unless the first signal was refused", signals_a_refused_helper_once)
end)
